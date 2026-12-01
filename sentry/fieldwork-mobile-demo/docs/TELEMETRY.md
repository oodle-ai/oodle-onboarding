# Sentry and Oodle telemetry

The app and the API send telemetry to Sentry, to Oodle, or to both. All values are in `.env`. Rebuild the app after a change to an `APP_*` value. Restart the API after a change to a backend value.

## App configuration

| Variable                        | Value                                                                  |
| ------------------------------- | ---------------------------------------------------------------------- |
| `APP_TELEMETRY_PROVIDER`        | `both` (default), `sentry`, `oodle` or `none`                          |
| `APP_ENV`                       | The environment name in both tools                                     |
| `APP_SENTRY_DSN`                | The DSN of a **Flutter** project in Sentry                             |
| `APP_SENTRY_TRACES_SAMPLE_RATE` | Percent of transactions (default 100)                                  |
| `APP_SENTRY_REPLAY_SAMPLE_RATE` | Percent of sessions with a replay (default 100). Errors always record  |
| `APP_OODLE_INSTANCE_ID`         | Your Oodle instance ID                                                 |
| `APP_OODLE_RUM_API_KEY`         | An Oodle key with the **RUM** role (Settings > API Keys)               |
| `APP_OODLE_RUM_ENDPOINT`        | The collector URL from the **Real User Monitoring** integration card  |
| `APP_OODLE_*_SAMPLE_RATE`       | Session, replay and trace sample rates (default 100)                   |

A DSN and a RUM key are public client values. They can only write data. The helper scripts copy only `APP_*` values into the app build (`build/app-config.json`), so a backend key in `.env` never enters the app.

Both SDKs are in every build. Only the selected ones start. A missing value turns that SDK off and shows the reason in **More → Demo & observability**.

## Backend configuration

| Variable              | Value                                                                    |
| --------------------- | ------------------------------------------------------------------------ |
| `SENTRY_DSN`          | The DSN of a **Node.js** project in Sentry (errors and OTLP spans)       |
| `OODLE_INSTANCE_ID`   | Your Oodle instance ID                                                   |
| `OODLE_API_KEY`       | An Oodle **ingestion** key. Never the RUM key, and never with `APP_`      |
| `OODLE_OTLP_ENDPOINT` | Optional. Default: `https://<OODLE_INSTANCE_ID>-otlp.collector.oodle.ai` |

The API and the worker use OpenTelemetry for traces (`server/telemetry.ts`). Each span goes to two exporters: Sentry's OTLP traces endpoint (from `SENTRY_DSN`) and the Oodle OTLP collector. The instrumentations record HTTP, Express routes, PostgreSQL and Redis. Pino logs get `trace_id` and `span_id`. `@sentry/node` captures the API errors and attaches them to the active span. Sentry's own tracing is off, so no span is sent twice.

The services are `fieldwork-demo-api` and `fieldwork-demo-worker`. The app is `fieldwork-one-flutter`.

## How the trace connects

1. A workflow command (for example **Complete job**) starts a new trace. In Sentry it is the root span `workflow <command>`. In Oodle it is a feature operation and the RUM resource of the request.
2. `SentryHttpClient` adds `sentry-trace`, `baggage` and `traceparent` to the API request and records an `http.client` span. Trace headers go only to the API host.
3. The Oodle SDK finds the `traceparent` and records its RUM resource with the same trace and span IDs. With `APP_TELEMETRY_PROVIDER=oodle`, the Oodle SDK adds the `traceparent` itself and sends a client span.
4. The API continues the W3C trace. The `workflow.<command>` span and its queries are children of the app request.
5. An `order.complete` request stores its trace context with the completion event. The worker's `jobs.invoice.create` span joins that trace.

`sentry_flutter` 10 sends spans in streaming mode, where one trace continues until something starts a new one. The app starts a new trace on each screen change (`enableNewTraceOnNavigation`), for each workflow command, and for each 10-second background sync. Without this, every request of a session would share one trace ID, in Sentry, in Oodle and in the backend. The requests of one screen (its load and its refreshes) share the trace of that screen.

`tests/tracing.test.ts` checks steps 4 and 5.

## Signals

| Signal       | Sentry                                                                 | Oodle                                                                   |
| ------------ | ---------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| Screens      | A `ui.load` span for each named route, with time to full display       | A view for each named route, with load time and cold start              |
| Taps         | Tap breadcrumbs and `ui.action.click` transactions                     | Actions named by the accessibility label                               |
| Workflows    | `workflow <command>` root spans (a new trace each) and breadcrumbs     | Custom actions and feature operations with result and duration         |
| Requests     | `http.client` spans and breadcrumbs                                    | Resources, client spans and trace links for the API host               |
| Errors       | Dart errors, native crashes, ANRs, app hangs                           | Dart errors, native crashes, ANRs, long tasks                          |
| Replay       | Session replay; text fields, images and `OodlePrivacy` areas masked    | Wireframe replay; inputs masked, evidence images hidden                |
| Context      | User ID, profile name, role tag, `demo.name` tag                       | User, role, `unified_workspace` feature flag, `demo.name` tag          |

## Consent and replay

**More → Demo & observability** has two switches:

- **Allow telemetry collection.** Oodle switches its tracking consent. Sentry has no consent API: the app closes the SDK when consent is withdrawn and starts it again when consent is given. The choice is stored on the device. On the next start, Oodle keeps events on the device until the stored choice is read.
- **Record session replay.** It pauses and resumes the replay of both SDKs.

## Run both SDKs together

With `both`, each event goes once to each tool. Sentry's HTTP client adds the trace headers first, and Oodle reuses them, so both tools link the request to the same backend trace. Two replay recorders run, so replay uses about twice the CPU, memory and upload traffic. The performance numbers in each tool include the other SDK's work. Use one provider to compare performance.

## Verify

1. Run the app with credentials (simulator, emulator or phone). Allow telemetry. Sign in as Ava. On a simulator, `--autopilot` does steps 2 and 3 for you, except the taps.
2. Visit Home, Shift, Schedule and an order. Complete a job (see the README walkthrough).
3. Open **Demo & observability**. Run a healthy, a slow and a failed request, a handled Dart error and an unhandled Dart error. Tap **Get current session IDs**.
4. **Oodle:** search for the session ID in the RUM Explorer. Check the views, the taps, the resources and the errors. Open the replay. Open the trace of an API request in APM: the app's client span or resource, then `fieldwork-demo-api` with its queries.
5. **Sentry:** open Issues and Replays and filter by `user.id:driver-ava`. Open the `workflow order.complete` span in Traces: its `http.client` span is the parent of the `fieldwork-demo-api` spans, and the worker's invoice span is in the same trace.
6. Withdraw consent and perform another action. Check that no new data arrives.

The app must send its requests to the API that exports the spans. A `curl` request with a copied `traceparent` does not test the app.
