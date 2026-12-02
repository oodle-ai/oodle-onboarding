// Opens every screen with a workspace from the demo API, for a driver and
// an office profile, and fails on any layout or build error. The SDKs do
// not start in a widget test, so this checks only the app.
import 'dart:convert';
import 'dart:io';

import 'package:fieldwork_one/app.dart';
import 'package:fieldwork_one/model.dart';
import 'package:fieldwork_one/navigation.dart';
import 'package:fieldwork_one/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fonts.dart';

/// The snapshots in test/fixtures come from a fresh seed. The seed dates
/// its orders today, so move them to the day of the test run.
Map<String, dynamic> _snapshot(String profile) {
  final json = jsonDecode(
    File('test/fixtures/snapshot-$profile.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final seeded = (json['orders'] as List).first['date'] as String;
  for (final order in json['orders'] as List) {
    if (order['date'] == seeded) order['date'] = today();
  }
  return json;
}

const _detail = {
  'Order': 'FW-1042',
  'NewOrder': null,
  'Customers': null,
  'Customer': 'c1',
  'Invoices': null,
  'Inspection': 'truck-12',
  'Shift': null,
  'Fleet': null,
  'Notifications': null,
  'Diagnostics': null,
  'Queue': null,
  'Search': null,
};

void main() {
  setUpAll(loadRobotoForTests);

  // A 393 dp iPhone and a 360 dp Android phone.
  for (final (width, height) in [(1179.0, 2556.0), (1080.0, 2340.0)]) {
    for (final profile in ['driver-ava', 'admin-morgan']) {
      testWidgets('every screen renders for $profile at ${width ~/ 3} dp', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, height);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        final json = _snapshot(profile);
        final user = User(Map<String, dynamic>.from(json['user'] as Map));
        final state = AppState(consent: true)
          ..booting = false
          ..session = Session('test-token', user)
          ..data = Snapshot(json)
          ..workspace = user.office ? 'office' : 'field';

        await tester.pumpWidget(FieldworkApp(state: state));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Hello, ${user.firstName}', findRichText: true),
          findsOneWidget,
        );

        final navigator = navigatorKey.currentState!;
        for (final tab in tabRoutes) {
          if (tab == 'Dispatch' && !user.office) continue;
          navigator.pushReplacementNamed(tab);
          await tester.pumpAndSettle();
          expect(currentTab.value, tab, reason: 'tab $tab');
          // Office profiles also see their own field work.
          if (user.office && tab == 'Home') {
            state.setWorkspace('field');
            await tester.pumpAndSettle();
            state.setWorkspace('office');
            await tester.pumpAndSettle();
          }
        }
        for (final entry in _detail.entries) {
          navigator.pushNamed(entry.key, arguments: entry.value);
          await tester.pumpAndSettle();
          final route = find.byType(Navigator);
          expect(route, findsWidgets, reason: entry.key);
          navigator.pop();
          await tester.pumpAndSettle();
        }
      });
    }
  }

  testWidgets('sign-out and sign-in show the first screen of the profile', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final json = _snapshot('driver-ava');
    final user = User(Map<String, dynamic>.from(json['user'] as Map));
    final state = AppState(consent: true)
      ..booting = false
      ..session = Session('test-token', user)
      ..data = Snapshot(json);
    await tester.pumpWidget(FieldworkApp(state: state));
    await tester.pumpAndSettle();
    navigatorKey.currentState!.pushReplacementNamed('More');
    await tester.pumpAndSettle();

    // Fixed pumps, not pumpAndSettle: a stale screen can show a spinner
    // that never settles, and the test must fail, not wait.
    await state.logout();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Choose a demo role'), findsOneWidget);

    // A sign-in sets the session, then the state notifies its listeners.
    // setWorkspace is a public call that notifies.
    state
      ..session = Session('test-token', user)
      ..data = Snapshot(json)
      ..setWorkspace('field');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Choose a demo role'), findsNothing);
    expect(
      find.textContaining('Hello, ${user.firstName}', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('the welcome screen offers the demo profiles', (tester) async {
    final state = AppState(consent: true)..booting = false;
    await tester.pumpWidget(FieldworkApp(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Choose a demo role'), findsOneWidget);
    expect(find.text('Ava · Driver'), findsOneWidget);
    expect(find.text('Continue with demo email'), findsOneWidget);
  });
}
