# oodle-onboarding

Working examples showing how to integrate with the [Oodle](https://oodle.ai) observability platform for logs, metrics, and traces.

## Available Integrations

| Integration | Signal | Description |
|------------|--------|-------------|
| [elasticsearch-alternative/dual-write](./elasticsearch-alternative/dual-write) | Logs | Migrate from Elasticsearch — dual-write to ES + Oodle via Fluent Bit, Vector, OTel Collector, or Filebeat+Logstash |
| [elasticsearch-alternative/single-write](./elasticsearch-alternative/single-write) | Logs | Baseline Elasticsearch-only setup (no Oodle) |
| [opensearch-alternative/dual-write](./opensearch-alternative/dual-write) | Logs | Migrate from OpenSearch — dual-write to OS + Oodle via Fluent Bit, Vector, or OTel Collector |
| [datadog/dual-write](./datadog/dual-write) | Metrics, traces, logs | Dual-ship from Datadog Agent to both Datadog and Oodle using native `DD_ADDITIONAL_ENDPOINTS` |
| [datadog/single-write](./datadog/single-write) | Metrics, traces, logs | Baseline Datadog-only setup (no Oodle) |
| [datadog/fieldwork-mobile-demo](./datadog/fieldwork-mobile-demo) | Mobile RUM, Session Replay, traces, logs | React Native observability tutorial with synthetic workflows and sample services; not for live business operations |
| [sentry/fieldwork-mobile-demo](./sentry/fieldwork-mobile-demo) | Mobile RUM, errors, Session Replay, traces | Flutter version of Fieldwork One with Sentry and the Oodle Flutter SDK; simulator runs and QR/USB installs on phones; synthetic data only |
| [datadog/oodle-single-write](./datadog/oodle-single-write) | Metrics, traces, logs | Send from Datadog Agent to Oodle only — redirect primary endpoints, no data to Datadog |
| [datadog/otel-dual-write](./datadog/otel-dual-write) | Traces, metrics, logs | Dual-write from OTel Collector to both Datadog and Oodle — mirrors a Cloud Run sidecar pattern |
| [datadog/dbm](./datadog/dbm) | Database monitoring | Datadog Agent with Database Monitoring (DBM) for PostgreSQL — query samples, explain plans, schema info — shipping only to Oodle |
| [datadog/ecs](./datadog/ecs) | Metrics, traces, logs | Terraform demos running a single Datadog-instrumented ECS task — Fargate and EC2 flavors — via the `terraform-aws-ecs-datadog` module, plus the account-level AWS integration |
| [datadog/ecs-apm](./datadog/ecs-apm) | Traces, metrics | Datadog APM on ECS Fargate across three services (Python, Node.js, Go) with an Agent sidecar per task. Phase 1 ships to Datadog only. Phase 2 dual-writes metrics, traces and APM stats to Oodle with `DD_ADDITIONAL_ENDPOINTS` |
| [tracing-demo](./tracing-demo) | Traces | End-to-end distributed tracing across Go, Java, and Python microservices with OpenTelemetry |
| [traceloop-demo](./traceloop-demo) | Traces | LLM observability using Traceloop's OpenLLMetry SDK with Google Gemini |
| [llmops-otel-demo](./llmops-otel-demo) | Traces | LLM observability using official OpenTelemetry GenAI instrumentation with Google Gemini |
| [pydantic-ai-demo](./pydantic-ai-demo) | Traces | AI agent observability using Pydantic AI with built-in OTel GenAI instrumentation |
| [langfuse-demo](./langfuse-demo) | Traces | LLM observability through the Langfuse SDK, exported over OTLP |
| [langfuse-native-demo](./langfuse-native-demo) | Traces | The Langfuse SDK's own exporter pointed at Oodle's Langfuse-compatible endpoint: three env vars, no OTel SDK, no collector |
| [langfuse-openinference-demo](./langfuse-openinference-demo) | Traces | Langfuse SDK observations around an OpenInference-instrumented OpenAI call with hidden payloads: the messages on one span, the tokens on the other |
| [openlit-demo](./openlit-demo) | Traces | OpenLIT auto-instrumentation across LLMs, vector databases, MCP tools and GPU metrics |
| [langchain-agent-demo](./langchain-agent-demo) | Traces | LangChain and LangGraph agents through the LangChain OTel instrumentor |
| [langgraph-agent-demo](./langgraph-agent-demo) | Traces | Graphs built directly on LangGraph's `StateGraph`, traced node by node through the LangChain OTel instrumentor |
| [pino-logs-demo](./pino-logs-demo) | Logs, traces | Pino logs from a Node.js app over OTLP, with the request trace id on every line |
| [openai-demo](./openai-demo) | Traces, logs | OpenAI SDK auto-instrumented with the official OpenTelemetry GenAI instrumentation |
| [litellm-demo](./litellm-demo) | Traces, logs | One LiteLLM call routed to any provider, traced through its `otel` callback |
| [claude-opentelemetry-demo](./claude-opentelemetry-demo) | Traces | Claude's built-in OpenTelemetry tracing, three ways: the Messages API over plain HTTP traced server side by an API tracing destination, the Python SDK's own spans (create, stream, tool runner, conversations), a Managed Agents session whose turns and sandbox tools only API tracing can see, and a production-shaped backend with its own MCP server that keeps a real customer's tracing gaps. One shared `.env` |
| [litellm-laminar-demo](./litellm-laminar-demo) | Traces | Coding agent dual-writing to Laminar and Oodle: Laminar SDK spans mirrored to Oodle alongside LiteLLM GenAI spans, with a LiteLLM Router gateway and route-audit attributes |
| [pipecat-demo](./pipecat-demo) | Traces | Pipecat voice agent dual-writing to Langfuse and Oodle, two ways: plain OpenTelemetry exporters on Pipecat's tracer provider, or the Langfuse SDK with Oodle as a second Langfuse destination. Conversation, turn, STT, LLM and TTS spans from a browser WebRTC session |
| [livekit-demo](./livekit-demo) | Traces | LiveKit Agents voice traces. A replay of a captured call, and a live browser voice agent whose calls are traced with personal data (`lk.pii.*`, `gen_ai.*.messages`) or without it (`allow_pii=False`): same span tree, timings, models and tool names, no text |
| [elevenlabs-demo](./elevenlabs-demo) | Traces | ElevenLabs Agents voice calls in Agent Observability. A demo agent with a client tool, a webhook tool and a knowledge base; a real voice call with a synthetic caller (ElevenLabs STT, LLM and TTS); the post-call webhook sent straight to Oodle, or through a forwarder to an OTel Collector |
| [laminar-litellm-demo](./laminar-litellm-demo) | Traces | One LiteLLM coding agent traced by LiteLLM's own `otel` callback and by Laminar's callback, side by side, into Oodle or a self-hosted Laminar |
| [vercel-ai-sdk-demo](./vercel-ai-sdk-demo) | Traces | Vercel AI SDK 7 agents, steps and tool calls through `@ai-sdk/otel` |
| [eve-demo](./eve-demo) | Traces | Agents on Vercel's eve framework: durable sessions, tools and full transcripts |
| [flue-demo](./flue-demo) | Traces | Agents on the Flue framework through `@flue/opentelemetry`: model turns, tool calls, a subagent task and conversations |
| [openclaw-demo](./openclaw-demo) | Traces | Real OpenClaw agent traced through the real Langfuse SDK: observations described in the `langfuse.*` namespace instead of the GenAI semconv one, exported over OTLP |
| [opencode-demo](./opencode-demo) | Traces | Real OpenCode CLI traced through the Langfuse OpenCode plugin into Oodle's Langfuse-compatible endpoint: turns, model steps, tool calls, sub-agents, sessions. Keeps OpenCode's native OTLP export as a repro of why the plugin is used |
| [google/gemini-agent-platform](./google/gemini-agent-platform) | Traces | Order-support agent on Google ADK calling Gemini on Gemini Enterprise Agent Platform, with a separate orders service (Firestore), Parameter Manager, and Developer Knowledge MCP. A real database outage that the agent recovers from with a snapshot and an escalation ticket; agent and service spans in one trace |
| [k8s-otel-operator](./k8s-otel-operator) | Traces, metrics, logs | Zero-code auto-instrumentation on Kubernetes via the OpenTelemetry Operator |
| [temporal-demo](./temporal-demo) | Metrics, traces, logs | Temporal workflow observability with self-hosted server, Python SDK, and OTel |
| [inngest-demo](./inngest-demo) | Metrics, traces | Inngest Cloud Prometheus export scraped by Prometheus and written to Oodle, plus APM traces through the Datadog Agent |
| [cockroachdb-demo](./cockroachdb-demo) | Metrics | Three-node CockroachDB cluster under `movr` load; OTel Collector scrapes each node's built-in `/_status/vars` Prometheus endpoint; no database config changes |
| [lambda-demo](./lambda-demo) | Metrics, logs, traces | Python AWS Lambda function with the OpenTelemetry collector layer and the Python layer, which loads only the instrumentations the function needs. It sends straight to Oodle, with no CloudWatch in the path. |
| [lambda-otel-exphistogram-demo](./lambda-otel-exphistogram-demo) | Metrics | Lambda latency gauges (OpenTelemetry layers, delta temporality) turned into one exponential histogram by a gateway collector (`signal_to_metrics`, `deltatocumulative`, 15s `interval`). `verify.py` checks count, sum and quantiles in Oodle against the true values |
| [convox-demo](./convox-demo) | Logs | Deploy a Rails app on Convox v2 (AWS ECS) and route each app's logs to Oodle via a host-local Fluent Bit agent (per-app identity resolved from ECS introspection); dual-write to CloudWatch during migration, then single-write to Oodle — no app code changes |

## Agent Observability demos

Each tile on the Oodle **Integrations** page has a demo here that
runs the setup the tile ships. Use these to show an instrumentation
end to end without wiring one up first.

| Oodle tile | Demo | Language |
|---|---|---|
| Langfuse | [langfuse-demo](./langfuse-demo), [langfuse-native-demo](./langfuse-native-demo) | Python, TypeScript |
| Vercel AI SDK | [vercel-ai-sdk-demo](./vercel-ai-sdk-demo) | TypeScript |
| eve | [eve-demo](./eve-demo) | TypeScript |
| Flue | [flue-demo](./flue-demo) | TypeScript |
| OpenLIT | [openlit-demo](./openlit-demo) | Python |
| OpenAI | [openai-demo](./openai-demo) | Python |
| Pydantic AI | [pydantic-ai-demo](./pydantic-ai-demo) | Python |
| Google Gemini | [llmops-otel-demo](./llmops-otel-demo) | Python |
| LiteLLM | [litellm-demo](./litellm-demo) | Python |
| Claude | [claude-opentelemetry-demo](./claude-opentelemetry-demo) | Python |
| LangChain | [langchain-agent-demo](./langchain-agent-demo) | Python |
| LangGraph | [langgraph-agent-demo](./langgraph-agent-demo) | Python, TypeScript |
| Traceloop | [traceloop-demo](./traceloop-demo) | Python |
| OpenCode | [opencode-demo](./opencode-demo) | OpenCode config |

Every one of them exports through an OTel Collector, so the same
setup works whether the collector forwards to Oodle or somewhere
else. Each demo's README names the settings that decide whether the
transcript arrives, because most of them fail silently: the spans
show correct token counts and cost against an empty transcript.


## Getting Started

Every example follows the same pattern:

```bash
cd <integration-directory>
cp .env.example .env
# Edit .env with your Oodle credentials (and any vendor-specific keys)
make up
```

Each setup is self-contained — no shared dependencies between integrations.

## For AI Agents

See [`llms.txt`](./llms.txt) for a machine-readable index of all examples with metadata (languages, signals, config file paths, agent options, and Oodle endpoint reference).

## Development

### Prerequisites

- Go 1.25+
- Docker & Docker Compose
- [pre-commit](https://pre-commit.com/#install) (for git hooks)
- [golangci-lint](https://golangci-lint.run/usage/install/) (for Go linting)

### Setup

Install pre-commit hooks:
```bash
make setup-hooks
```

### Linting and Formatting

```bash
make lint    # Run all linters
make fmt     # Format all Go code
make check   # Run all pre-commit checks
```

## Adding New Integrations

1. Create a top-level folder named after the vendor/tool
2. Organize by setup type (e.g., `single-write/`, `dual-write/`, or by language)
3. Include a README explaining what the integration demonstrates
4. Include a `.env.example` with required variables
5. Include a `Makefile` with `up`, `down`, `clean`, `logs`, and `help` targets
6. Keep each setup completely self-contained
7. Update this README table and `llms.txt` with the new integration
