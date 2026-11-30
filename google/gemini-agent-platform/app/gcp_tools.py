"""Read-only Google Cloud tools and an explicit fixture backend for offline tests."""

import functools
import json
import os

from google.api_core import exceptions
from google.api_core.retry import Retry, if_exception_type
from opentelemetry import trace
from opentelemetry.trace import SpanKind

DEFAULT_DATABASE = "oodle-gemini-tools"
DEFAULT_PARAMETER = "oodle-gemini-tools-return-policy"
ORDERS_COLLECTION = "orders"
# RETURN_POLICY_STORE=firestore keeps the policy here instead of in Parameter Manager,
# which requires billing; Firestore has a no-billing free tier.
POLICY_COLLECTION = "settings"
POLICY_DOCUMENT = "return-policy"
# ORDERS_OUTAGE=unreachable sends the order lookup to an address that never answers.
# 192.0.2.1 is TEST-NET-1 (RFC 5737): reserved for documentation and never routed.
OUTAGE_ENDPOINT = "192.0.2.1:443"
ORDERS = {
    "ORD-1001": {"item": "wireless headphones", "status": "delivered", "days_since_delivery": 7},
    "ORD-1002": {"item": "coffee grinder", "status": "in transit", "estimated_delivery": "in 2 days"},
    "ORD-1003": {"item": "desk lamp", "status": "delivered", "days_since_delivery": 45},
}
POLICY = {"return_window_days": 30, "condition": "Item must be undamaged", "shipping": "Free returns"}
ESCALATIONS_COLLECTION = "escalations"
# Fixture-mode tickets, so offline runs never write anywhere.
FIXTURE_ESCALATIONS = []


def project_id():
    project = os.environ.get("GOOGLE_CLOUD_PROJECT", "").strip()
    if not project or project == "your-project-id":
        raise RuntimeError("Set GOOGLE_CLOUD_PROJECT in .env")
    return project


def database_id():
    return os.environ.get("FIRESTORE_DATABASE") or DEFAULT_DATABASE


def policy_store():
    store = os.environ.get("RETURN_POLICY_STORE", "parameter-manager")
    if store not in {"parameter-manager", "firestore"}:
        raise ValueError("RETURN_POLICY_STORE must be parameter-manager or firestore")
    return store


def orders_endpoint():
    """None for the real Firestore endpoint, or the unreachable one during an outage."""
    outage = os.environ.get("ORDERS_OUTAGE", "").strip()
    if not outage:
        return None
    if outage != "unreachable":
        raise ValueError("ORDERS_OUTAGE must be empty or unreachable")
    return os.environ.get("ORDERS_OUTAGE_ENDPOINT") or OUTAGE_ENDPOINT


def call_timeout():
    """Total time for one call, retries included."""
    return float(os.environ.get("GCP_CALL_TIMEOUT_SECONDS", "8"))


def parameter_version_name():
    from google.cloud import parametermanager_v1

    return parametermanager_v1.ParameterManagerClient.parameter_version_path(
        project_id(), "global", os.environ.get("RETURN_POLICY_PARAMETER") or DEFAULT_PARAMETER,
        os.environ.get("RETURN_POLICY_VERSION") or "v1")


@functools.cache
def _firestore(project, database, endpoint=None):
    from google.cloud import firestore

    options = {"api_endpoint": endpoint} if endpoint else None
    return firestore.Client(project=project, database=database, client_options=options)


@functools.cache
def _parameters():
    from google.cloud import parametermanager_v1

    return parametermanager_v1.ParameterManagerClient()


