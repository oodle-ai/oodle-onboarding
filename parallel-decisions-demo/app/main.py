"""Parallel Decisions API observability demo.

Three uses of POST /v1/decisions, each traced to Oodle through an
OTel Collector: enrich a CRM record, gate an agent action on whether
a claim is still true, and route a batch of inbound leads.

The Parallel SDK has no Decisions method yet, so this calls the REST
endpoint directly and writes the GenAI spans by hand.
"""

import asyncio
import json
import os
from contextlib import contextmanager

import httpx
import uvicorn
from fastapi import FastAPI, HTTPException
from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.http.trace_exporter import (
    OTLPSpanExporter,
)
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from opentelemetry.trace import SpanKind
from pydantic import BaseModel, Field

SERVICE_NAME = "parallel-decisions-demo"
DECISIONS_URL = "https://api.parallel.ai/v1/decisions"

# fast is the only documented mode, and the default when none is sent.
MODEL = "decisions-fast"

# The rate limit is 600 POSTs a minute. Ten in flight stays well under
# it at the documented latency of 200 ms to 1 s.
LEAD_CONCURRENCY = 10

# A guardrail only proceeds on strong evidence. Below BLOCK_BELOW it
# holds the action: a low value can mean the evidence is missing, not
# that the claim is false, so the verdict is "don't act", not "false".
PROCEED_ABOVE = 0.9
BLOCK_BELOW = 0.2

app = FastAPI(title="Parallel Decisions Demo")
tracer = trace.get_tracer(SERVICE_NAME)
client = httpx.AsyncClient(timeout=30)


def setup_opentelemetry():
    provider = TracerProvider(
        resource=Resource.create({"service.name": SERVICE_NAME})
    )
    provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter()))
    trace.set_tracer_provider(provider)


def transcript(role, payload):
    """Serialize a payload as one GenAI semconv message."""
    return json.dumps(
        [
            {
                "role": role,
                "parts": [{"type": "text", "content": json.dumps(payload)}],
            }
        ]
    )


@contextmanager
def agent_span(agent, request):
    """Root span for one request, so the trace opens with its input."""
    with tracer.start_as_current_span(f"invoke_agent {agent}") as span:
        span.set_attributes(
            {
                "gen_ai.operation.name": "invoke_agent",
                "gen_ai.provider.name": "parallel",
                "gen_ai.agent.name": agent,
                "gen_ai.input.messages": transcript("user", request),
            }
        )
        yield span


def finish(span, result):
    """Record the outcome on the root span and return it to the caller."""
    span.set_attribute(
        "gen_ai.output.messages", transcript("assistant", result)
    )
    trace_id = format(span.get_span_context().trace_id, "032x")
    return {**result, "trace_id": trace_id}


def error_detail(response):
    """Read Parallel's error body.

    Only validation errors use the documented ErrorResponse. A bad key
    returns {"code": 16, "message": ...}, so fall back to the raw text.
    """
    try:
        error = response.json()["error"]
        return f"{error['message']} (ref_id {error['ref_id']})"
    except (ValueError, KeyError, TypeError):
        return response.text[:500]


async def decide(name, state, questions, advanced_settings=None):
    """One POST /v1/decisions call, wrapped in a GenAI span.

    Exceptions leave through the span, which records them and marks it
    ERROR. A refusal does not: it is a 200 with no value in it, so it
    is counted here or it is invisible.
    """
    body = {"state": state, "questions": questions}
    if advanced_settings:
        body["advanced_settings"] = advanced_settings

    with tracer.start_as_current_span(
        f"decide {name}", kind=SpanKind.CLIENT
    ) as span:
        span.set_attributes(
            {
                # A standard operation name, so Oodle counts this as a
                # model call. A custom one ("decide") lists the trace
                # but drops its tokens and its node in the agent graph.
                "gen_ai.operation.name": "generate_content",
                "gen_ai.provider.name": "parallel",
                "gen_ai.request.model": MODEL,
                "gen_ai.input.messages": transcript("user", body),
                "parallel.decision.questions": list(questions),
            }
        )
        try:
            response = await client.post(
                DECISIONS_URL,
                headers={"x-api-key": os.environ["PARALLEL_API_KEY"]},
                json=body,
            )
        except httpx.HTTPError as exc:
            raise HTTPException(502, f"Parallel unreachable: {exc!r}") from exc

        span.set_attribute("http.response.status_code", response.status_code)
        if response.is_error:
            span.set_attribute("error.type", str(response.status_code))
            raise HTTPException(
                502,
                f"Parallel returned {response.status_code}: "
                f"{error_detail(response)}",
            )

        decision = response.json()
        answers = decision["answers"]
        citations = decision["citations"]
        span.set_attributes(
            {
                "gen_ai.response.id": decision["decision_id"],
                "gen_ai.response.model": f"decisions-{decision['mode']}",
                "gen_ai.usage.input_tokens": decision["usage"]["input_tokens"],
                "gen_ai.usage.output_tokens": decision["usage"][
                    "output_tokens"
                ],
                # Citations belong to the whole request, not to one
                # answer. They stay in the transcript because they are
                # the only record of what the decision was based on.
                "gen_ai.output.messages": transcript(
                    "assistant", {"answers": answers, "citations": citations}
                ),
                "parallel.decision.citation_count": len(citations),
                "parallel.decision.refusal_count": sum(
                    answer["type"] == "refusal" for answer in answers.values()
                ),
            }
        )
        return decision


# --- Enrichment: several questions about one company, one retrieval ---


class EnrichRequest(BaseModel):
    company: str = "Vercel"
    website: str = "https://vercel.com"


