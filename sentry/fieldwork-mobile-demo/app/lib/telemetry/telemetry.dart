// Selects the SDK adapters from APP_TELEMETRY_PROVIDER: sentry, oodle,
// both (the default) or none. Both SDKs are in every build. Only the
// selected ones start.
import 'package:flutter/widgets.dart';

import '../config.dart';
import '../model.dart';
import 'oodle.dart';
import 'sentry.dart';
import 'types.dart';

export 'types.dart';

class _Combined implements Telemetry {
  _Combined(this._sdks);

  final List<Telemetry> _sdks;

  /// The Oodle zone is the outer zone. It makes the binding and records
  /// print lines, and Sentry starts inside it after the binding exists.
  @override
  Future<void> host(Future<void> Function() body) {
    Future<void> Function() run = body;
    for (final sdk in _sdks.reversed) {
      final inner = run;
      run = () => sdk.host(inner);
    }
    return run();
  }

  @override
  Future<void> start({required bool consent}) async {
    for (final sdk in _sdks) {
      await sdk.start(consent: consent);
    }
  }

  @override
  String get status => _sdks.isEmpty
      ? 'No telemetry provider selected'
      : _sdks.map((s) => s.status).join(' · ');

  @override
  void view(String name) {
    for (final sdk in _sdks) {
      sdk.view(name);
    }
  }

  @override
  void action(String name, [Attributes attributes = const {}]) {
    for (final sdk in _sdks) {
      sdk.action(name, attributes);
    }
  }

  @override
  void error(
    Object error,
    StackTrace? stackTrace, [
    Attributes attributes = const {},
  ]) {
    for (final sdk in _sdks) {
      sdk.error(error, stackTrace, attributes);
    }
  }

  @override
  Future<void> user(User? user) async {
    await Future.wait(_sdks.map((s) => s.user(user)));
  }

  @override
  Future<void> consent(bool granted) async {
    await Future.wait(_sdks.map((s) => s.consent(granted)));
  }

  @override
  Future<void> replay(bool record) async {
    await Future.wait(_sdks.map((s) => s.replay(record)));
  }

  @override
  void ready() {
    for (final sdk in _sdks) {
      sdk.ready();
    }
  }

  @override
  Future<List<String>> sessionIds() async => [
    for (final sdk in _sdks) ...await sdk.sessionIds(),
  ];

  /// Each SDK wraps the next, so one call records the operation in all.
  @override
  Future<T> operation<T>(String name, String key, Future<T> Function() action) {
    Future<T> Function() run = action;
    for (final sdk in _sdks.reversed) {
      final inner = run;
      run = () => sdk.operation(name, key, inner);
    }
    return run();
  }

  @override
  Future<void> background(String name, Future<void> Function() action) {
    Future<void> Function() run = action;
    for (final sdk in _sdks.reversed) {
      final inner = run;
      run = () => sdk.background(name, inner);
    }
    return run();
  }

  /// OodleRumApp outside SentryWidget, so the Oodle replay root holds the
  /// whole app.
  @override
  Widget wrap(Widget app) {
    var result = app;
    for (final sdk in _sdks.reversed) {
      result = sdk.wrap(result);
    }
    return result;
  }

  @override
  List<NavigatorObserver> observers() => [
    for (final sdk in _sdks) ...sdk.observers(),
  ];
}

final Telemetry telemetry = _Combined([
  if (telemetryProvider.usesOodle) OodleTelemetry(),
  if (telemetryProvider.usesSentry) SentryTelemetry(),
]);

String get telemetryName => telemetryProvider.label;
