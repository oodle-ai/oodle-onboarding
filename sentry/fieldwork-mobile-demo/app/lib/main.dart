// Fieldwork One (Flutter): a field-service sample app that teaches mobile
// observability with Sentry and Oodle RUM. All data is synthetic.
//
// Start order:
// 1. The Oodle SDK (when selected) makes the binding and runs the rest in
//    its zone. Do not make the binding before it.
// 2. The stored consent is read. Storage needs the binding.
// 3. Sentry starts inside the Oodle zone, after the binding exists, so
//    its error handlers call Oodle's handlers too.
// 4. The app runs and restores the saved session. With
//    APP_DEMO_AUTOPILOT, it then walks through the demo journey.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app.dart';
import 'autopilot.dart';
import 'config.dart';
import 'state.dart';
import 'telemetry/telemetry.dart';

Future<void> main() => telemetry.host(() async {
  WidgetsFlutterBinding.ensureInitialized();
  final consent = await AppState.storedConsent();
  try {
    await telemetry.start(consent: consent);
  } catch (error) {
    // The app must run without telemetry.
    debugPrint('Telemetry failed to start: $error');
  }
  final state = AppState(consent: consent);
  runApp(FieldworkApp(state: state));
  unawaited(
    state.boot().then((_) {
      if (demoAutopilot) return runAutopilot(state);
    }),
  );
});
