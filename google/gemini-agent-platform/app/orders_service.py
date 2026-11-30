"""The orders service the agent calls over HTTP, run as its own process and Oodle service.

GET  /orders/{order_id}           Firestore read; 503 when the orders database is down
GET  /orders/{order_id}/snapshot  last-known-good copy, for answering during an outage
POST /escalations                 open a ticket for a person (Firestore write)

`make demo` and `make error` start it automatically; `make orders-service` runs it alone.
"""

import argparse
import datetime
import json
import os
from pathlib import Path

from dotenv import load_dotenv
from opentelemetry import trace

import gcp_tools
from telemetry import setup_telemetry

ROOT = Path(__file__).resolve().parents[1]
SERVICE_NAME = "google-demo-orders-service"


def snapshot_path():
    return Path(os.environ.get("ORDERS_SNAPSHOT_FILE") or ROOT / ".orders-snapshot.json")


def load_snapshot():
    """The last export of the orders collection; make tools-deploy (or make snapshot) writes it."""
    if gcp_tools.fixture_mode():
        as_of = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=1)
        return {"as_of": as_of.isoformat(), "orders": gcp_tools.ORDERS}
    path = snapshot_path()
    return json.loads(path.read_text()) if path.exists() else None


def create_app(provider=None):
    from contextlib import asynccontextmanager

    from fastapi import FastAPI
    from fastapi.responses import JSONResponse
    from pydantic import BaseModel, Field

    @asynccontextmanager
    async def lifespan(app):
        yield
        # Flush here, during uvicorn's graceful shutdown: uvicorn re-raises SIGTERM
        # afterwards, so code after uvicorn.run() would never run.
        if provider is not None:
            provider.shutdown()

    app = FastAPI(title="orders-service", lifespan=lifespan)
    tracer = trace.get_tracer(__name__)

    class Escalation(BaseModel):
        order_id: str = Field(min_length=1, max_length=64)
        reason: str = Field(min_length=1, max_length=500)

    @app.get("/healthz")
    def healthz():
        return {"ok": True}

    @app.get("/orders/{order_id}")
    def get_order(order_id: str):
        try:
            return gcp_tools.lookup_order(order_id)
        except ValueError as exc:
            return JSONResponse(status_code=404, content={"error": str(exc)})
        except RuntimeError as exc:
            # The database call failed after its retries: report the outage, not a 500 bug.
            return JSONResponse(status_code=503, headers={"Retry-After": "60"},
                                content={"error": "orders database unavailable", "detail": str(exc)})

    @app.get("/orders/{order_id}/snapshot")
    def get_order_snapshot(order_id: str):
        with tracer.start_as_current_span("orders.snapshot.read", attributes={"orders.order_id": order_id}) as span:
            snapshot = load_snapshot()
            if snapshot is None:
                span.set_attribute("orders.snapshot.available", False)
                return JSONResponse(status_code=503, content={"error": "no orders snapshot is available"})
            as_of = datetime.datetime.fromisoformat(snapshot["as_of"])
            age = (datetime.datetime.now(datetime.timezone.utc) - as_of).total_seconds()
            item = snapshot["orders"].get(order_id)
            span.set_attributes({"orders.snapshot.available": True, "orders.snapshot.as_of": snapshot["as_of"],
                                 "orders.snapshot.age_seconds": int(age), "orders.snapshot.hit": item is not None})
            if item is None:
                return JSONResponse(status_code=404, content={"error": f"Order {order_id} is not in the snapshot"})
            return {"order_id": order_id, **item, "source": "snapshot", "as_of": snapshot["as_of"]}

    @app.post("/escalations", status_code=201)
    def escalate(body: Escalation):
        try:
            return gcp_tools.create_escalation(body.order_id, body.reason)
        except RuntimeError as exc:
            return JSONResponse(status_code=503, content={"error": "ticket store unavailable", "detail": str(exc)})

    return app


def main():
    load_dotenv(ROOT / ".env")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=int(os.environ.get("ORDERS_SERVICE_PORT", "8081")))
    args = parser.parse_args()
    provider = setup_telemetry(SERVICE_NAME)
    import uvicorn
    from opentelemetry.instrumentation.fastapi import FastAPIInstrumentor

    app = create_app(provider)
    # One SERVER span per request, continuing the caller's trace from its traceparent header.
    # Startup health checks are not traced: they would each be a separate one-span trace.
    FastAPIInstrumentor.instrument_app(app, tracer_provider=provider, excluded_urls="healthz",
                                       exclude_spans=["receive", "send"])
    uvicorn.run(app, host="127.0.0.1", port=args.port, log_level="warning")


if __name__ == "__main__":
    main()
