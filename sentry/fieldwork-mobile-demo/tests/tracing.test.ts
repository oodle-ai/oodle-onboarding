import { test } from "node:test";
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
// Load the span capture before the server modules.
import { exporter } from "./support/span-capture";
import { createApp } from "../server/app";
import { FileStore } from "../server/store";
import { pollJobs } from "../server/jobs";
import { inspectionChecks } from "../shared/model";
import { samplePhoto } from "../shared/sample-photo";

test("an app traceparent continues through the API and the billing worker", async (t) => {
  const directory = await mkdtemp(join(tmpdir(), "fieldwork-trace-"));
  const store = new FileStore(join(directory, "state.json"));
  const { app, close } = createApp(store);
  const server = app.listen(0, "127.0.0.1");
  await new Promise<void>((resolve) => server.once("listening", resolve));
  t.after(async () => {
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await close();
    await rm(directory, { recursive: true });
  });
  const address = server.address();
  assert.ok(address && typeof address === "object");
  const url = `http://127.0.0.1:${address.port}`;

  const login = await fetch(`${url}/api/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ profile: "driver-ava", code: "demo" }),
  });
  const { token } = (await login.json()) as { token: string };
  const traceId = randomBytes(16).toString("hex");
  const run = async (command: object) => {
    const response = await fetch(`${url}/api/trpc/workflow.execute`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
        // The header that the Flutter SDKs add to each API request.
        traceparent: `00-${traceId}-${randomBytes(8).toString("hex")}-01`,
      },
      body: JSON.stringify({ requestId: randomUUID(), command }),
    });
    assert.equal(response.status, 200, await response.clone().text());
  };
  await run({
    type: "inspection.submit",
    vehicleId: "truck-12",
    checks: inspectionChecks,
    defect: "",
  });
  await run({ type: "shift.clock_in", vehicleId: "truck-12" });
  await run({ type: "order.start", orderId: "FW-1042" });
  await run({
    type: "order.confirm_container",
    orderId: "FW-1042",
    assetId: "BOX-201",
  });
  await run({
    type: "order.photo",
    orderId: "FW-1042",
    kind: "delivered",
    base64: samplePhoto,
  });
  await run({
    type: "order.complete",
    orderId: "FW-1042",
    note: "",
    signature: "",
  });
  assert.equal(await pollJobs(store), 1);

  const spans = exporter.getFinishedSpans();
  const named = (name: string) =>
    spans.filter((span) => span.name === name);
  const complete = named("workflow.order.complete");
  assert.equal(complete.length, 1);
  assert.equal(complete[0]!.spanContext().traceId, traceId);
  assert.equal(complete[0]!.attributes["user.id"], "driver-ava");
  // The HTTP server span continues the app trace, and the workflow span
  // is its descendant.
  assert.ok(
    spans.some(
      (span) =>
        span.spanContext().traceId === traceId &&
        span.instrumentationScope.name.includes("http"),
    ),
  );
  // The invoice job joins the trace of the completion request.
  const invoice = named("jobs.invoice.create");
  assert.equal(invoice.length, 1);
  assert.equal(invoice[0]!.spanContext().traceId, traceId);
  assert.equal(invoice[0]!.attributes["order.id"], "FW-1042");
  // The poll span has its own trace.
  assert.notEqual(named("jobs.poll")[0]!.spanContext().traceId, traceId);
});
