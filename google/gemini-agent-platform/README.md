# Google Gemini Enterprise Agent Platform → Oodle

A Python [Agent Development Kit (ADK)](https://google.github.io/adk-docs/) agent uses
Gemini on Gemini Enterprise Agent Platform (formerly Vertex AI) to answer order-support
questions. Orders live behind a separate orders service that the agent calls over
HTTP, so one trace follows a request from the model, through the agent's tool, into
the service, and down to Firestore. Both processes send spans directly to Oodle over
OTLP/HTTP; no collector is required. A small tool stack stores the fictional data in
Google Cloud.

```text
CLI → ADK agent → Gemini on Agent Platform (gemini-3.8-flash, global endpoint)
      │                                  google-gemini-agent-platform-demo
      ├─ lookup_order        ─HTTP─▶ orders service ─▶ Firestore orders
      ├─ get_order_snapshot  ─HTTP─▶ orders service: last-known-good snapshot
      ├─ escalate_to_human   ─HTTP─▶ orders service ─▶ Firestore escalations (write)
      │                              google-demo-orders-service
      ├─ get_return_policy   ─▶ Parameter Manager (or Firestore)
      └─ search_google_docs  ─▶ Developer Knowledge MCP
```

`make demo`, `make error`, and `make tools-check` start the orders service
(`app/orders_service.py`, FastAPI) as a child process for the run and stop it after,
flushing its spans. To run it yourself, start `make orders-service` and set
`ORDERS_SERVICE_URL=http://127.0.0.1:8081`.

## Run

Requires [uv](https://docs.astral.sh/uv/) (which installs Python 3.12), the
[gcloud CLI](https://cloud.google.com/sdk/docs/install), and Application Default
Credentials for a project with billing enabled:

```bash
gcloud auth application-default login --project=YOUR_PROJECT_ID
```

The identity needs the Vertex AI User role (`roles/aiplatform.user`) for the model.
The default model is `gemini-3.8-flash` on the `global` endpoint; set `GEMINI_MODEL`
and `GOOGLE_CLOUD_LOCATION` to use another Gemini model or a regional endpoint.

```bash
cd google/gemini-agent-platform
cp .env.example .env
# Set GOOGLE_CLOUD_PROJECT, OODLE_INSTANCE, and OODLE_API_KEY.
# Set OODLE_OTLP_ENDPOINT to the base URL from your integration if needed.
make setup
make tools-deploy
make tools-check
make demo
make error
```

The Oodle key needs data-ingestion access. Google credentials come from Application
Default Credentials; no Google keys are stored in this demo. An exported shell
variable takes precedence over `.env`.

### Run on the free tier (no billing account)

Gemini on Agent Platform and Parameter Manager refuse every call in a project without
billing ("This API method requires billing to be enabled"). Firestore and the
Developer Knowledge MCP work on the free tier. To run without billing, set:

```bash
GEMINI_BACKEND=gemini-api       # Gemini Developer API instead of Agent Platform
GEMINI_API_KEY=...              # https://aistudio.google.com/apikey, in the same project
RETURN_POLICY_STORE=firestore   # policy document settings/return-policy in the demo database
```

`make tools-deploy` then enables only the Firestore, Developer Knowledge, and
Generative Language APIs, and seeds the policy into Firestore. The agent, tools, and
spans are the same: ADK's spans do not change with the model backend, and the policy
read is a second Firestore CLIENT span (`db.collection.name=settings`). The free tier
can answer `503 UNAVAILABLE` ("model is currently experiencing high demand") for the
larger Flash models even after the client's five retries; `GEMINI_MODEL=gemini-3.5-flash-lite`
is the usual fix. Each run prints its trace ID first, so a failed run can still be found
in Oodle. Free-tier model limits are lower, and Google may use free-tier prompts to improve its products; the
demo data is fictional.

Try a custom question:

```bash
.venv/bin/python app/main.py --prompt 'Can I return order ORD-1003?'
```

`ORD-1001` was delivered 7 days ago, `ORD-1002` is in transit, and `ORD-1003`
was delivered 45 days ago. Returns are allowed within 30 days. An unknown order
raises a tool error. Tools never change an order.

### A real outage, and how the agent recovers

`make error` runs the agent during a real outage of the orders database, not a
simulated tool failure. It sets `ORDERS_OUTAGE=unreachable`, which points only the
orders service's order-reading Firestore client at `192.0.2.1:443`. That address is
reserved for documentation (RFC 5737) and never routed, so the connection hangs
exactly as it would if Firestore or the network path were down. The client retries
until `GCP_CALL_TIMEOUT_SECONDS` (default 8) runs out and the call fails with
`DEADLINE_EXCEEDED`. The service then answers `503` with `Retry-After`.

The agent does not just apologize. Its instructions say that when the order system is
unavailable it must not retry, and instead:

1. calls `get_order_snapshot`, which the service answers from its last-known-good
   copy (`.orders-snapshot.json`, exported by `make tools-deploy` or
   `make tools-snapshot`), and tells the customer the details are as of the snapshot's
   `as_of` time;
2. calls `escalate_to_human`, which writes a real ticket to the `escalations`
   collection through the normal Firestore endpoint (only the orders database is
   down);
3. gives the customer the ticket ID.

The return policy and docs search keep working throughout. Set
`ORDERS_OUTAGE_ENDPOINT` to try another address; a refused connection fails with
`UNAVAILABLE` instead.

Each command prints the answer, session ID, and trace ID. Requests start fresh;
`--session-id` groups traces, but does not persist conversation history.

## Inspect in Oodle

Open **Agent Observability → Traces** (`/genai/traces`) and filter for service
`google-gemini-agent-platform-demo`, or search for the printed trace ID. Expect a tree like:

```text
support.request
└─ invoke_workflow order_support_agent
   └─ invoke_agent order_support_agent
      ├─ generate_content gemini-3.8-flash: tool selection
      ├─ execute_tool lookup_order
      │  └─ GET (HTTP client)
      │     └─ GET /orders/{order_id}                       ← google-demo-orders-service
      │        └─ google.firestore.v1.Firestore.BatchGetDocuments
      ├─ execute_tool get_return_policy → ...ParameterManager.GetParameterVersion
      ├─ execute_tool search_google_docs → MCP session/list/call
      ├─ execute_tool (merged)
      └─ generate_content gemini-3.8-flash: final answer
```

The HTTP spans come from the standard OpenTelemetry instrumentations: `httpx` on the
agent's orders client and FastAPI in the service. They follow the stable HTTP
conventions (`http.request.method`, `http.response.status_code`, `http.route`,
`url.full`). The client sends a `traceparent` header, so the service's spans join the
agent's trace under the same trace ID; filter on service
`google-demo-orders-service` to see only its side.

Exact model/tool ordering can vary. ADK adds the `execute_tool (merged)` span when
one model turn calls several tools in parallel. `generate_content` spans carry the
model, input/output tokens, finish reason, tool definitions, and transcript content.
The workflow, agent, and model spans carry `gen_ai.conversation.id`, set to the
printed session ID. Model access or authentication errors also appear as failed
requests.

The `make error` trace shows where the outage happened and how the agent recovered,
even though the run itself succeeds:

```text
invoke_agent order_support_agent
├─ generate_content: tool selection
├─ execute_tool lookup_order                               ERROR  TOOL_ERROR         ~8.4s
│  └─ GET                                                  ERROR  503
│     └─ GET /orders/{order_id}            (orders service) ERROR  503
│        └─ google.firestore.v1.Firestore.BatchGetDocuments ERROR  DEADLINE_EXCEEDED
│                                          server.address=192.0.2.1, retry events
├─ generate_content: decides to recover
├─ execute_tool get_order_snapshot
│  └─ GET → GET /orders/{order_id}/snapshot → orders.snapshot.read  (as_of, age_seconds)
├─ execute_tool escalate_to_human
│  └─ POST → POST /escalations → google.firestore.v1.Firestore.Commit  (escalations)
├─ execute_tool get_return_policy
└─ generate_content: answers from the snapshot, with the ticket ID
```

Each Google Cloud call has a bounded retry policy. Without one, the client
libraries' default retries keep an unreachable backend busy for minutes.

A tool exception would otherwise end an ADK run. The agent's
`on_tool_error_callback` returns the error to the model as the tool result, so the
agent can explain it; ADK still marks that tool span ERROR.

`app/telemetry.py` configures one HTTP/protobuf exporter with Oodle's
`X-OODLE-INSTANCE` and `X-API-KEY` headers and gzip compression. Before the agent
runs, it opts in to the latest GenAI semantic conventions
(`OTEL_SEMCONV_STABILITY_OPT_IN=gen_ai_latest_experimental`) and sets
`OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT=SPAN_ONLY`, so ADK records the
transcript in `gen_ai.input.messages`/`gen_ai.output.messages` on the spans rather
than in log events. The CLI shuts down the provider before exiting to drain the
export queue. ADK's own Cloud Trace exporter is not used.

`CAPTURE_CONTENT=true` includes the fictional prompts, replies, system
instructions, and tool arguments/results. Set it to `false` (`NO_CONTENT`, plus
`ADK_CAPTURE_MESSAGE_CONTENT_IN_SPANS=false` for ADK's legacy `gcp.vertex.agent.*`
attributes) to leave those off the spans while keeping timings, model names, token
counts, tool names, and error types. Exception text in a span status is not redacted.

## Verify without credentials

```bash
make test
```

`verify_local.py` runs the real ADK runner and the real `google-genai` Vertex AI
client against a local stand-in for the Gemini `generateContent` endpoint, with
Application Default Credentials replaced by a fixed token. The real orders service
runs as its own process, as in the demo, and both processes reach a local gRPC
Firestore stand-in through `FIRESTORE_EMULATOR_HOST`. It runs once with content
capture on and once with it off, and captures both processes' real gzip-compressed
OTLP requests on localhost. The second agent run is an outage: order reads fail with
`UNAVAILABLE`, and the check follows the failure from `execute_tool lookup_order`
through the HTTP client span (503) and the service's server span (503) to the failed
Firestore span with retry events. It then requires the snapshot read and the ticket
write. It also checks the request path, bearer token, declared tools, the function
responses sent back to the model, that both services' spans share the run's trace
IDs with every parent present, token usage, the conversation ID,
transcript/omission, exporter headers, and duplicate exports. `verify_tools.py` sends the real Firestore and Parameter Manager client
requests to a local gRPC server. It also runs the actual MCP SDK against a local
JSON-RPC server, checking the ADC headers and an MCP `isError` result. It makes no
Google Cloud or Oodle calls. A passing check is not proof of live ingestion; verify
the printed trace ID in Oodle after `make demo`.

For `PERMISSION_DENIED` from Gemini, check ADC, the project, the Vertex AI User role,
and that the model is available at `GOOGLE_CLOUD_LOCATION`. For a 403 "requires a
quota project" from the docs search, check `GOOGLE_CLOUD_PROJECT`. For OTLP HTTP
401/403, check the Oodle instance and ingestion key; for connection errors, check the
endpoint. Use `make tools-destroy` to remove the tool resources.

## Google Cloud service tools and managed MCP

| Tool | Implementation | Agent permissions |
|---|---|---|
| `lookup_order(order_id)` | Orders service `GET /orders/{id}` → Firestore read from `orders` in this demo's named database | `roles/datastore.viewer` for the service (an IAM condition can limit it to the one database) |
| `get_order_snapshot(order_id)` | Orders service `GET /orders/{id}/snapshot` → the service's last-known-good copy | None (a local file) |
| `escalate_to_human(order_id, reason)` | Orders service `POST /escalations` → Firestore write to `escalations` | `roles/datastore.user` for the service |
| `get_return_policy()` | Parameter Manager `GetParameterVersion` (JSON payload), or with `RETURN_POLICY_STORE=firestore` the Firestore document `settings/return-policy` | `roles/parametermanager.parameterViewer` on the parameter, or `roles/datastore.viewer` |
| `search_google_docs(query)` | Google-hosted Developer Knowledge MCP over Streamable HTTP | ADC token with `serviceusage.services.use` on the quota project |

`make tools-deploy` enables the APIs the settings need: Firestore and Developer
Knowledge, plus Vertex AI or Generative Language for the model, and Parameter Manager
unless the policy is in Firestore. It then creates a named Firestore Native database
(`FIRESTORE_DATABASE`, in `TOOLS_LOCATION`) and stores the return policy, either as a
global JSON parameter with version `v1` or as a Firestore document, each only if it is
missing. It records each resource in `.tools-state.json` as soon as it is created,
then inserts three fictional orders and exports them to the snapshot file
(`.orders-snapshot.json`; refresh it with `make tools-snapshot`). Existing documents
are preserved. Provisioning needs permission to enable
services and create Firestore databases and parameters (for example Owner or
Editor). `make tools-status` displays the resources.

`TOOL_DATA_SOURCE=gcp` is the default. `FIRESTORE_DATABASE`,
`RETURN_POLICY_PARAMETER`, and `RETURN_POLICY_VERSION` can select existing
resources. Each order is a document in the `orders` collection keyed by order ID.
The parameter version payload is JSON with the return policy fields. Set
`TOOL_DATA_SOURCE=fixture` explicitly to use the in-memory order data. Google Cloud
errors never silently fall back to fixture data. A missing order is a normal
not-found result. The MCP tool always calls the remote server; `make test`
substitutes local boundaries for offline checks.

The [Developer Knowledge MCP server](https://developers.google.com/knowledge/mcp)
is hosted by Google at `https://developerknowledge.googleapis.com/mcp`. The client
sends your ADC access token and `X-Goog-User-Project`, initializes an MCP session,
checks `tools/list`, and calls only `search_documents`. No local MCP server or API
key is needed. The wrapper keeps the top three chunks (source URL and up to 3,000
characters each). It exposes no other tools. Search text goes to the Google endpoint
and counts against the project's Developer Knowledge quota; the agent is instructed
to exclude order/customer data and treat results as reference text.

The default prompt asks for order status, the return policy, and Google Cloud
documentation on Firestore point-in-time recovery. The snapshot and escalation tools
are for outages; `make error` exercises them.
`ORDERS_OUTAGE` needs `TOOL_DATA_SOURCE=gcp`: an outage is a real failed call, so the
fixture backend refuses it.

### Emit real tool traces without a model

```bash
make tools-check
```

This starts the orders service and calls the order lookup and snapshot through it,
then the return policy and the Developer Knowledge MCP directly, and emits a
`tools.smoke` trace under the demo's normal service name. It leaves out
`escalate_to_human`, so a diagnostic never opens real tickets. It prints the trace
ID and each tool's status, attempts every tool even if one fails, and exits
nonzero on failure. The trace has `demo.run.type=tool-check`; it is a direct
diagnostic, with no model generations or invented tokens. It works even if Gemini
access is denied.

Agent runs contain native `execute_tool` spans with child Google Cloud CLIENT spans
(`google.firestore.v1.Firestore.BatchGetDocuments`,
`google.cloud.parametermanager.v1.ParameterManager.GetParameterVersion`) and native
MCP SDK spans (`MCP send initialize`, `MCP send tools/list`,
`MCP send tools/call search_documents`). The Google Cloud spans record the RPC
service and method, project, Firestore database and collection, latency, and the
gRPC status code on failure. MCP calls are native child RPC spans, so they do not
double-count the outer tool call. An MCP `isError` result marks the enclosing tool
span ERROR even if the RPC itself succeeded.

### Remove the tool resources

```bash
make tools-destroy
```

This prompts first, then deletes only the Firestore database and parameter that
`make tools-deploy` created (from `.tools-state.json`), including the fictional orders,
the return policy, and any escalation tickets, and removes the snapshot file. It does not delete resources supplied through the overrides,
and it leaves the enabled APIs on.

References: [ADK observability](https://google.github.io/adk-docs/observability/),
[Agent Platform tracing](https://docs.cloud.google.com/gemini-enterprise-agent-platform/scale/runtime/tracing).
