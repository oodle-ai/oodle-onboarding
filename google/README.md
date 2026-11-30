# Google agent demos

An independent Python order-support demo, with agent and tool traces sent
directly to Oodle over OTLP/HTTP.

| Demo | Where the agent runs | Model |
|---|---|---|
| [gemini-agent-platform](./gemini-agent-platform) | Locally, as a one-shot CLI built on the Agent Development Kit (ADK) | Gemini on Gemini Enterprise Agent Platform (formerly Vertex AI) |

Orders sit behind a separate orders service (its own process and Oodle service) that
reads fictional orders from Firestore. The return policy is in Parameter Manager (or
Firestore on the free tier), and documentation search goes through the Google-hosted
Developer Knowledge MCP server. The demo shows successful model/tool round trips across
both services, and a real outage of the orders database. During the outage the agent
recovers by answering from a snapshot and opening a ticket. It is the Google Cloud
counterpart of
[amazon/bedrock](../amazon/bedrock).

This example covers agent traces: prompts, answers, model calls, token usage, tool
calls, latency, and errors, from ADK's native GenAI spans, joined with the orders
service's HTTP and Firestore spans in the same trace. It does not configure
Cloud Trace, Cloud Logging, or infrastructure metrics.

`make tools-deploy`, `make tools-check`, and `make tools-destroy` manage and check
the tool resources. The tool check makes real Google Cloud/MCP calls without a model
and emits a clearly labeled diagnostic trace.
