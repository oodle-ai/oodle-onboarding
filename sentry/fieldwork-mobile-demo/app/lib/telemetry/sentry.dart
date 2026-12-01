// The Sentry adapter (package sentry_flutter): errors, native crashes,
// performance transactions, HTTP spans, breadcrumbs and session replay.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:oodle_flutter/oodle_flutter.dart' show OodlePrivacy;
import 'package:sentry_flutter/sentry_flutter.dart';

import '../api.dart';
import '../config.dart';
import '../model.dart';
import 'types.dart';

class SentryTelemetry implements Telemetry {
  bool _enabled = false;
  bool _consent = true;
  bool _replay = true;
  bool _viewReady = false;
  String _status = 'Sentry not started';
  SentryNavigatorObserver? _observer;
  User? _user;

  void _configure(SentryFlutterOptions options) {
    options
      ..dsn = sentryConfig.dsn
      ..environment = appEnv
      ..release = '$appService@$appVersion'
      ..dist = '1'
      // Dart errors, native crashes, ANRs (Android) and app hangs (iOS).
      ..enableNativeCrashHandling = true
      ..anrEnabled = true
      ..enableAppHangTracking = true
      ..enableAutoSessionTracking = true
      // Screen loads, app start, frames, taps and HTTP requests.
      ..tracesSampleRate = sentryConfig.tracesRate / 100
      ..enableTimeToFullDisplayTracing = true
      ..enableUserInteractionBreadcrumbs = true
      ..enableUserInteractionTracing = true
      // Trace headers go to the demo API only. `traceparent` is on, so
      // the OpenTelemetry API continues the trace, and the Oodle SDK
      // reuses the same IDs for its RUM resource.
      ..propagateTraceparent = true
      ..tracePropagationTargets.clear()
      ..tracePropagationTargets.add(apiHost)
      // The app sends only synthetic profile data.
      ..sendDefaultPii = false;
    options.replay
      ..sessionSampleRate = sentryConfig.replayRate / 100
      ..onErrorSampleRate = 1.0;
    // Text shows. Text fields, images and OodlePrivacy areas are masked,
    // the same rules as the Oodle replay.
    options.privacy
      ..maskAllText = false
      ..maskAllImages = true
      // ignore: experimental_member_use
      ..mask<EditableText>()
      // ignore: experimental_member_use
      ..mask<OodlePrivacy>();
  }

  @override
  String get status => _status;

  @override
  Future<void> host(Future<void> Function() body) => body();

  @override
  Future<void> start({required bool consent}) async {
    _consent = consent;
    if (!sentryConfig.configured) {
      _status = 'Sentry DSN missing: set APP_SENTRY_DSN in .env and rebuild';
      return;
    }
    if (!consent) {
      // The SDK has no consent state. It starts only after consent.
      _status = 'Sentry waits for consent';
      return;
    }
    await _init();
  }

  Future<void> _init() async {
    // The binding exists (main.dart), so init needs no app runner. Its
    // error handlers call the handlers that the Oodle SDK set before.
    await SentryFlutter.init(_configure);
    _enabled = Sentry.isEnabled;
    _status = _enabled ? 'Sentry enabled' : 'Sentry failed to start';
    if (!_enabled) return;
    httpClientWrapper = (inner) => SentryHttpClient(client: inner);
    await Sentry.configureScope((scope) {
      scope.setTag('demo.name', 'fieldwork-one');
      scope.setTag('data.synthetic', 'true');
    });
    await user(_user);
    if (!_replay) await SentryFlutter.replay.pause();
  }

  @override
  void view(String name) {
    _viewReady = false;
  }

  @override
  void action(String name, [Attributes attributes = const {}]) {
    if (!_enabled) return;
    unawaited(
      Sentry.addBreadcrumb(
        Breadcrumb(
          category: 'action',
          message: name,
          data: attributes,
          type: 'user',
        ),
      ),
    );
  }

  @override
  void error(
    Object error,
    StackTrace? stackTrace, [
    Attributes attributes = const {},
  ]) {
    if (!_enabled) return;
    unawaited(
      Sentry.captureException(
        error,
        stackTrace: stackTrace,
        withScope: (scope) => scope.setContexts('attributes', attributes),
      ),
    );
  }

  @override
  Future<void> user(User? user) async {
    _user = user;
    if (!_enabled) return;
    await Sentry.configureScope((scope) {
      scope.setUser(
        user == null
            ? null
            : SentryUser(
                id: user.id,
                username: user.name,
                data: {'business.role': user.role},
              ),
      );
      if (user != null) scope.setTag('business.role', user.role);
    });
  }

  /// Sentry has no consent API. A grant starts the SDK. A withdrawal
  /// closes it, and close() stops the native SDK too.
  @override
  Future<void> consent(bool granted) async {
    if (granted == _consent) return;
    _consent = granted;
    if (!sentryConfig.configured) return;
    if (granted) {
      await _init();
      return;
    }
    if (_enabled) {
      _enabled = false;
      httpClientWrapper = null;
      await Sentry.close();
    }
    _status = 'Sentry paused (no consent)';
  }

  @override
  Future<void> replay(bool record) async {
    _replay = record;
    if (!_enabled) return;
    if (record) {
      await SentryFlutter.replay.resume();
    } else {
      await SentryFlutter.replay.pause();
    }
  }

  /// Time to full display of the screen that the navigator observer
  /// opened.
  @override
  void ready() {
    if (!_enabled || _viewReady) return;
    _viewReady = true;
    final display = SentryFlutter.currentDisplay();
    if (display != null) unawaited(display.reportFullyDisplayed());
  }

  /// The SDK gives the app no session or replay ID. A Sentry search by
  /// the user ID finds the replay, errors and transactions.
  @override
  Future<List<String>> sessionIds() async {
    if (!_enabled) return const [];
    final id = _user?.id;
    return [
      id == null
          ? 'Sentry: sign in, then search by user.id'
          : 'Sentry: search replays and issues by user.id:$id',
    ];
  }

  /// A root span on a new trace for each workflow command. The SDK runs
  /// in span-streaming mode, where a trace lasts until the next
  /// navigation. A new trace keeps each command, its `http.client` span
  /// and the backend spans in one trace of their own.
  @override
  Future<T> operation<T>(String name, String key, Future<T> Function() action) {
    if (!_enabled) return action();
    HubAdapter().generateNewTrace();
    return Sentry.startSpan(
      'workflow $name',
      (_) => action(),
      parentSpan: null,
      attributes: {
        'sentry.op': SentryAttribute.string('ui.action.workflow'),
        'request.id': SentryAttribute.string(key),
      },
    );
  }

  @override
  Future<void> background(String name, Future<void> Function() action) {
    if (!_enabled) return action();
    HubAdapter().generateNewTrace();
    return Sentry.startSpan(
      name,
      (_) => action(),
      parentSpan: null,
      attributes: {'sentry.op': SentryAttribute.string('app.sync')},
    );
  }

  // SentryWidget holds the tap breadcrumbs and the root of the replay.
  @override
  Widget wrap(Widget app) =>
      sentryConfig.configured ? SentryWidget(child: app) : app;

  @override
  List<NavigatorObserver> observers() {
    if (!sentryConfig.configured) return const [];
    // Made once, after init: the observer reads the SDK options. A new
    // trace for each screen keeps the API requests of one screen together,
    // instead of one trace for the whole session.
    return [
      _observer ??= SentryNavigatorObserver(enableNewTraceOnNavigation: true),
    ];
  }
}
