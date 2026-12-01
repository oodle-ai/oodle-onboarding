import {
  InMemorySpanExporter,
  SimpleSpanProcessor,
} from "@opentelemetry/sdk-trace";

// The telemetry module reads this processor when it loads. Import this
// file before any server module.
export const exporter = new InMemorySpanExporter();
(globalThis as Record<string, unknown>).__fieldworkSpanProcessor =
  new SimpleSpanProcessor({ exporter });
