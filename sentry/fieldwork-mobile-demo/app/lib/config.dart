// Build settings. The helper scripts write the APP_* values of `.env` to
// build/app-config.json and pass that file with --dart-define-from-file.
// Only APP_* values reach the app. Server keys never enter the build.
import 'dart:io';

const String _apiDefine = String.fromEnvironment('APP_API_URL');

/// The demo API. Without a value, the app uses the host loopback address
/// of the simulator or emulator.
String get apiUrl {
  final value = _apiDefine.isNotEmpty
      ? _apiDefine
      : Platform.isAndroid
      ? 'http://10.0.2.2:4310'
      : 'http://localhost:4310';
  return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

/// The host of [apiUrl]. Only requests to this host get trace headers.
String get apiHost => Uri.parse(apiUrl).host;

/// The SDKs that the app starts.
enum TelemetryProvider {
  sentry('sentry', 'Sentry'),
  oodle('oodle', 'Oodle RUM'),
  both('both', 'Sentry + Oodle RUM'),
  none('none', 'No telemetry');

  const TelemetryProvider(this.id, this.label);
  final String id;
  final String label;

  bool get usesSentry => this == TelemetryProvider.sentry || this == both;
  bool get usesOodle => this == TelemetryProvider.oodle || this == both;
}

final TelemetryProvider telemetryProvider = TelemetryProvider.values.firstWhere(
  (p) => p.id == const String.fromEnvironment('APP_TELEMETRY_PROVIDER'),
  orElse: () => TelemetryProvider.both,
);

/// The deployment environment of both SDKs.
const String appEnv = String.fromEnvironment('APP_ENV', defaultValue: 'demo');

/// A sample rate from 0 to 100.
double _rate(String value) {
  final rate = double.tryParse(value) ?? 100;
  return rate.clamp(0, 100).toDouble();
}

class SentrySettings {
  const SentrySettings();

  /// The DSN of a Flutter project. A DSN is a public client key.
  String get dsn => const String.fromEnvironment('APP_SENTRY_DSN');
  bool get configured => dsn.isNotEmpty;
  double get tracesRate =>
      _rate(const String.fromEnvironment('APP_SENTRY_TRACES_SAMPLE_RATE'));
  double get replayRate =>
      _rate(const String.fromEnvironment('APP_SENTRY_REPLAY_SAMPLE_RATE'));
}

class OodleSettings {
  const OodleSettings();
  String get instanceId =>
      const String.fromEnvironment('APP_OODLE_INSTANCE_ID');

  /// A RUM key. It can write RUM data only, so it is safe in the app.
  String get apiKey => const String.fromEnvironment('APP_OODLE_RUM_API_KEY');
  String get endpoint => const String.fromEnvironment('APP_OODLE_RUM_ENDPOINT');
  bool get configured =>
      instanceId.isNotEmpty && apiKey.isNotEmpty && endpoint.isNotEmpty;
  double get sessionRate =>
      _rate(const String.fromEnvironment('APP_OODLE_SESSION_SAMPLE_RATE'));
  double get replayRate =>
      _rate(const String.fromEnvironment('APP_OODLE_REPLAY_SAMPLE_RATE'));
  double get traceRate =>
      _rate(const String.fromEnvironment('APP_OODLE_TRACE_SAMPLE_RATE'));
}

const SentrySettings sentryConfig = SentrySettings();
const OodleSettings oodleConfig = OodleSettings();

/// Walks through the demo journey at start (lib/autopilot.dart).
const bool demoAutopilot = bool.fromEnvironment('APP_DEMO_AUTOPILOT');

const String appService = 'fieldwork-one-flutter';
const String appVersion = '1.0.0';
