# Parallel Decisions API Demo

Traces [Parallel's Decisions API](https://parallel.ai/blog/decisions-api)
into Oodle through an OTel Collector.

The Decisions API answers typed questions from live web evidence in
one synchronous call, usually in under a second. A question returns a
probability (`noul`), one of a set of named options (`choice`), or a
position on an ordered scale (`score`). The citations come back with
the answers.

The demo makes the three kinds of call the API is built for:

| Endpoint | Decision | Shows |
|----------|----------|-------|
| `POST /enrich` | Fill in a CRM record for a company | All three question types, answered from one retrieval |
| `POST /guardrail` | Should an agent act on a claim it's holding? | A probability turned into `proceed`, `review` or `block` |
| `POST /route-leads` | Send each inbound lead to a sales queue | Concurrent decisions under one trace, with a person as the fallback |

## Architecture

```
POST /enrich | /guardrail | /route-leads
     |
     v
FastAPI app (:8103) — GenAI spans written by hand
     |
     +---> Parallel API (POST /v1/decisions)
     |
     v
OTel Collector (OTLP :4318) --> Oodle (traces)
```

The Parallel SDK (`parallel-web` 1.3.7) has no Decisions method, so the
app calls the REST endpoint directly, as Parallel's quickstart does.
With no SDK, there's nothing to auto-instrument, and `decide()` in
`app/main.py` writes the span itself.

## What Gets Traced

```
POST /route-leads                   FastAPI, built in
└─ fastapi.endpoint
   └─ invoke_agent lead-router      one per request
      ├─ decide route_lead          one per POST /v1/decisions
      ├─ decide route_lead
      └─ decide route_lead
```

| Span | Key Attributes |
|------|----------------|
| `invoke_agent <agent>` | `gen_ai.agent.name`, `gen_ai.input.messages`, `gen_ai.output.messages`, `parallel.guardrail.verdict`, `parallel.leads.manual_review` |
| `decide <name>` | `gen_ai.operation.name=generate_content`, `gen_ai.provider.name`, `gen_ai.request.model`, `gen_ai.response.id` (the `decision_id`), `gen_ai.usage.input_tokens`, `gen_ai.input.messages`, `gen_ai.output.messages`, `parallel.decision.questions`, `parallel.decision.refusal_count`, `parallel.decision.citation_count`, `http.response.status_code` |

The `decide` transcript holds the whole request, every answer, and
every citation with its excerpts, about 11K characters for ten
citations. Citations belong to the request, not to one answer, so the
transcript keeps them together.

`decide` spans use the standard `generate_content` operation name. With
a custom one, Oodle still lists the trace under Agent Observability but
counts no model calls and no tokens for it.

## A refusal is a 200

When the API won't answer a question, it returns `{"type": "refusal"}`
inside a successful response. There's no value and no probability, and
nothing fails, so error rates and latency look healthy while decisions
quietly stop being made.

Two things stop that here:

- A refusal is never read as `false` or as the first option. The
  guardrail returns `review` and the lead goes to `manual_review`.
- `decide()` counts refusals on the span. To see them in Oodle, filter
  on `parallel.decision.refusal_count > 0`, or alert on it.

A low `noul` needs the same care. It can mean the evidence is missing
rather than that the claim is false, which is why the guardrail
`block` verdict means "don't act" and not "false". Questions that need
an explicit "not enough evidence" outcome use a `choice` with an
`unknown` option, as `employee_band` and `segment` do. In testing, the
API picked `unknown` for Vercel's headcount, at 0.56.

## Prerequisites

- Docker & Docker Compose
- An [Oodle](https://oodle.ai) account (instance ID and API key)
- A [Parallel](https://platform.parallel.ai) API key

## Quick Start

```bash
make help        # view available commands
```

1. Copy the example environment file:
   ```bash
   cp .env.example .env
   ```

2. Edit `.env` with your credentials:
   ```bash
   OODLE_INSTANCE=your-instance-id
   OODLE_API_KEY=your-api-key
   PARALLEL_API_KEY=your-parallel-api-key
   ```

3. Build and start all services:
   ```bash
   make up
   ```

4. Send test requests:
   ```bash
   make test-enrich      # one company, four questions, one call
   make test-guardrail   # a current claim, then a stale one
   make test-leads       # four leads, routed concurrently
   make test-all         # all of them
   ```

`make test-all` makes seven calls. At Parallel's list price of $1 per
1,000 requests, that's under one cent. Each call took 0.7 to 1.5
seconds in testing.

## API Endpoints

Every field has a default, so `{}` is a valid body. Each response
includes a `trace_id` to find the trace in Oodle.

### POST /enrich
`{"company": "Vercel", "website": "https://vercel.com"}`

Returns the raw typed answers and the citation URLs. `choice` and
`score` answers also carry a `confidence`; `noul` answers don't.

### POST /guardrail
`{"claim": "...", "action": "...", "location": "gb"}`

Returns a `verdict`:

| Verdict | When |
|---------|------|
| `proceed` | `noul` is at least 0.9 |
| `block` | `noul` is below 0.2 |
| `review` | Anything between, or a refusal |

`location` is optional. It's an ISO 3166-1 alpha-2 code, so `gb`, not
`uk`.

### POST /route-leads
`{"leads": [{"company": "Stripe", "message": "..."}]}`

Runs ten decisions at a time, well under the limit of 600 requests a
minute. A refused, unknown or failed lead goes to `manual_review`, and
the rest of the batch still routes.

### GET /health
Health check.

## Viewing Traces in Oodle

1. Log in to your Oodle instance
2. Navigate to **Agent Observability > Traces** (`/genai/traces`)
3. Filter by service name `parallel-decisions-demo`
4. Click a trace to see each decision's question, answers and citations

## Checking Without an API Key

```bash
make verify
```

Runs the app against a local stand-in for the API, which returns each
documented answer type, a refusal, a 401 and a 429. It then checks the
responses and the spans. It needs [uv](https://docs.astral.sh/uv/) and
makes no network calls.

## Things to Know

- **Errors come in two shapes.** Validation errors use the documented
  `{"type": "error", "error": {...}}`. A bad API key returns
  `{"code": 16, "message": "Invalid API key (C.1)"}`. The app reports
  both as a 502 with the upstream status in the message.
- **Tokens aren't the bill.** Parallel charges per request, and up to
  100 questions fit in one. `gen_ai.usage.input_tokens` measures the
  evidence read, and `output_tokens` is always 0, so token-based cost
  doesn't reflect what a decision costs.
