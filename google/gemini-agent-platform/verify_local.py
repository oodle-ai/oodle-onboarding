"""Exercise the real agent, orders service, Firestore client, and OTLP export against local fakes.

The agent runs in this process with ADK and the real google-genai client; the orders
service runs as its own process, as in the demo. Firestore is a local gRPC server that
both processes reach through FIRESTORE_EMULATOR_HOST. The second run is an outage: the
orders reads fail with UNAVAILABLE, and the agent must fall back to the snapshot and
open a ticket. Nothing leaves localhost.
"""

import asyncio
import datetime
import gzip
import json
import os
import sys
import tempfile
import threading
from concurrent import futures
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import AsyncMock, patch

import grpc
from google.cloud.firestore_v1.types import document, firestore, write
from google.oauth2.credentials import Credentials
from google.protobuf.timestamp_pb2 import Timestamp
from opentelemetry.proto.collector.trace.v1.trace_service_pb2 import ExportTraceServiceRequest

sys.path.insert(0, str(Path(__file__).resolve().parent / "app"))
AGENT_SERVICE = "google-gemini-agent-platform-demo"
ORDERS_SERVICE = "google-demo-orders-service"
DATABASE = "projects/offline-project/databases/oodle-gemini-tools"
otlp_requests = []
model_requests = []
escalations = []
orders_down = False


def call(name, args):
    return {"functionCall": {"name": name, "args": args}}


# Run 1: a normal answer. Run 2: the orders database is down, so the model falls back.
MODEL_PARTS = [
    [call("lookup_order", {"order_id": "ORD-1001"}), call("get_return_policy", {}),
     call("search_google_docs", {"query": "Firestore point-in-time recovery"})],
    [{"text": "Delivered 7 days ago; eligible for a return within 30 days."}],
    [call("lookup_order", {"order_id": "ORD-1001"})],
    [call("get_order_snapshot", {"order_id": "ORD-1001"}), call("get_return_policy", {}),
     call("escalate_to_human", {"order_id": "ORD-1001", "reason": "Order system outage; confirm the live status."})],
    [{"text": "The order system is unavailable. As of the last snapshot ORD-1001 was delivered and is within "
              "the 30-day return window. I opened a support ticket so a person can confirm."}],
]
TOOLS = {"lookup_order", "get_order_snapshot", "escalate_to_human", "get_return_policy", "search_google_docs"}


def value(python_value):
    if isinstance(python_value, int):
        return document.Value(integer_value=python_value)
    return document.Value(string_value=str(python_value))


def batch_get(request, context):
    """BatchGetDocuments for orders and the return policy; orders fail while orders_down."""
    assert request.database == DATABASE, request.database
    name = request.documents[0]
    now = Timestamp(seconds=1796000000)
    if "/documents/orders/" in name:
        if orders_down:
            context.abort(grpc.StatusCode.UNAVAILABLE, "orders database is down")
        data = {"item": "wireless headphones", "status": "delivered", "days_since_delivery": 7}
    elif name.endswith("/documents/settings/return-policy"):
        data = {"return_window_days": 30, "condition": "Item must be undamaged", "shipping": "Free returns"}
    else:
        yield firestore.BatchGetDocumentsResponse(missing=name, read_time=now)
        return
    yield firestore.BatchGetDocumentsResponse(read_time=now, found=document.Document(
        name=name, fields={k: value(v) for k, v in data.items()}, create_time=now, update_time=now))


def commit(request, context):
    """Commit for escalation tickets (document.create); orders_down does not affect it."""
    for item in request.writes:
        assert "/documents/escalations/ESC-" in item.update.name, item.update.name
        escalations.append({k: v.string_value for k, v in item.update.fields.items()})
    now = Timestamp(seconds=1796000000)
    return firestore.CommitResponse(write_results=[write.WriteResult(update_time=now) for _ in request.writes],
                                    commit_time=now)


