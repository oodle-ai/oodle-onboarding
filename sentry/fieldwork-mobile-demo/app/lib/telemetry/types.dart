import 'package:flutter/widgets.dart';

import '../model.dart';

typedef Attributes = Map<String, Object>;

/// One interface for each SDK. The screens call only this interface, so
/// the provider setting changes no screen code.
abstract class Telemetry {
  /// Runs [body] in the zone of the SDK. The Oodle SDK makes the binding
  /// and records print lines in its zone. Call [start] inside [body].
  Future<void> host(Future<void> Function() body);

  /// Starts the SDK after the binding exists. With [consent] false, the
  /// SDK collects nothing until [consent] is called with true.
  Future<void> start({required bool consent});

  /// A short status line for the demo settings screen.
  String get status;

  /// A new screen is on top. The navigator observers start the views;
  /// this resets what [ready] reports for the new screen.
  void view(String name);
  void action(String name, [Attributes attributes = const {}]);
  void error(Object error, StackTrace? stackTrace, [Attributes attributes]);
  Future<void> user(User? user);
  Future<void> consent(bool granted);
  Future<void> replay(bool record);

  /// The current screen shows its data.
  void ready();

  /// Lines such as `Oodle session: <id>`, for the demo settings screen.
  Future<List<String>> sessionIds();

  /// Records a workflow operation with its result and duration.
  Future<T> operation<T>(String name, String key, Future<T> Function() action);

  /// Runs background work, such as the periodic sync, in a trace of its
  /// own, so it does not join the trace of the current screen.
  Future<void> background(String name, Future<void> Function() action);

  /// The widgets that the SDK needs above the app: tap tracking and the
  /// root of the session replay.
  Widget wrap(Widget app);

  /// The navigator observers that start a view for each named route.
  List<NavigatorObserver> observers();
}
