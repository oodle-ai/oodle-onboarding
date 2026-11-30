"""Verify Google Cloud client requests and the real MCP client protocol against local boundaries."""

import asyncio
import json
import os
import sys
import threading
from concurrent import futures
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

import google.auth.credentials
import grpc
from google.cloud import parametermanager_v1
from google.cloud.firestore_v1.types import document, firestore
from google.cloud.parametermanager_v1.services.parameter_manager.transports import ParameterManagerGrpcTransport
from google.protobuf.timestamp_pb2 import Timestamp
from opentelemetry import trace
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import SimpleSpanProcessor
from opentelemetry.sdk.trace.export.in_memory_span_exporter import InMemorySpanExporter

sys.path.insert(0, str(Path(__file__).resolve().parent / "app"))
import gcp_tools  # noqa: E402
import mcp_tools  # noqa: E402

DATABASE = "projects/test-project/databases/test-db"
POLICY_VERSION = "projects/test-project/locations/global/parameters/test-policy/versions/v1"
grpc_requests = []
# Queued results for Firestore reads: "found", "missing", or a gRPC status code.
firestore_results = []
mcp_requests = []
fail_mcp = False


def batch_get(request, context):
    grpc_requests.append(("BatchGetDocuments", request))
    assert request.database == DATABASE, request.database
    name = request.documents[0]
    now = Timestamp(seconds=1796000000)
    if name == DATABASE + "/documents/settings/return-policy":
        fields = {"return_window_days": document.Value(integer_value=30),
                  "condition": document.Value(string_value="Item must be undamaged"),
                  "shipping": document.Value(string_value="Free returns")}
        yield firestore.BatchGetDocumentsResponse(read_time=now, found=document.Document(
            name=name, fields=fields, create_time=now, update_time=now))
        return
    assert name == DATABASE + "/documents/orders/ORD-1001", name
    result = firestore_results.pop(0)
    if isinstance(result, grpc.StatusCode):
        context.abort(result, f"Test {result.name}")
    if result == "missing":
        yield firestore.BatchGetDocumentsResponse(missing=name, read_time=now)
        return
    fields = {"item": document.Value(string_value="wireless headphones"),
              "status": document.Value(string_value="delivered"),
              "days_since_delivery": document.Value(integer_value=7)}
    yield firestore.BatchGetDocumentsResponse(read_time=now, found=document.Document(
        name=name, fields=fields, create_time=now, update_time=now))


def get_parameter_version(request, context):
    grpc_requests.append(("GetParameterVersion", request))
    if request.name != POLICY_VERSION:
        context.abort(grpc.StatusCode.NOT_FOUND, f"{request.name} not found")
    assert request.view == parametermanager_v1.View.FULL
    return parametermanager_v1.ParameterVersion(name=request.name,
                                                payload={"data": json.dumps(gcp_tools.POLICY).encode()})


def grpc_server():
    server = grpc.server(futures.ThreadPoolExecutor(max_workers=4))
    server.add_generic_rpc_handlers([
        grpc.method_handlers_generic_handler("google.firestore.v1.Firestore", {
            "BatchGetDocuments": grpc.unary_stream_rpc_method_handler(
                batch_get, request_deserializer=firestore.BatchGetDocumentsRequest.deserialize,
                response_serializer=firestore.BatchGetDocumentsResponse.serialize)}),
        grpc.method_handlers_generic_handler("google.cloud.parametermanager.v1.ParameterManager", {
            "GetParameterVersion": grpc.unary_unary_rpc_method_handler(
                get_parameter_version, request_deserializer=parametermanager_v1.GetParameterVersionRequest.deserialize,
                response_serializer=parametermanager_v1.ParameterVersion.serialize)}),
    ])
    port = server.add_insecure_port("127.0.0.1:0")
    server.start()
    return server, f"127.0.0.1:{port}"


class OfflineCredentials(google.auth.credentials.Credentials):
    """Application Default Credentials stand-in whose refresh issues a fixed token."""

    def refresh(self, request):
        self.token = "offline-adc-token"


