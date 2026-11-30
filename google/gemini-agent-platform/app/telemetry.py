"""Export ADK's native agent, model, and tool spans to Oodle."""

import os

from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.http import Compression
from opentelemetry.exporter.otlp.proto.http.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor


def capture_content() -> bool:
    return os.environ.get("CAPTURE_CONTENT", "true").lower() == "true"


def setup_telemetry(service_name: str) -> TracerProvider:
    instance = os.environ.get("OODLE_INSTANCE", "").strip()
    api_key = os.environ.get("OODLE_API_KEY", "").strip()
    if not instance or not api_key or instance == "your-instance-id" or api_key == "your-api-key":
        raise ValueError("Set OODLE_INSTANCE and OODLE_API_KEY in .env before running the demo")
    endpoint = os.environ.get("OODLE_OTLP_ENDPOINT") or f"https://{instance}-otlp.collector.oodle.ai"

    # Set before the first agent runs: ADK reads these when it builds a run's
    # telemetry config. The latest GenAI conventions put the transcript in
    # gen_ai.input.messages/gen_ai.output.messages on the spans (SPAN_ONLY), not
    # in log events. NO_CONTENT omits prompts, replies, and tool arguments/results;
    # the legacy gcp.vertex.agent.* content attributes follow the same switch.
    # "http" gives the orders-service HTTP spans the stable HTTP conventions
    # (http.request.method, http.response.status_code, url.full).
    os.environ["OTEL_SEMCONV_STABILITY_OPT_IN"] = "gen_ai_latest_experimental,http"
    os.environ["OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT"] = "SPAN_ONLY" if capture_content() else "NO_CONTENT"
    os.environ["ADK_CAPTURE_MESSAGE_CONTENT_IN_SPANS"] = "true" if capture_content() else "false"

    provider = TracerProvider(resource=Resource.create({
        "service.name": service_name,
        "service.namespace": "oodle-google-demos",
        "cloud.provider": "gcp",
        "cloud.account.id": os.environ.get("GOOGLE_CLOUD_PROJECT", ""),
    }))
    provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(
        endpoint=f"{endpoint.rstrip('/')}/v1/traces",
        headers={"X-OODLE-INSTANCE": instance, "X-API-KEY": api_key},
        compression=Compression.Gzip,
        timeout=10,
    )))
    trace.set_tracer_provider(provider)
    return provider