def gcp_call(service, method, call, *, server, **attributes):
    """Run one Google Cloud client call inside a CLIENT span.

    ``call`` receives a retry policy bounded by call_timeout(): the client libraries'
    default retries can keep an unreachable backend busy for minutes. Each retried
    failure is a span event, and the span ends with the gRPC status of the last one.
    """
    with trace.get_tracer(__name__).start_as_current_span(f"{service}.{method}", kind=SpanKind.CLIENT, attributes={
        "rpc.system": "grpc", "rpc.service": service, "rpc.method": method, "server.address": server,
        "cloud.provider": "gcp", "cloud.account.id": project_id(), **attributes,
    }) as span:
        def on_error(exc):
            span.add_event("retry", {"exception.type": type(exc).__name__, "exception.message": str(exc)[:300]})

        timeout = call_timeout()
        retry = Retry(predicate=if_exception_type(exceptions.ServiceUnavailable, exceptions.DeadlineExceeded),
                      initial=0.5, maximum=2.0, multiplier=2.0, timeout=timeout, on_error=on_error)
        try:
            return call(retry, timeout)
        except exceptions.GoogleAPIError as exc:
            # A RetryError wraps the last attempt's failure; report that status.
            cause = exc.cause if isinstance(exc, exceptions.RetryError) and exc.cause else exc
            code = getattr(cause, "grpc_status_code", None)
            span.set_attribute("error.type", code.name if code else type(cause).__name__)
            detail = f" after {timeout:g}s of retries" if cause is not exc else ""
            message = getattr(cause, "message", None) or str(cause)
            raise RuntimeError(f"Google Cloud {service}.{method} to {server} failed{detail}: "
                               f"{type(cause).__name__}: {message}") from exc


def firestore_get(document, collection, endpoint=None):
    return gcp_call("google.firestore.v1.Firestore", "BatchGetDocuments",
                    lambda retry, timeout: document.get(retry=retry, timeout=timeout),
                    server=(endpoint or "firestore.googleapis.com").rsplit(":", 1)[0], **{
                        "db.system.name": "gcp.firestore", "db.namespace": database_id(),
                        "db.collection.name": collection})


def fixture_mode():
    mode = os.environ.get("TOOL_DATA_SOURCE", "gcp")
    if mode not in {"gcp", "fixture"}:
        raise ValueError("TOOL_DATA_SOURCE must be gcp or fixture")
    return mode == "fixture"


def lookup_order(order_id):
    if fixture_mode():
        if orders_endpoint():
            raise ValueError("ORDERS_OUTAGE needs TOOL_DATA_SOURCE=gcp: an outage is a real failed call")
        item = ORDERS.get(order_id)
    else:
        endpoint = orders_endpoint()
        document = _firestore(project_id(), database_id(), endpoint).collection(ORDERS_COLLECTION).document(order_id)
        snapshot = firestore_get(document, ORDERS_COLLECTION, endpoint)
        item = snapshot.to_dict() if snapshot.exists else None
    if item is None:
        raise ValueError(f"Order {order_id} was not found")
    return {"order_id": order_id, **item}


def create_escalation(order_id, reason):
    """Open a ticket for a person to follow up. Uses the normal Firestore endpoint even
    during an orders outage: only the orders database is down, not the ticket store."""
    import datetime
    import uuid

    ticket = {"ticket_id": "ESC-" + uuid.uuid4().hex[:8].upper(), "order_id": order_id, "reason": reason,
              "status": "open", "created_at": datetime.datetime.now(datetime.timezone.utc).isoformat()}
    if fixture_mode():
        FIXTURE_ESCALATIONS.append(ticket)
        return ticket
    document = _firestore(project_id(), database_id()).collection(ESCALATIONS_COLLECTION).document(ticket["ticket_id"])
    gcp_call("google.firestore.v1.Firestore", "Commit",
             lambda retry, timeout: document.create(ticket, retry=retry, timeout=timeout),
             server="firestore.googleapis.com", **{
                 "db.system.name": "gcp.firestore", "db.namespace": database_id(),
                 "db.collection.name": ESCALATIONS_COLLECTION, "db.operation.name": "create"})
    return ticket


def get_return_policy():
    if fixture_mode():
        return POLICY.copy()
    if policy_store() == "firestore":
        document = _firestore(project_id(), database_id()).collection(POLICY_COLLECTION).document(POLICY_DOCUMENT)
        snapshot = firestore_get(document, POLICY_COLLECTION)
        if not snapshot.exists:
            raise RuntimeError(f"Firestore document {POLICY_COLLECTION}/{POLICY_DOCUMENT} was not found")
        return snapshot.to_dict()
    from google.cloud import parametermanager_v1

    name = parameter_version_name()
    version = gcp_call("google.cloud.parametermanager.v1.ParameterManager", "GetParameterVersion",
                       lambda retry, timeout: _parameters().get_parameter_version(
                           request={"name": name, "view": parametermanager_v1.View.FULL}, retry=retry, timeout=timeout),
                       server="parametermanager.googleapis.com",
                       **{"gcp.parametermanager.parameter_version": name})
    return json.loads(version.payload.data)