class MCPServer(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        mcp_requests.append((request, dict(self.headers)))
        method = request["method"]
        if "id" not in request:
            self.send_response(202)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if method == "initialize":
            result = {"protocolVersion": request["params"]["protocolVersion"], "capabilities": {"tools": {}},
                      "serverInfo": {"name": "test-developer-knowledge", "version": "1"}}
        elif method == "tools/list":
            result = {"tools": [{"name": mcp_tools.REMOTE_TOOL, "description": "Search Google developer docs",
                                 "inputSchema": {"type": "object", "properties": {"query": {"type": "string"}},
                                                 "required": ["query"]}}]}
        elif method == "tools/call":
            assert request["params"]["name"] == mcp_tools.REMOTE_TOOL
            assert request["params"]["arguments"] == {"query": "Firestore point-in-time recovery"}
            chunks = {"results": [{"parent": f"documents/docs.cloud.google.com/firestore/doc{i}", "id": str(i),
                                   "content": "x" * 5000} for i in range(5)]}
            result = {"isError": fail_mcp, "content": [{"type": "text", "text": json.dumps(chunks)}]}
        else:
            raise AssertionError(method)
        body = json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


def expect_error(function, text):
    try:
        function()
    except (RuntimeError, ValueError) as exc:
        assert text in str(exc), exc
        return
    raise AssertionError(f"Expected an error containing {text!r}")


def main():
    global fail_mcp
    exporter = InMemorySpanExporter()
    provider = TracerProvider()
    provider.add_span_processor(SimpleSpanProcessor(exporter))
    trace.set_tracer_provider(provider)
    tracer = trace.get_tracer(__name__)
    server, address = grpc_server()
    mcp = ThreadingHTTPServer(("127.0.0.1", 0), MCPServer)
    mcp_thread = threading.Thread(target=mcp.serve_forever, daemon=True)
    mcp_thread.start()
    parameters = parametermanager_v1.ParameterManagerClient(
        transport=ParameterManagerGrpcTransport(channel=grpc.insecure_channel(address)))
    try:
        # FIRESTORE_EMULATOR_HOST makes the real Firestore client use an insecure local channel.
        with patch.dict(os.environ, {"TOOL_DATA_SOURCE": "gcp", "GOOGLE_CLOUD_PROJECT": "test-project",
                                     "FIRESTORE_DATABASE": "test-db", "RETURN_POLICY_PARAMETER": "test-policy",
                                     "RETURN_POLICY_VERSION": "v1", "FIRESTORE_EMULATOR_HOST": address}), \
                patch("gcp_tools._parameters", return_value=parameters):
            gcp_tools._firestore.cache_clear()
            firestore_results.extend(["found", "missing", grpc.StatusCode.PERMISSION_DENIED])
            with tracer.start_as_current_span("test.gcp-tools"):
                order = gcp_tools.lookup_order("ORD-1001")
                assert order["days_since_delivery"] == 7 and order["item"] == "wireless headphones", order
                assert gcp_tools.get_return_policy()["return_window_days"] == 30
                expect_error(lambda: gcp_tools.lookup_order("ORD-1001"), "was not found")
                expect_error(lambda: gcp_tools.lookup_order("ORD-1001"), "PermissionDenied")
                with patch.dict(os.environ, {"RETURN_POLICY_VERSION": "v2"}):
                    expect_error(gcp_tools.get_return_policy, "NotFound")
                # Free tier: the policy lives in Firestore instead of Parameter Manager.
                with patch.dict(os.environ, {"RETURN_POLICY_STORE": "firestore"}):
                    assert gcp_tools.get_return_policy() == gcp_tools.POLICY
            assert not firestore_results, firestore_results
            gcp_tools._firestore.cache_clear()
        assert [name for name, _ in grpc_requests].count("BatchGetDocuments") == 4

        with patch("mcp_tools.ENDPOINT", f"http://127.0.0.1:{mcp.server_port}/mcp"), \
                patch("google.auth.default", return_value=(OfflineCredentials(), "adc-project")), \
                patch.dict(os.environ, {"GOOGLE_CLOUD_PROJECT": "test-project"}):
            with tracer.start_as_current_span("test.mcp-tools"):
                with tracer.start_as_current_span("execute_tool search_google_docs"):
                    result = asyncio.run(mcp_tools.search_google_docs("Firestore point-in-time recovery"))
                assert [r["url"] for r in result["results"]] == [
                    f"https://docs.cloud.google.com/firestore/doc{i}" for i in range(3)], result
                assert all(len(r["content"]) == 3000 for r in result["results"])
                fail_mcp = True
                try:
                    with tracer.start_as_current_span("execute_tool search_google_docs"):
                        asyncio.run(mcp_tools.search_google_docs("Firestore point-in-time recovery"))
                    raise AssertionError("MCP isError must propagate")
                except RuntimeError:
                    pass
        methods = [request["method"] for request, _ in mcp_requests]
        assert methods.count("initialize") == 2 and methods.count("tools/list") == 2 and methods.count("tools/call") == 2
        for _, headers in mcp_requests:
            headers = {key.lower(): value for key, value in headers.items()}
            assert headers["authorization"] == "Bearer offline-adc-token", headers
            assert headers["x-goog-user-project"] == "test-project", headers

        spans = exporter.get_finished_spans()
        reads = [s for s in spans if s.name == "google.firestore.v1.Firestore.BatchGetDocuments"]
        assert [s.status.is_ok for s in reads] == [True, True, False, True], [s.status for s in reads]
        assert reads[3].attributes["db.collection.name"] == "settings"
        assert reads[2].attributes["error.type"] == "PERMISSION_DENIED"
        assert reads[0].attributes["db.namespace"] == "test-db"
        policy = [s for s in spans if s.name == "google.cloud.parametermanager.v1.ParameterManager.GetParameterVersion"]
        assert [s.status.is_ok for s in policy] == [True, False] and policy[1].attributes["error.type"] == "NOT_FOUND"
        calls = [s for s in spans if s.name == "execute_tool search_google_docs"]
        assert len(calls) == 2 and sum(s.status.is_ok is False for s in calls) == 1
        assert all(s.attributes["mcp.tool.name"] == mcp_tools.REMOTE_TOOL for s in calls)
        ids = {s.context.span_id for s in spans}
        assert all(not s.parent or s.parent.span_id in ids for s in spans), "Broken parent links"
        assert sum(s.name == "MCP send initialize" for s in spans) == 2, [s.name for s in spans]
        assert sum(s.name == "MCP send tools/list" for s in spans) == 2
        assert sum(s.name == "MCP send tools/call " + mcp_tools.REMOTE_TOOL for s in spans) == 2
        print(json.dumps({"passed": True, "grpc_requests": len(grpc_requests), "mcp_sessions": 2, "spans": len(spans)}))
    finally:
        server.stop(None)
        mcp.shutdown()
        mcp.server_close()
        mcp_thread.join()
        provider.shutdown()


if __name__ == "__main__":
    main()