ENRICH_QUESTIONS = {
    "employee_band": {
        "type": "choice",
        "instructions": "How many people does this company employ today?",
        "criteria": {
            "1_100": "100 employees or fewer.",
            "101_500": "Between 101 and 500 employees.",
            "501_5000": "Between 501 and 5,000 employees.",
            "5001_plus": "More than 5,000 employees.",
            "unknown": "No reliable public headcount exists.",
        },
    },
    "has_public_api": {
        "type": "noul",
        "instructions": "Does this company offer a documented public API?",
    },
    "has_enterprise_plan": {
        "type": "noul",
        "instructions": "Does this company sell an enterprise plan?",
    },
    "agent_focus": {
        "type": "score",
        "instructions": "How central are AI agents to this company's product?",
        "criteria": [
            "Not mentioned.",
            "A side feature.",
            "A major product line.",
            "The core product.",
        ],
    },
}


@app.post("/enrich")
async def enrich(req: EnrichRequest):
    """One call answers every field of a CRM record."""
    with agent_span("crm-enrichment", req.model_dump()) as span:
        decision = await decide("enrich", req.model_dump(), ENRICH_QUESTIONS)
        return finish(
            span,
            {
                "company": req.company,
                "decision_id": decision["decision_id"],
                "answers": decision["answers"],
                "citations": [c["url"] for c in decision["citations"]],
            },
        )


# --- Guardrail: check a claim before an agent acts on it ---


class GuardrailRequest(BaseModel):
    claim: str = "California SB 253 climate disclosure rules apply in 2026."
    action: str = "Email the compliance reminder to California customers."
    location: str | None = Field(
        default=None,
        description="ISO 3166-1 alpha-2 code to ground the search in.",
    )


def verdict_for(answer):
    """A refusal is no evidence either way, so a person decides."""
    if answer["type"] == "refusal":
        return "review"
    if answer["noul"] >= PROCEED_ABOVE:
        return "proceed"
    if answer["noul"] < BLOCK_BELOW:
        return "block"
    return "review"


@app.post("/guardrail")
async def guardrail(req: GuardrailRequest):
    """Decide whether an agent may act on a claim it is holding."""
    with agent_span("action-guardrail", req.model_dump()) as span:
        decision = await decide(
            "guardrail",
            {"claim": req.claim, "proposed_action": req.action},
            {
                "claim_is_current": {
                    "type": "noul",
                    "instructions": "Is this claim true today?",
                    "criteria": {
                        "true": "Current public sources support the claim.",
                        "false": "The claim is outdated or contradicted.",
                    },
                }
            },
            {"location": req.location} if req.location else None,
        )
        answer = decision["answers"]["claim_is_current"]
        verdict = verdict_for(answer)
        span.set_attribute("parallel.guardrail.verdict", verdict)
        return finish(
            span,
            {
                "verdict": verdict,
                "probability": answer.get("noul"),
                "action": req.action,
                "decision_id": decision["decision_id"],
                "citations": [c["url"] for c in decision["citations"]],
            },
        )


# --- Lead routing: one decision per lead, run concurrently ---


class Lead(BaseModel):
    company: str
    message: str


class LeadsRequest(BaseModel):
    leads: list[Lead] = [
        Lead(company="Stripe", message="We need a quote for 2,000 seats."),
        Lead(company="Linear", message="Can we run a pilot next quarter?"),
        Lead(company="Clay", message="Just curious what this costs."),
        Lead(
            company="Hollowbrook Pottery Co-op",
            message="Do you have a free plan?",
        ),
    ]


LEAD_QUESTIONS = {
    "segment": {
        "type": "choice",
        "instructions": "Which sales segment does this company belong to?",
        "criteria": {
            "enterprise": "More than 2,000 employees.",
            "mid_market": "Between 100 and 2,000 employees.",
            "smb": "Fewer than 100 employees.",
            "unknown": "The company cannot be identified.",
        },
    },
    "buying_intent": {
        "type": "score",
        "instructions": "How ready to buy does this message sound?",
        "criteria": [
            "Browsing.",
            "Evaluating.",
            "Ready to buy.",
        ],
    },
}


async def route_lead(lead, slots):
    """Route one lead. A lead that can't be decided goes to a person."""
    async with slots:
        try:
            decision = await decide(
                "route_lead", lead.model_dump(), LEAD_QUESTIONS
            )
        except HTTPException as exc:
            return {
                "company": lead.company,
                "queue": "manual_review",
                "reason": exc.detail,
            }

    segment = decision["answers"]["segment"]
    intent = decision["answers"]["buying_intent"]
    if segment["type"] == "refusal":
        return {
            "company": lead.company,
            "queue": "manual_review",
            "reason": "refused",
        }
    queue = segment["choice"]
    return {
        "company": lead.company,
        "queue": "manual_review" if queue == "unknown" else queue,
        "priority": intent.get("score", 0) >= 1.5,
        "decision_id": decision["decision_id"],
    }


@app.post("/route-leads")
async def route_leads(req: LeadsRequest):
    """Fan out one decision per lead under a single trace."""
    with agent_span("lead-router", req.model_dump()) as span:
        slots = asyncio.Semaphore(LEAD_CONCURRENCY)
        routed = await asyncio.gather(
            *(route_lead(lead, slots) for lead in req.leads)
        )
        span.set_attribute(
            "parallel.leads.manual_review",
            sum(lead["queue"] == "manual_review" for lead in routed),
        )
        return finish(span, {"leads": routed})


@app.get("/health")
def health():
    return {"status": "ok"}


if __name__ == "__main__":
    setup_opentelemetry()
    uvicorn.run(app, host="0.0.0.0", port=int(os.environ.get("PORT", "8103")))
