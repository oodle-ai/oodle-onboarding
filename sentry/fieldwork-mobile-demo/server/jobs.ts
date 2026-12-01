import { contextFrom, trace, untraced } from "./telemetry";
import { processEvent } from "./domain";
import { Store } from "./store";

export async function runJobs(store: Store) {
  const pending = (await store.read()).events.filter(
    (event) => !event.processedAt,
  );
  for (const event of pending) {
    // The completion request stored its trace context with the event, so
    // the invoice span joins the trace of the app request.
    await trace(
      "jobs.invoice.create",
      { "order.id": event.orderId, "event.id": event.id },
      () => store.transaction((state) => processEvent(state, event.id)),
      contextFrom(event.traceContext),
    );
  }
  return pending.length;
}

export async function pollJobs(store: Store) {
  // An idle poll runs every 2 s. Check for work without spans, because a
  // trace that holds only the read query hides the polls that did work.
  const waiting = await untraced(async () =>
    (await store.read()).events.some((event) => !event.processedAt),
  );
  if (!waiting) return 0;
  return trace("jobs.poll", {}, () => runJobs(store));
}

export function startJobs(store: Store, onError: (error: unknown) => void) {
  let busy = false;
  const timer = setInterval(async () => {
    if (busy) return;
    busy = true;
    try {
      await pollJobs(store);
    } catch (error) {
      onError(error);
    } finally {
      busy = false;
    }
  }, 2000);
  timer.unref();
  return () => clearInterval(timer);
}
