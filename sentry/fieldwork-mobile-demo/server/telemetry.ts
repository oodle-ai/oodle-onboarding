// Backend tracing for the demo API and worker.
//
// OpenTelemetry owns the traces. Each span goes to two OTLP exporters:
// Sentry's OTLP endpoint (from SENTRY_DSN) and the Oodle OTLP collector
// (from OODLE_INSTANCE_ID and OODLE_API_KEY). Both tools then show the
// same spans with the same trace IDs. The Sentry SDK captures errors and
// attaches them to the active OpenTelemetry span.
//
// The app sends a W3C `traceparent` on each API request (Sentry Flutter
// with `propagateTraceparent`, and the Oodle SDK). The W3C propagator
// continues that trace here, so the mobile spans, the RUM resources and
// the backend spans share one trace ID.
//
// Import this module first. The instrumentations must patch `http`,
// `express`, `pg`, `redis` and `pino` before another module loads them.
import "dotenv/config";
import {
  context,
  propagation,
  ROOT_CONTEXT,
  SpanStatusCode,
  trace as otelTrace,
  type Attributes,
} from "@opentelemetry/api";
import { AsyncLocalStorageContextManager } from "@opentelemetry/context-async-hooks";
import {
  CompositePropagator,
  suppressTracing,
  W3CBaggagePropagator,
  W3CTraceContextPropagator,
} from "@opentelemetry/core";
import { OTLPTraceExporter } from "@opentelemetry/exporter-trace-otlp-http";
import { registerInstrumentations } from "@opentelemetry/instrumentation";
import {
  ExpressInstrumentation,
  ExpressLayerType,
} from "@opentelemetry/instrumentation-express";
import { HttpInstrumentation } from "@opentelemetry/instrumentation-http";
import { PgInstrumentation } from "@opentelemetry/instrumentation-pg";
import { PinoInstrumentation } from "@opentelemetry/instrumentation-pino";
import { RedisInstrumentation } from "@opentelemetry/instrumentation-redis";
import { resourceFromAttributes } from "@opentelemetry/resources";
import {
  BatchSpanProcessor,
  TracerProvider,
  type SpanProcessor,
} from "@opentelemetry/sdk-trace";
import {
  ATTR_SERVICE_NAME,
  ATTR_SERVICE_VERSION,
} from "@opentelemetry/semantic-conventions";
import * as Sentry from "@sentry/node";

const env = process.env;
const serviceName = env.OTEL_SERVICE_NAME || "fieldwork-demo-api";
const environment = env.DEMO_ENV || "demo";
const sentryDsn = env.SENTRY_DSN || "";
const oodleInstance = env.OODLE_INSTANCE_ID || "";
const oodleKey = env.OODLE_API_KEY || "";
const oodleEndpoint = (
  env.OODLE_OTLP_ENDPOINT ||
  (oodleInstance ? `https://${oodleInstance}-otlp.collector.oodle.ai` : "")
).replace(/\/$/, "");

const destinations: string[] = [];
const processors: SpanProcessor[] = [];
if (sentryDsn) {
  const target = Sentry.getOtlpTracesEndpoint(sentryDsn);
  if (target) {
    processors.push(new BatchSpanProcessor({ exporter: new OTLPTraceExporter(target) }));
    destinations.push("sentry");
  }
}
if (oodleEndpoint && oodleInstance && oodleKey) {
  processors.push(
    new BatchSpanProcessor({
      exporter: new OTLPTraceExporter({
        url: `${oodleEndpoint}/v1/traces`,
        headers: { "X-OODLE-INSTANCE": oodleInstance, "X-API-KEY": oodleKey },
      }),
    }),
  );
  destinations.push("oodle");
}
// Tests can read the finished spans through this processor.
const extra = (globalThis as { __fieldworkSpanProcessor?: SpanProcessor })
  .__fieldworkSpanProcessor;
if (extra) processors.push(extra);

export const tracingEnabled = processors.length > 0;
export const traceDestinations = destinations;

const provider = new TracerProvider({
  resource: resourceFromAttributes({
    [ATTR_SERVICE_NAME]: serviceName,
    [ATTR_SERVICE_VERSION]: "1.0.0",
    "deployment.environment.name": environment,
    "demo.name": "fieldwork-one",
    "data.synthetic": true,
  }),
  spanProcessors: processors,
});
otelTrace.setGlobalTracerProvider(provider);
context.setGlobalContextManager(new AsyncLocalStorageContextManager().enable());
propagation.setGlobalPropagator(
  new CompositePropagator({
    propagators: [new W3CTraceContextPropagator(), new W3CBaggagePropagator()],
  }),
);
registerInstrumentations({
  tracerProvider: provider,
  instrumentations: [
    new HttpInstrumentation({
      // Health checks run every few seconds. They are not app traffic.
      ignoreIncomingRequestHook: (request) => request.url === "/health",
      // The API calls no other HTTP service. Its only outgoing requests
      // are the OTLP and Sentry uploads. A span for each upload would make
      // a new span for the next upload to send.
      ignoreOutgoingRequestHook: () => true,
    }),
    // Middleware spans (CORS, JSON parsing) add no detail to a demo trace.
    new ExpressInstrumentation({
      ignoreLayersType: [ExpressLayerType.MIDDLEWARE],
    }),
    new PgInstrumentation({ requireParentSpan: true }),
    new RedisInstrumentation({ requireParentSpan: true }),
    new PinoInstrumentation(),
  ],
});

// Errors only. Sentry's own tracing stays off (no tracesSampleRate),
// because OpenTelemetry sends the spans. The integration attaches each
// error to the active OpenTelemetry span.
Sentry.init({
  dsn: sentryDsn || undefined,
  environment,
  release: `${serviceName}@1.0.0`,
  serverName: serviceName,
  // The requests carry session tokens and photo data. Send none of them.
  dataCollection: {
    userInfo: false,
    cookies: false,
    httpHeaders: false,
    httpBodies: [],
  },
  integrations: [Sentry.openTelemetryIntegration()],
});
Sentry.setTags({ "demo.name": "fieldwork-one", "data.synthetic": "true" });

const tracer = otelTrace.getTracer("fieldwork-demo");

/** Runs `operation` in a new active span. A thrown error marks the span. */
export function trace<T>(
  name: string,
  attributes: Attributes,
  operation: () => Promise<T>,
  parent = context.active(),
): Promise<T> {
  return tracer.startActiveSpan(name, { attributes }, parent, async (span) => {
    try {
      return await operation();
    } catch (error) {
      span.recordException(error as Error);
      span.setStatus({ code: SpanStatusCode.ERROR });
      throw error;
    } finally {
      span.end();
    }
  });
}

/** The W3C headers of the active span, to store with a queued event. */
export function currentTraceContext(): Record<string, string> {
  const carrier: Record<string, string> = {};
  propagation.inject(context.active(), carrier);
  return carrier;
}

/** The context of a stored carrier, or the active context. */
export function contextFrom(carrier?: Record<string, string>) {
  return carrier && Object.keys(carrier).length
    ? propagation.extract(ROOT_CONTEXT, carrier)
    : context.active();
}

/** Runs `operation` with no spans, for idle background reads. */
export function untraced<T>(operation: () => Promise<T>): Promise<T> {
  return context.with(suppressTracing(context.active()), operation);
}

/** Sends the queued spans and errors before the process stops. */
export async function shutdownTelemetry() {
  await Promise.allSettled([provider.shutdown(), Sentry.close(2000)]);
}

export { Sentry };
