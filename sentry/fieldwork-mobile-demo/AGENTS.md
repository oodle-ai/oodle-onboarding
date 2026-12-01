# Fieldwork mobile demo (Flutter, Sentry + Oodle)

- Keep all names, records, service identifiers, assets and examples synthetic. Do not copy customer telemetry, screenshots, DSNs, application IDs, hostnames or credentials into this public demo.
- Present this sample as an observability teaching workload. Do not add customer comparisons, feature-parity claims, migration claims or commercial operations marketing. Keep the demo scope visible in the UI and docs.
- Keep the screens, workflows and API behavior aligned with `datadog/fieldwork-mobile-demo`. This demo is self-contained: it has its own copy of the API, so a change there does not change this demo.
- The screens call only the `Telemetry` interface (`app/lib/telemetry/types.dart`). Keep SDK calls in `telemetry/sentry.dart` and `telemetry/oodle.dart`. `APP_TELEMETRY_PROVIDER` selects `both`, `sentry`, `oodle` or `none`. Both SDKs are in every build; only the selected ones start.
- Start order: `OodleRum.runApp` makes the binding and runs the rest in its zone. Do not make the binding before it. Read the stored consent, then start Sentry without an app runner, then run the app. The Oodle config starts with consent `pending` because storage needs the binding.
- Sentry adds `traceparent` (`propagateTraceparent`) and the Oodle SDK reuses it. Keep the trace headers limited to the API host in both SDKs. Each API call makes a new HTTP client, so the Sentry wrapper and the Oodle `HttpOverrides` see it.
- Every screen is a named route, so both navigator observers name the views the same way. A tab change replaces the tab route. Use the helpers in `app/lib/navigation.dart`.
- The API uses OpenTelemetry for traces, with one exporter to Sentry's OTLP endpoint and one to Oodle. Keep Sentry's own tracing off (no `tracesSampleRate`) so no span is sent twice. Import `server/telemetry.ts` before any module that it instruments.
- `OODLE_API_KEY` is an ingestion key for the backend. Never put it, `SENTRY_DSN` of the backend, `SESSION_SECRET` or signing material in an `APP_*` value. Only `APP_*` values go into `build/app-config.json` and the app.
- Keep builds local: Flutter, Gradle and Xcode. Do not add hosted build services, account setup or environment uploads. Signing values go to the ignored `app/ios/Flutter/Signing.xcconfig`, not to the tracked Xcode project.
- The QR install server must expose only the install page, QR image and APK. A project-directory file server can expose credentials from `.env`. Start it only after a successful build in `install:android`. Keep `serve:android` for an existing APK.
- `install:ios` selects the iPhone before the build, so automatic signing registers it and a long build does not fail at the install step. Keep `build:ios` build-only.
- Keep request IDs stable across offline retries. A failed response can occur after the server commits a change.
- File-store mode must have one process. Use PostgreSQL for a separate worker or multiple processes.
- Import Material from `package:material_ui/material_ui.dart`. `package:flutter/material.dart` is deprecated in Flutter 3.47 and later.
- Run `npm run check` and `make check-app` after a change. `app/test/screens_test.dart` opens every screen at two phone widths with real fonts; update its fixtures from a fresh seed when the snapshot shape changes.
- Write new prose and comments in Simplified Technical English. Add a reason when a code comment is needed.