def firestore_server():
    server = grpc.server(futures.ThreadPoolExecutor(max_workers=8))
    server.add_generic_rpc_handlers([grpc.method_handlers_generic_handler("google.firestore.v1.Firestore", {
        "BatchGetDocuments": grpc.unary_stream_rpc_method_handler(
            batch_get, request_deserializer=firestore.BatchGetDocumentsRequest.deserialize,
            response_serializer=firestore.BatchGetDocumentsResponse.serialize),
        "Commit": grpc.unary_unary_rpc_method_handler(
            commit, request_deserializer=firestore.CommitRequest.deserialize,
            response_serializer=firestore.CommitResponse.serialize),
    })])
    port = server.add_insecure_port("127.0.0.1:0")
    server.start()
    return server, f"127.0.0.1:{port}"


class Receiver(BaseHTTPRequestHandler):
    """OTLP/HTTP trace receiver for both processes."""

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.headers.get("Content-Encoding") == "gzip":
            body = gzip.decompress(body)
        otlp_requests.append((self.path, dict(self.headers), ExportTraceServiceRequest.FromString(body)))
        self.send_response(200)
        self.send_header("Content-Type", "application/x-protobuf")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


class Gemini(BaseHTTPRequestHandler):
    """The generateContent method of the Agent Platform (Vertex AI) Gemini API."""

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        model_requests.append((self.path, dict(self.headers), request))
        body = json.dumps({
            "candidates": [{"content": {"role": "model", "parts": MODEL_PARTS[len(model_requests) - 1]},
                            "finishReason": "STOP"}],
            "usageMetadata": {"promptTokenCount": 20, "candidatesTokenCount": 10, "totalTokenCount": 30},
            "modelVersion": "gemini-3.8-flash", "responseId": f"response-{len(model_requests)}",
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def serve(handler):
    server = ThreadingHTTPServer(("127.0.0.1", 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, thread


def collect_spans():
    """Every exported span with its service name, checking the exporter headers."""
    spans = []
    for path, headers, request in otlp_requests:
        assert path == "/v1/traces"
        headers = {key.lower(): value for key, value in headers.items()}
        assert headers["x-api-key"] == "offline-test-key"
        assert headers["x-oodle-instance"] == "offline-test"
        assert headers["content-encoding"] == "gzip"
        for resource in request.resource_spans:
            service = next(a.value.string_value for a in resource.resource.attributes if a.key == "service.name")
            for scope in resource.scope_spans:
                spans.extend((service, span) for span in scope.spans)
    return spans


def attrs(span):
    return {a.key: a.value for a in span.attributes}


def only_child(spans, parent, predicate):
    children = [s for _, s in spans if s.parent_span_id == parent.span_id and predicate(s)]
    assert len(children) == 1, (parent.name, [s.name for _, s in spans if s.parent_span_id == parent.span_id])
    return children[0]


def main():
    global orders_down
    receiver, receiver_thread = serve(Receiver)
    model, model_thread = serve(Gemini)
    db_server, db_address = firestore_server()
    snapshot_dir = tempfile.TemporaryDirectory()
    snapshot = Path(snapshot_dir.name) / "orders-snapshot.json"
    as_of = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(minutes=30)).isoformat()
    snapshot.write_text(json.dumps({"as_of": as_of, "orders": {"ORD-1001": {
        "item": "wireless headphones", "status": "delivered", "days_since_delivery": 7}}}))
    # Inherited by the orders-service process.
    os.environ.update({
        "TOOL_DATA_SOURCE": "gcp", "RETURN_POLICY_STORE": "firestore", "FIRESTORE_EMULATOR_HOST": db_address,
        "GCP_CALL_TIMEOUT_SECONDS": "1.5", "ORDERS_SNAPSHOT_FILE": str(snapshot),
        "OODLE_INSTANCE": "offline-test", "OODLE_API_KEY": "offline-test-key",
        "OODLE_OTLP_ENDPOINT": f"http://127.0.0.1:{receiver.server_port}",
        "GOOGLE_CLOUD_PROJECT": "offline-project", "GOOGLE_CLOUD_LOCATION": "global",
        "GEMINI_BACKEND": "agent-platform", "GEMINI_MODEL": "gemini-3.8-flash",
        # The genai client's documented override for the Vertex AI base URL.
        "GOOGLE_VERTEX_BASE_URL": f"http://127.0.0.1:{model.server_port}/",
    })
    for name in ("ORDERS_SERVICE_URL", "ORDERS_OUTAGE", "FIRESTORE_DATABASE"):
        os.environ.pop(name, None)
    from telemetry import setup_telemetry

    provider = setup_telemetry(AGENT_SERVICE)
    from orders_client import orders_service
    from support_agent import DEFAULT_PROMPT, gemini_model, run_agent

    # Free tier: GEMINI_BACKEND=gemini-api builds a Gemini Developer API client from the API key.
    with patch.dict(os.environ, {"GEMINI_BACKEND": "gemini-api", "GEMINI_API_KEY": "offline-api-key"}):
        api_client = gemini_model().client._api_client
        assert not api_client.vertexai and api_client.api_key == "offline-api-key"

    results = []
    try:
        adc = (Credentials(token="offline-adc-token"), "offline-project")
        with patch("google.auth.default", return_value=adc), patch(
                "mcp_tools.search_google_docs", AsyncMock(return_value={"results": "offline documentation"})) as docs:
            with orders_service():
                results.append(asyncio.run(run_agent(DEFAULT_PROMPT)))
            orders_down = True
            with orders_service():
                results.append(asyncio.run(run_agent("Where is order ORD-1001, and can I still return it?")))
        docs.assert_awaited_once_with("Firestore point-in-time recovery")

        assert len(model_requests) == len(MODEL_PARTS), len(model_requests)
        for path, headers, request in model_requests:
            assert path.endswith("/projects/offline-project/locations/global/publishers/google/models/"
                                 "gemini-3.8-flash:generateContent"), path
            headers = {key.lower(): value for key, value in headers.items()}
            assert headers["authorization"] == "Bearer offline-adc-token"
            declared = {f["name"] for tool in request["tools"] for f in tool["functionDeclarations"]}
            assert declared == TOOLS, declared
        tool_results = json.dumps(model_requests[1][2]["contents"][-1])
        assert tool_results.count("functionResponse") == 3 and "days_since_delivery" in tool_results, tool_results
        outage = json.dumps(model_requests[3][2]["contents"][-1])
        assert "Order system unavailable (HTTP 503)" in outage and "ServiceUnavailable" in outage, outage
        recovery = json.dumps(model_requests[4][2]["contents"][-1])
        assert '\\"source\\": \\"snapshot\\"' in recovery or '"source": "snapshot"' in recovery, recovery
        assert as_of in recovery and "ESC-" in recovery, recovery
        assert len(escalations) == 1 and escalations[0]["order_id"] == "ORD-1001", escalations
        provider.force_flush()

        spans = collect_spans()
        assert {service for service, _ in spans} == {AGENT_SERVICE, ORDERS_SERVICE}, {s for s, _ in spans}
        all_attrs = [attrs(span) for _, span in spans]
        operations = [a["gen_ai.operation.name"].string_value for a in all_attrs if "gen_ai.operation.name" in a]
        assert operations.count("invoke_agent") == 2, operations
        assert operations.count("generate_content") == 5, operations
        # ADK adds one "execute_tool (merged)" span when a model turn calls tools in parallel.
        tool_spans = sorted(s.name for _, s in spans if s.name.startswith("execute_tool "))
        assert tool_spans == sorted([
            "execute_tool lookup_order", "execute_tool get_return_policy", "execute_tool search_google_docs",
            "execute_tool (merged)", "execute_tool lookup_order", "execute_tool get_order_snapshot",
            "execute_tool escalate_to_human", "execute_tool get_return_policy", "execute_tool (merged)"]), tool_spans
        failed_tools = [s for _, s in spans if s.name.startswith("execute_tool ") and s.status.code == 2]
        assert [s.name for s in failed_tools] == ["execute_tool lookup_order"], [s.name for s in failed_tools]

        # The outage, followed across both processes: tool → HTTP client → orders-service → Firestore.
        failed_tool = failed_tools[0]
        client = only_child(spans, failed_tool, lambda s: s.kind == s.SPAN_KIND_CLIENT)
        assert client.status.code == 2 and attrs(client)["http.response.status_code"].int_value == 503
        server = only_child(spans, client, lambda s: s.kind == s.SPAN_KIND_SERVER)
        assert server.name == "GET /orders/{order_id}" and server.status.code == 2, server.name
        assert ("google-demo-orders-service", server) in [(svc, s) for svc, s in spans if s is server]
        database = only_child(spans, server, lambda s: s.name == "google.firestore.v1.Firestore.BatchGetDocuments")
        assert database.status.code == 2 and attrs(database)["error.type"].string_value == "UNAVAILABLE"
        assert sum(e.name == "retry" for e in database.events) >= 1, list(database.events)

        # The recovery: a snapshot read and a ticket write, both through the orders service.
        trace_two = failed_tool.trace_id
        snapshot_read = [s for _, s in spans if s.name == "orders.snapshot.read" and s.trace_id == trace_two]
        assert len(snapshot_read) == 1 and attrs(snapshot_read[0])["orders.snapshot.hit"].bool_value
        assert attrs(snapshot_read[0])["orders.snapshot.as_of"].string_value == as_of
        writes = [s for _, s in spans if s.name == "google.firestore.v1.Firestore.Commit"]
        assert len(writes) == 1 and writes[0].status.code != 2 and writes[0].trace_id == trace_two
        assert attrs(writes[0])["db.collection.name"].string_value == "escalations"

        assert any(a.get("gen_ai.usage.input_tokens") and a["gen_ai.usage.input_tokens"].int_value == 20
                   for a in all_attrs)
        conversations = {a["gen_ai.conversation.id"].string_value for a in all_attrs if "gen_ai.conversation.id" in a}
        assert conversations == {r["session_id"] for r in results}, conversations
        content_keys = ("gen_ai.input.messages", "gen_ai.output.messages", "gen_ai.system_instructions",
                        "gen_ai.tool.call.arguments", "gen_ai.tool.call.result", "gcp.vertex.agent.llm_request",
                        "gcp.vertex.agent.llm_response", "gcp.vertex.agent.tool_call_args", "gcp.vertex.agent.tool_response")
        content = [a[k].string_value for a in all_attrs for k in content_keys if k in a]
        if os.environ.get("CAPTURE_CONTENT", "true").lower() == "true":
            assert any("ORD-1001" in text for text in content), "Transcript is missing"
        else:
            assert not content, content
        # Both processes' spans land in the run's two traces, with every parent present.
        trace_ids = {span.trace_id.hex() for _, span in spans}
        assert trace_ids == {result["trace_id"] for result in results}, (trace_ids, results)
        assert len({(s.trace_id, s.span_id) for _, s in spans}) == len(spans), "Duplicate export"
        span_ids = {s.span_id for _, s in spans}
        assert all(not s.parent_span_id or s.parent_span_id in span_ids for _, s in spans), "Broken parent links"
        assert "30 days" in results[0]["answer"]
        assert "ticket" in results[1]["answer"]
        print(json.dumps({"passed": True, "traces": len(trace_ids), "spans": len(spans),
                          "services": sorted({s for s, _ in spans}), "escalations": len(escalations)}))
    finally:
        provider.shutdown()
        db_server.stop(None)
        snapshot_dir.cleanup()
        for server_, thread in ((receiver, receiver_thread), (model, model_thread)):
            server_.shutdown()
            server_.server_close()
            thread.join()


if __name__ == "__main__":
    main()
