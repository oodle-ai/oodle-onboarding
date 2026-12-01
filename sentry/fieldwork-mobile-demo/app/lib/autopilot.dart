// The demo autopilot (APP_DEMO_AUTOPILOT=true, or `--autopilot` on the
// run helpers). At start, it walks through the README journey as Ava: the
// tabs, an inspection, clock-in, a delivery with the sample photo, a
// message, the request scenarios and the error scenarios. It uses the
// same workflow calls and named routes as the buttons, so both SDKs record
// the same views, workflow operations, requests, errors and traces.
//
// Each step prints `AUTOPILOT ...` to the app log. A step that the
// server rejects (for example, a job that is already complete) is logged
// and skipped.
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'api.dart';
import 'model.dart';
import 'navigation.dart';
import 'sample_photo.dart';
import 'state.dart';
import 'telemetry/telemetry.dart';

Future<void> _pause([int ms = 1500]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

BuildContext? get _context => navigatorKey.currentContext;

Future<void> _screen(String name, [String? argument]) async {
  final context = _context;
  if (context == null) return;
  if (tabRoutes.contains(name)) {
    openTab(context, name);
  } else {
    unawaited(openScreen(context, name, argument));
  }
  debugPrint('AUTOPILOT view $name${argument == null ? '' : ' $argument'}');
  await _pause();
}

Future<void> _step(String name, Future<void> Function() action) async {
  try {
    await action();
    debugPrint('AUTOPILOT ok $name');
  } catch (error) {
    debugPrint('AUTOPILOT skipped $name: $error');
  }
  await _pause(800);
}

Future<void> runAutopilot(AppState app) async {
  debugPrint('AUTOPILOT start (${telemetry.status})');
  await _pause(2000);
  if (app.session?.user.id != 'driver-ava') {
    if (app.session != null) await app.logout();
    await _pause();
    await _step('sign in as Ava', () => app.login('driver-ava'));
    await _pause(2500);
  }

  for (final tab in ['Schedule', 'Comms', 'More', 'Home']) {
    await _screen(tab);
  }

  final userId = app.session!.user.id;
  if (app.data?.activeShift(userId) == null) {
    await _screen('Inspection', 'truck-12');
    await _step(
      'inspection',
      () => app.run({
        'type': 'inspection.submit',
        'vehicleId': 'truck-12',
        'checks': inspectionChecks,
        'defect': '',
      }),
    );
    await _screen('Shift');
    await _step(
      'clock in',
      () => app.run({'type': 'shift.clock_in', 'vehicleId': 'truck-12'}),
    );
    await _screen('Home');
  }

  await _screen('Order', 'FW-1042');
  if (app.data?.order('FW-1042')?.status == 'scheduled') {
    await _step(
      'start FW-1042',
      () => app.run({'type': 'order.start', 'orderId': 'FW-1042'}),
    );
  }
  if (app.data?.order('FW-1042')?.status == 'in_progress') {
    await _step(
      'confirm BOX-201',
      () => app.run({
        'type': 'order.confirm_container',
        'orderId': 'FW-1042',
        'assetId': 'BOX-201',
      }),
    );
    await _step(
      'sample photo',
      () => app.run({
        'type': 'order.photo',
        'orderId': 'FW-1042',
        'kind': 'delivered',
        'base64': samplePhoto,
      }),
    );
    await _step(
      'complete FW-1042',
      () => app.run({
        'type': 'order.complete',
        'orderId': 'FW-1042',
        'note': 'Placed by the gate. Autopilot run.',
        'signature': 'Demo recipient',
      }),
    );
  }

  await _screen('Comms');
  await _step(
    'dispatch message',
    () => app.run({
      'type': 'message.send',
      'channel': 'dispatch',
      'text': 'FW-1042 is complete. (Autopilot)',
    }),
  );

  await _screen('Diagnostics');
  for (final scenario in ['healthy', 'slow', 'error']) {
    await _step('$scenario request', () async {
      try {
        await trpcQuery('diagnostics.probe', app.session!.token, {
          'scenario': scenario,
        });
      } on ApiException catch (error, stack) {
        telemetry.error(error, stack, {'demo.scenario': scenario});
        if (scenario != 'error') rethrow;
      }
    });
  }
  await _step('handled error', () async {
    telemetry.error(
      StateError('Demo: photo processing failed'),
      StackTrace.current,
      {'demo.scenario': 'handled_error'},
    );
  });
  // Both SDKs record an uncaught error from their error handlers.
  unawaited(
    Future<void>.delayed(
      Duration.zero,
      () => throw StateError('Demo: unhandled route optimizer failure'),
    ),
  );
  debugPrint('AUTOPILOT ok unhandled error thrown');
  await _pause();

  final ids = await telemetry.sessionIds();
  debugPrint('AUTOPILOT session IDs: ${ids.join(' | ')}');
  await _screen('Home');
  debugPrint('AUTOPILOT done');
}
