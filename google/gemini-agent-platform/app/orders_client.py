"""The agent's HTTP client for the orders service, and a helper that runs the service beside the CLI."""

import contextlib
import functools
import os
import socket
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote

import httpx

APP = Path(__file__).resolve().parent


@functools.cache
def _client(base_url):
    from opentelemetry.instrumentation.httpx import HTTPXClientInstrumentor

    # Longer than the service's own database deadline, so the service reports the outage.
    client = httpx.Client(base_url=base_url, timeout=httpx.Timeout(30.0, connect=5.0))
    # One CLIENT span per request, with a traceparent header the service continues.
    HTTPXClientInstrumentor.instrument_client(client)
    return client


def _request(method, path, **kwargs):
    base_url = os.environ.get("ORDERS_SERVICE_URL")
    if not base_url:
        raise RuntimeError("The orders service is not running (ORDERS_SERVICE_URL is unset)")
    try:
        return _client(base_url).request(method, path, **kwargs)
    except httpx.HTTPError as exc:
        raise RuntimeError(f"Orders service unreachable: {type(exc).__name__}: {exc}") from exc


def _result(response, what):
    try:
        body = response.json()
    except ValueError:
        body = {"error": response.text[:300]}
    if response.status_code == 404:
        raise ValueError(body["error"])
    if response.status_code == 503:
        raise RuntimeError(f"{what} unavailable (HTTP 503): {body.get('detail') or body['error']}")
    if response.status_code >= 400:
        raise RuntimeError(f"{what} failed (HTTP {response.status_code}): {body}")
    return body


def lookup_order(order_id):
    return _result(_request("GET", f"/orders/{quote(order_id, safe='')}"), "Order system")


def get_order_snapshot(order_id):
    return _result(_request("GET", f"/orders/{quote(order_id, safe='')}/snapshot"), "Order snapshot")


def escalate_to_human(order_id, reason):
    return _result(_request("POST", "/escalations", json={"order_id": order_id, "reason": reason}), "Ticket store")


@contextlib.contextmanager
def orders_service():
    """Use ORDERS_SERVICE_URL if it is set; otherwise run the service for this block.

    The child process inherits the environment, so ORDERS_OUTAGE and the Oodle
    settings apply to it. Stopping it flushes its spans before the block returns.
    """
    if os.environ.get("ORDERS_SERVICE_URL"):
        yield os.environ["ORDERS_SERVICE_URL"]
        return
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    url = f"http://127.0.0.1:{port}"
    process = subprocess.Popen([sys.executable, str(APP / "orders_service.py"), "--port", str(port)])
    try:
        deadline = time.monotonic() + 30
        while True:
            if process.poll() is not None:
                raise RuntimeError(f"The orders service exited with code {process.returncode}")
            try:
                if httpx.get(url + "/healthz", timeout=1).status_code == 200:
                    break
            except httpx.HTTPError:
                pass
            if time.monotonic() > deadline:
                raise RuntimeError("The orders service did not start within 30 seconds")
            time.sleep(0.2)
        os.environ["ORDERS_SERVICE_URL"] = url
        yield url
    finally:
        os.environ.pop("ORDERS_SERVICE_URL", None)
        process.terminate()
        try:
            process.wait(timeout=20)
        except subprocess.TimeoutExpired:
            process.kill()
