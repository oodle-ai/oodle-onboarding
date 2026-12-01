# Fieldwork One (Flutter): Sentry + Oodle mobile demo

A Flutter sample app for learning mobile observability with **Sentry** and **Oodle RUM** ([`oodle_flutter`](https://pub.dev/packages/oodle_flutter)) on iOS and Android. Synthetic driver and office tasks create screen views, taps, API requests, errors, offline retries, session replays and backend traces.

This is the Flutter version of [`datadog/fieldwork-mobile-demo`](../../datadog/fieldwork-mobile-demo). It has the same screens, workflows and API, with Sentry in place of Datadog.

**This is an observability teaching workload, not software for running a field-service business.** Use synthetic data only. The sample has fixed demo accounts, simulated payments and calls, and simplified storage. All names, sites, records and service identifiers are synthetic.

## What it shows

```mermaid
flowchart LR
  App[Flutter app] -->|HTTP + traceparent, sentry-trace| API[Express + tRPC API]
  App -->|errors, transactions, replay| Sentry
  App -->|RUM, replay, client spans| Oodle
  API --> DB[(PostgreSQL)]
  API --> Cache[(Redis)]
  DB -->|completion events| Worker[Billing worker]
  API -->|OTLP spans + errors| Sentry
  API -->|OTLP spans| Oodle
  Worker -->|OTLP spans| Sentry
  Worker -->|OTLP spans| Oodle
```

| Layer   | Sentry                                                                     | Oodle                                                                   |
| ------- | -------------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| App SDK | `sentry_flutter`: errors, native crashes, ANRs, transactions, replay       | `oodle_flutter`: RUM views, taps, resources, errors, vitals, replay     |
| Traces  | The `http.client` span of each API call, then the backend spans            | The RUM resource and client span of each API call, then backend spans   |
| Backend | OpenTelemetry spans to Sentry's OTLP endpoint; errors with `@sentry/node`  | The same OpenTelemetry spans to the Oodle OTLP collector                |

One trace ID connects the tap, the API request, the PostgreSQL queries and the invoice job in **both** tools:

- The app sends `traceparent` to the API. Sentry adds it (`propagateTraceparent`), and the Oodle SDK reuses the same IDs for its RUM resource.
- The API continues the W3C trace with OpenTelemetry. One span pipeline exports to Sentry and to Oodle.
- The worker continues the trace of the completion request when it creates the invoice.

`APP_TELEMETRY_PROVIDER` selects `both` (default), `sentry`, `oodle` or `none`. See [TELEMETRY.md](docs/TELEMETRY.md).

## Run it

You need Node 22.20.0 and Flutter 3.38 or later (with Xcode for iOS, Android Studio for Android). Credentials are optional: without them, the app runs and the SDKs stay off.

```sh
cd sentry/fieldwork-mobile-demo
nvm use
cp .env.example .env        # add the Sentry and Oodle values (optional)
make install                # npm ci + flutter pub get
npm run api                 # terminal 1: the demo API on localhost:4310
```

In terminal 2, choose a target:

| Target                    | Command                                       | What it does                                                               |
| ------------------------- | --------------------------------------------- | -------------------------------------------------------------------------- |
| iOS simulator             | `npm run run:ios-sim`                         | Boots an iPhone simulator and runs the app (API at `localhost`)            |
| Android emulator          | `npm run run:android-emu`                     | Starts an emulator and runs the app (API at `10.0.2.2`)                    |
| Android phone, QR install | `npm run setup:device`, `npm run api:device`, then `npm run install:android` | Builds a release APK and shows a QR code. Scan it with the phone camera to install |
| iPhone                    | `npm run setup:device`, `npm run api:device`, `npm run prepare:ios` once, then `npm run install:ios` | Builds, signs, installs and opens the app on a connected iPhone |

Add `-- --autopilot` to a simulator command (for example `npm run run:ios-sim -- --autopilot`) to make the app walk through the journey below by itself. One run fills Sentry and Oodle with a complete sample session. Use a fresh API (`npm run api` with a new `DATA_FILE`), because the autopilot completes FW-1042 as Ava.

The phone guide is [INSTALL.md](docs/INSTALL.md). Toolchains, signing and troubleshooting are in [BUILDING.md](docs/BUILDING.md).

Sign in as **Ava · Driver** or **Morgan · Admin** with **Continue with demo email**. The phone sign-in uses the displayed code `123456`; it sends no SMS.

## Walk through the sample

1. Sign in as Ava. Open **Start my day**. Select Truck 12.
2. Open the inspection. Check all six items. Submit a safe inspection, then clock in.
3. Open `FW-1042`. Start the job. Confirm `BOX-201`.
4. Add the sample delivered photo, or use the camera. Complete the job.
5. Open **Comms** and send a dispatch message.
6. Open **More → Pending actions**. Enable offline simulation. Send another message. Disable the simulation and sync.
7. Sign out and sign in as Morgan. Verify the photos. Open invoices: the worker made one for each completed job. Record a demo payment.
8. Open **More → Demo & observability**. Run healthy, slow and failed requests, a handled Dart error and an unhandled Dart error. Get the session IDs.

The `--autopilot` flag runs these steps for you (without the taps). Then follow [TELEMETRY.md § Verify](docs/TELEMETRY.md#verify) to find the same session, replay and trace in Sentry and Oodle.

## Run the service stack

Use Docker Desktop with Compose v2. This starts the API, PostgreSQL, Redis and a separate billing worker. Each process sends its spans to Sentry and Oodle when the backend values are in `.env`.

```sh
make up        # API on 127.0.0.1:4310; set API_BIND_HOST=0.0.0.0 for phones
make logs
make down      # make clean also removes the database volume
```

Do not run `npm run api` and `make up` at the same time; both use port 4310. With `npm run api`, the API keeps its records in `data/state.json` and runs the worker in the same process.

## Layout

| Path            | Content                                                                             |
| --------------- | ----------------------------------------------------------------------------------- |
| `app/`          | The Flutter app. `lib/telemetry/` holds the Sentry and Oodle adapters               |
| `server/`       | The Express + tRPC API and the billing worker. `server/telemetry.ts` is the tracing |
| `shared/`       | The data model and command schema of the API                                        |
| `scripts/`      | Device helpers (`device.mjs`) and the QR install server (`install-android.mjs`)     |
| `tests/`        | API behavior tests, trace propagation test, QR server tests                         |
| `app/test/`     | Flutter unit tests and a smoke test that opens every screen                         |

## Checks

```sh
npm run check       # API types, workflow tests, trace propagation test, QR server tests
make check-app      # flutter analyze + flutter test
```

`tests/tracing.test.ts` sends a request with an app `traceparent` and checks that the API span, the workflow span and the worker's invoice span all have its trace ID. With the Compose stack running, `npm run smoke:stack` checks PostgreSQL retries, the separate worker, payments and the Redis report.

## Sample boundaries

The sample has no real SMS, calls, card processing, push notifications, route optimization or vehicle tracking. The route drawing is an illustration. The Flutter version has no device notifications or push registration. The in-app inbox works on all platforms.
