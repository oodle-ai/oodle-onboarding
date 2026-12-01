// The Oodle RUM adapter (package oodle_flutter).
import 'package:flutter/widgets.dart';
import 'package:oodle_flutter/oodle_flutter.dart';

import '../config.dart';
import '../model.dart';
import 'types.dart';

class OodleTelemetry implements Telemetry {
  bool _enabled = false;
  String _status = 'Oodle not started';
  String? _currentView;
  bool _viewReady = false;
  bool _displayed = false;
  bool _consent = true;
  bool _replay = true;
  late final OodleNavigatorObserver _observer = OodleNavigatorObserver(
    // The route name is the view name. An order or customer screen also
    // records its ID, so the RUM Explorer can filter views by record.
    viewInfoExtractor: (route) {
      final name = route.settings.name;
      if (name == null || name.isEmpty) return null;
      final args = route.settings.arguments;
      return OodleViewInfo(
        name: name,
        attributes: args is String ? {'record.id': args} : null,
      );
    },
  );

  OodleRumConfig get _config => OodleRumConfig(
    instanceId: oodleConfig.instanceId,
    apiKey: oodleConfig.apiKey,
    endpoint: oodleConfig.endpoint,
    service: appService,
    env: appEnv,
    version: appVersion,
    // The stored consent is read after the SDK starts, because the
    // storage needs the binding that the SDK makes. Events wait on the
    // device until start() sets the consent.
    trackingConsent: TrackingConsent.pending,
    sessionSampleRate: oodleConfig.sessionRate,
    traceSampleRate: oodleConfig.traceRate,
    // W3C trace context to the API host only. With Sentry on, Sentry's
    // HTTP client adds the traceparent first and Oodle reuses it, so both
    // tools link the request to the same backend trace.
    allowedTracingUrls: [
      TracingUrl(apiHost, propagators: const [Propagator.tracecontext]),
    ],
    tags: const {'demo.name': 'fieldwork-one', 'data.synthetic': true},
    sessionReplay: SessionReplayConfig(
      sampleRate: oodleConfig.replayRate,
      textAndInputPrivacy: TextAndInputPrivacy.maskAllInputs,
      touchPrivacy: TouchPrivacy.show,
    ),
  );

  @override
  String get status => _status;

  @override
  Future<void> host(Future<void> Function() body) async {
    if (!oodleConfig.configured) {
      _status = 'Oodle values missing: set APP_OODLE_* in .env and rebuild';
      return body();
    }
    // runApp makes the binding and runs [body] in the SDK zone. With a
    // configuration that it rejects, it logs the reason and runs [body]
    // with no SDK.
    await OodleRum.runApp(_config, () async {
      _enabled = OodleRum.isInitialized();
      _status = _enabled ? 'Oodle enabled' : 'Oodle configuration rejected';
      await body();
    });
  }

  @override
  Future<void> start({required bool consent}) async {
    if (!_enabled) return;
    await this.consent(consent);
  }

  @override
  void view(String name) {
    if (!_enabled || _currentView == name) return;
    _currentView = name;
    _viewReady = false;
  }

  @override
  void action(String name, [Attributes attributes = const {}]) {
    if (_enabled) OodleRum.addAction(name, attributes: attributes);
  }

  @override
  void error(
    Object error,
    StackTrace? stackTrace, [
    Attributes attributes = const {},
  ]) {
    if (_enabled) {
      OodleRum.addError(error, stackTrace: stackTrace, attributes: attributes);
    }
  }

  @override
  Future<void> user(User? user) async {
    if (!_enabled) return;
    // A new profile starts a new session, so one session has one user.
    OodleRum.stopSession();
    _currentView = null;
    if (user == null) {
      OodleRum.clearUser();
      return;
    }
    OodleRum.setUser(
      UserInfo(
        id: user.id,
        name: user.name,
        email: user.email,
        extraInfo: {'business.role': user.role},
      ),
    );
    OodleRum.addFeatureFlag('unified_workspace', user.office);
  }

  @override
  Future<void> consent(bool granted) async {
    _consent = granted;
    if (!_enabled) return;
    OodleRum.setTrackingConsent(
      granted ? TrackingConsent.granted : TrackingConsent.notGranted,
    );
    await replay(_replay);
  }

  @override
  Future<void> replay(bool record) async {
    _replay = record;
    if (!_enabled) return;
    if (record && _consent) {
      OodleSessionReplay.start();
    } else {
      OodleSessionReplay.stop();
    }
  }

  @override
  void ready() {
    if (!_enabled || _currentView == null || _viewReady) return;
    _viewReady = true;
    OodleRum.addTiming('content_ready');
    OodleRum.reportViewLoaded();
    if (!_displayed) {
      _displayed = true;
      OodleRum.reportAppFullyDisplayed();
    }
  }

  @override
  Future<List<String>> sessionIds() async {
    if (!_enabled) return const [];
    final id = OodleRum.getSessionId();
    return id.isEmpty ? const [] : ['Oodle session: $id'];
  }

  @override
  Future<T> operation<T>(
    String name,
    String key,
    Future<T> Function() action,
  ) async {
    if (_enabled) OodleRum.startOperation(name, key: key);
    try {
      final result = await action();
      if (_enabled) OodleRum.succeedOperation(name, key: key);
      return result;
    } catch (_) {
      if (_enabled) OodleRum.failOperation(name, key: key, reason: 'error');
      rethrow;
    }
  }

  /// The Oodle SDK makes a new trace for each request already.
  @override
  Future<void> background(String name, Future<void> Function() action) =>
      action();

  // OodleRumApp records taps and is the root of the Oodle replay. It is
  // there only when the SDK runs.
  @override
  Widget wrap(Widget app) => _enabled ? OodleRumApp(child: app) : app;

  @override
  List<NavigatorObserver> observers() => _enabled ? [_observer] : const [];
}
