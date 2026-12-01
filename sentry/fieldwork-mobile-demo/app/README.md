# Fieldwork One Flutter app

The Flutter app of the Sentry + Oodle mobile demo. Use the helper scripts from the demo directory to run it; they pass the app settings from `.env`. See the [demo README](../README.md) and [BUILDING.md](../docs/BUILDING.md).

| Path                  | Content                                                       |
| --------------------- | ------------------------------------------------------------- |
| `lib/main.dart`       | The SDK start order                                           |
| `lib/telemetry/`      | The `Telemetry` interface and the Sentry and Oodle adapters   |
| `lib/state.dart`      | Session, workspace cache and offline queue                    |
| `lib/screens/`        | The screens; each one is a named route                        |
| `test/`               | Unit tests and a smoke test that opens every screen           |
