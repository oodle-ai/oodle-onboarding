"""Check the app and its spans with no network and no API key.

The Decisions API is replaced by a handler that returns the shapes
the docs publish, including a refusal, a 401 and a 429.
"""

import json
import os
from pathlib import Path

import httpx
import main
from fastapi.testclient import TestClient
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import (
    InMemorySpanExporter,
)
from opentelemetry.trace import StatusCode

os.environ["PARALLEL_API_KEY"] = "offline-key"

exporter = InMemorySpanExporter()
provider = TracerProvider()
provider.add_span_processor(SimpleSpanProcessor(exporter))
trace.set_tracer_provider(provider)

requests = []
CITATION = {"url": "https://example.com", "title": "Source", "excerpts": ["x"]}


def decision(answers):
    return httpx.Response(
        200,
        json={
            "mode": "fast",
            "answers": answers,
            "usage": {"input_tokens": 4212, "output_tokens": 0},
            "citations": [CITATION],
            "decision_id": "decisions_34b4be1b1405e19ba5516d9bb76c56ad",
        },
    )


def error(status, message):
    return httpx.Response(
        status,
        json={"type": "error", "error": {"ref_id": "ref", "message": message}},
    )


def noul(value):
    return {"type": "noul", "noul": value}


def lead_answers(choice):
    return {
        "segment": {
            "type": "choice",
            "choice": choice,
            "probabilities": {choice: 1.0},
        },
        "buying_intent": {
            "type": "score",
            "score": 1.7,
            "legend": {"0": "a", "1": "b", "2": "c"},
            "probabilities": {"0": 0.1, "1": 0.1, "2": 0.8},
        },
    }


def parallel(request):
    assert str(request.url) == main.DECISIONS_URL
    assert request.headers["x-api-key"] == "offline-key"
    body = json.loads(request.content)
    requests.append(body)
    state = body["state"]

    if state.get("company") == "BadKey":
        # Captured from the live API. Not the documented ErrorResponse.
        return httpx.Response(
            401, json={"code": 16, "message": "Invalid API key (C.1)"}
        )
    if "employee_band" in body["questions"]:
        return decision(
            {
                "employee_band": {
                    "type": "choice",
                    "choice": "501_5000",
                    "probabilities": {"501_5000": 0.99},
                },
                "has_public_api": noul(0.99),
                "has_enterprise_plan": {"type": "refusal"},
                "agent_focus": {
                    "type": "score",
                    "score": 2.2,
                    "legend": {"0": "a"},
                    "probabilities": {"0": 1.0},
                },
            }
        )
    if "claim" in state:
        claims = {
            "current": noul(0.97),
            "stale": noul(0.03),
            "unclear": noul(0.5),
            "refused": {"type": "refusal"},
        }
        return decision({"claim_is_current": claims[state["claim"]]})
    if state["company"] == "RateLimited":
        return error(429, "Too many requests.")
    if state["company"] == "Refused":
        return decision(
            {
                "segment": {"type": "refusal"},
                "buying_intent": {"type": "refusal"},
            }
        )
    if state["company"] == "Nobody":
        return decision(lead_answers("unknown"))
    return decision(lead_answers("enterprise"))


main.client = httpx.AsyncClient(transport=httpx.MockTransport(parallel))
app = TestClient(main.app)


def spans():
    # FastAPI emits its own server and endpoint spans around these.
    finished = [
        span
        for span in exporter.get_finished_spans()
        if span.instrumentation_scope.name == main.SERVICE_NAME
    ]
    exporter.clear()
    requests_seen = list(requests)
    requests.clear()
    return finished, requests_seen


def check_enrich():
    response = app.post("/enrich", json={})
    assert response.status_code == 200, response.text
    assert response.json()["answers"]["has_public_api"]["noul"] == 0.99

    (child, root), sent = spans()
    assert len(sent) == 1 and len(sent[0]["questions"]) == 4
    assert "advanced_settings" not in sent[0]
    assert child.name == "decide enrich"
    assert root.name == "invoke_agent crm-enrichment"
    assert child.parent.span_id == root.context.span_id
    assert format(root.context.trace_id, "032x") == response.json()["trace_id"]

    attrs = child.attributes
    assert attrs["gen_ai.provider.name"] == "parallel"
    assert attrs["gen_ai.response.model"] == "decisions-fast"
    assert attrs["gen_ai.response.id"].startswith("decisions_")
    assert attrs["gen_ai.usage.input_tokens"] == 4212
    assert attrs["parallel.decision.refusal_count"] == 1
    assert attrs["parallel.decision.citation_count"] == 1
    assert "employee_band" in attrs["gen_ai.input.messages"]
    assert "example.com" in attrs["gen_ai.output.messages"]
    assert "gen_ai.input.messages" in root.attributes
    assert "gen_ai.output.messages" in root.attributes

    # A refusal is a 200, so the span must not read as a failure.
    assert child.status.status_code != StatusCode.ERROR


def check_guardrail():
    expected = {
        "current": "proceed",
        "stale": "block",
        "unclear": "review",
        "refused": "review",
    }
    for claim, verdict in expected.items():
        response = app.post(
            "/guardrail", json={"claim": claim, "action": "act"}
        )
        assert response.status_code == 200, response.text
        assert response.json()["verdict"] == verdict, claim
        (_, root), _ = spans()
        assert root.attributes["parallel.guardrail.verdict"] == verdict

    app.post("/guardrail", json={"claim": "current", "location": "gb"})
    _, sent = spans()
    assert sent[0]["advanced_settings"] == {"location": "gb"}


def check_leads():
    names = ["Acme", "Nobody", "Refused", "RateLimited"]
    leads = [{"company": name, "message": "hi"} for name in names]
    response = app.post("/route-leads", json={"leads": leads})
    assert response.status_code == 200, response.text
    routed = {lead["company"]: lead for lead in response.json()["leads"]}

    assert routed["Acme"]["queue"] == "enterprise"
    assert routed["Acme"]["priority"] is True
    assert routed["Nobody"]["queue"] == "manual_review"
    assert routed["Refused"]["reason"] == "refused"
    assert "429" in routed["RateLimited"]["reason"]
    assert "(ref_id ref)" in routed["RateLimited"]["reason"]

    finished, _ = spans()
    assert len(finished) == 5
    assert len({span.context.trace_id for span in finished}) == 1
    root = next(s for s in finished if s.name.startswith("invoke_agent"))
    assert root.attributes["parallel.leads.manual_review"] == 3
    assert root.status.status_code != StatusCode.ERROR
    failed = [s for s in finished if s.status.status_code == StatusCode.ERROR]
    assert len(failed) == 1
    assert failed[0].attributes["error.type"] == "429"

    assert len(app.post("/route-leads", json={}).json()["leads"]) == 4
    spans()


def check_upstream_error():
    response = app.post("/enrich", json={"company": "BadKey"})
    assert response.status_code == 502, response.text
    assert "Invalid API key (C.1)" in response.json()["detail"]

    (child, root), _ = spans()
    assert child.status.status_code == StatusCode.ERROR
    assert child.attributes["http.response.status_code"] == 401
    assert "gen_ai.input.messages" in child.attributes
    assert root.status.status_code == StatusCode.ERROR


for check in (
    check_enrich,
    check_guardrail,
    check_leads,
    check_upstream_error,
):
    check()
    print(f"ok {check.__name__}")

print(f"passed: {Path(__file__).name}")
