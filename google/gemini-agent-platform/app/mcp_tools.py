"""One allowlisted read-only tool on Google's hosted Developer Knowledge MCP server."""

import asyncio
import json
import os

from mcp import ClientSession
from mcp.client.streamable_http import streamable_http_client
from mcp.shared._httpx_utils import create_mcp_http_client
from opentelemetry import trace

ENDPOINT = "https://developerknowledge.googleapis.com/mcp"
REMOTE_TOOL = "search_documents"


def _auth_headers():
    """Application Default Credentials plus the quota project the API bills to."""
    import google.auth
    from google.auth.transport.requests import Request

    credentials, default_project = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
    credentials.refresh(Request())
    project = os.environ.get("GOOGLE_CLOUD_PROJECT") or default_project
    return {"Authorization": f"Bearer {credentials.token}", "X-Goog-User-Project": project}


def _compact(payload):
    """Keep the top three chunks, with a browsable URL for each source document."""
    results = payload.get("results", []) if isinstance(payload, dict) else []
    return [{"url": "https://" + (r.get("parent") or "").removeprefix("documents/"),
             "content": (r.get("content") or "")[:3000]} for r in results[:3]]


async def search_google_docs(query):
    if not isinstance(query, str) or not query.strip() or len(query) > 1000:
        raise ValueError("query must contain 1 to 1000 characters")
    # MCP 2.x emits native CLIENT spans and propagates trace context itself.
    # Enrich the enclosing tool span instead of duplicating its RPC spans.
    span = trace.get_current_span()
    span.set_attribute("mcp.server.name", "google-developer-knowledge")
    span.set_attribute("server.address", "developerknowledge.googleapis.com")
    span.set_attribute("mcp.tool.name", REMOTE_TOOL)
    try:
        headers = await asyncio.to_thread(_auth_headers)
        async with asyncio.timeout(45):
            async with create_mcp_http_client(headers=headers) as http_client:
                async with streamable_http_client(ENDPOINT, http_client=http_client) as (read, write):
                    async with ClientSession(read, write, read_timeout_seconds=30) as session:
                        await session.initialize()
                        available = await session.list_tools()
                        if REMOTE_TOOL not in {tool.name for tool in available.tools}:
                            raise RuntimeError(f"Developer Knowledge MCP does not advertise {REMOTE_TOOL}")
                        result = await session.call_tool(REMOTE_TOOL, {"query": query})
                        if result.is_error:
                            raise RuntimeError("Developer Knowledge MCP returned a tool error")
                        payload = result.structured_content
                        if not payload:
                            text = "\n".join(block.text for block in result.content if block.type == "text")
                            payload = json.loads(text)
                        return {"source": "Google Developer Knowledge MCP", "results": _compact(payload)}
    except Exception as exc:
        raise RuntimeError(f"Developer Knowledge MCP search failed: {exc}") from exc
