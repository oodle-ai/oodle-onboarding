// Small Inngest app. It has one function for each outcome the
// Prometheus export shows: success, step retries, failure, and rate limit.
const express = require("express");
const { Inngest } = require("inngest");
const { serve } = require("inngest/express");

const inngest = new Inngest({ id: "oodle-inngest-demo" });

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Always succeeds, with three steps.
const processOrder = inngest.createFunction(
  { id: "process-order" },
  { event: "demo/order.created" },
  async ({ event, step }) => {
    await step.run("validate", async () => {
      await sleep(100);
      return { ok: true };
    });
    await step.run("charge", async () => {
      await sleep(200);
      return { charged: event.data.amount };
    });
    await step.run("notify", async () => {
      await sleep(50);
      return { sent: true };
    });
    return { orderId: event.data.orderId };
  }
);

// Fails about one run in four. After the retries are used up, the run
// ends with status "Failed". Terminal failures are the main alert signal.
const syncInventory = inngest.createFunction(
  { id: "sync-inventory", retries: 1 },
  { event: "demo/order.created" },
  async ({ event, step }) => {
    await step.run("call-warehouse", async () => {
      if (Math.random() < 0.25) {
        throw new Error("warehouse API returned 503");
      }
      return { synced: event.data.orderId };
    });
  }
);

// Runs over the limit are skipped, not failed. They do not show in a
// terminal-failure alert.
const sendDigest = inngest.createFunction(
  {
    id: "send-digest",
    rateLimit: { limit: 1, period: "1m", key: "event.data.customer" },
  },
  { event: "demo/order.created" },
  async ({ step }) => {
    await step.run("send", async () => ({ sent: true }));
  }
);

// Parks a step on a timer, so the sleeping-steps gauge is not zero.
const followUp = inngest.createFunction(
  { id: "follow-up" },
  { event: "demo/order.created" },
  async ({ event, step }) => {
    await step.sleep("wait-before-follow-up", "30s");
    await step.run("follow-up", async () => ({ orderId: event.data.orderId }));
  }
);

const app = express();
app.use(express.json({ limit: "4mb" }));
app.get("/health", (_req, res) => res.json({ ok: true }));
app.use(
  "/api/inngest",
  serve({
    client: inngest,
    functions: [processOrder, syncInventory, sendDigest, followUp],
  })
);

app.listen(3000, () => console.log("listening on :3000"));

// Load generator. Sends events to Inngest Cloud with the event key.
const customers = ["acme", "globex", "initech"];
const intervalMs = Number(process.env.EVENT_INTERVAL_SECONDS || 5) * 1000;
let n = 0;
setInterval(async () => {
  n += 1;
  try {
    await inngest.send({
      name: "demo/order.created",
      data: {
        orderId: `order-${n}`,
        customer: customers[n % customers.length],
        amount: 10 + (n % 90),
      },
    });
  } catch (err) {
    console.error("send failed:", err.message);
  }
}, intervalMs);
