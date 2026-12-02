// Every screen is a named route, so the Sentry and Oodle navigator
// observers name each view the same way. A tab is a route too: a tab
// change replaces the tab route at the bottom of the stack.
import 'package:flutter/widgets.dart';

GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
String? _navigatorOwner;

/// The navigator of the current profile.
GlobalKey<NavigatorState> get navigatorKey => _navigatorKey;

/// Gives each profile its own navigator key. A [GlobalKey] keeps its state
/// when its widget moves to a new parent. With one shared key, the new
/// MaterialApp of a sign-in or a sign-out keeps the stack of the last
/// profile and ignores its initial route.
GlobalKey<NavigatorState> navigatorKeyFor(String owner) {
  if (owner != _navigatorOwner) {
    _navigatorOwner = owner;
    _navigatorKey = GlobalKey<NavigatorState>();
  }
  return _navigatorKey;
}

/// The tab routes, in tab bar order. Dispatch is for office profiles.
const List<String> tabRoutes = [
  'Home',
  'Schedule',
  'Dispatch',
  'Comms',
  'More',
];

/// The tab route at the bottom of the stack.
final ValueNotifier<String> currentTab = ValueNotifier('Home');

/// Opens a detail screen. [argument] is the record ID, if any.
Future<void> openScreen(
  BuildContext context,
  String name, [
  Object? argument,
]) => Navigator.of(context).pushNamed(name, arguments: argument);

/// Closes the detail screens and shows [tab].
void openTab(BuildContext context, String tab) {
  final navigator = Navigator.of(context);
  navigator.popUntil((route) => route.isFirst);
  if (currentTab.value != tab) navigator.pushReplacementNamed(tab);
}

/// Replaces the current screen, as after an order is created.
void replaceScreen(BuildContext context, String name, [Object? argument]) =>
    Navigator.of(context).pushReplacementNamed(name, arguments: argument);

/// Closes detail screens until the screen [name] is on top.
void popTo(BuildContext context, String name) =>
    Navigator.of(context)
        .popUntil((route) => route.settings.name == name || route.isFirst);

/// The record ID that a detail route was opened with.
String? routeArgument(BuildContext context) {
  final value = ModalRoute.of(context)?.settings.arguments;
  return value is String ? value : null;
}
