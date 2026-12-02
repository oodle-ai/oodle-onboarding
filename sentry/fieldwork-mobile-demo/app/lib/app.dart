import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'navigation.dart';
import 'screens/comms.dart';
import 'screens/home.dart';
import 'screens/more.dart';
import 'screens/office.dart';
import 'screens/orders.dart';
import 'screens/schedule.dart';
import 'screens/shift.dart';
import 'screens/welcome.dart';
import 'state.dart';
import 'telemetry/telemetry.dart';
import 'ui.dart';

/// The detail screens: route name → app bar title and body.
final Map<String, (String, WidgetBuilder)> _detailRoutes = {
  'Order': ('Job details', (_) => const OrderScreen()),
  'NewOrder': ('New order', (_) => const NewOrderScreen()),
  'Customers': ('Customers', (_) => const CustomersScreen()),
  'Customer': ('Customer & site', (_) => const CustomerScreen()),
  'Invoices': ('Invoices & payments', (_) => const InvoicesScreen()),
  'Inspection': ('Vehicle inspection', (_) => const InspectionScreen()),
  'Shift': ('My shift', (_) => const ShiftScreen()),
  'Fleet': ('Fleet & shop', (_) => const FleetScreen()),
  'Notifications': ('Inbox', (_) => const NotificationsScreen()),
  'Diagnostics': ('Demo & observability', (_) => const DiagnosticsScreen()),
  'Queue': ('Pending actions', (_) => const QueueScreen()),
  'Search': ('Search', (_) => const SearchScreen()),
};

const Set<String> _officeRoutes = {'Dispatch', 'NewOrder', 'Invoices'};

Widget _tabBody(String tab) => switch (tab) {
  'Schedule' => const ScheduleScreen(),
  'Dispatch' => const DispatchScreen(),
  'Comms' => const CommsScreen(),
  'More' => const MoreScreen(),
  _ => const HomeScreen(),
};

class FieldworkApp extends StatelessWidget {
  const FieldworkApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => AppScope(
    state: state,
    child: ListenableBuilder(
      listenable: state,
      builder: (context, _) => telemetry.wrap(_app(context)),
    ),
  );

  Widget _app(BuildContext context) {
    final theme = ThemeData(
      useMaterial3: true,
      colorSchemeSeed: C.green,
      scaffoldBackgroundColor: C.bg,
      appBarTheme: const AppBarTheme(
        backgroundColor: C.bg,
        foregroundColor: C.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: C.ink,
        ),
      ),
    );
    if (state.booting) {
      return MaterialApp(
        key: const ValueKey('booting'),
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: const Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: C.green),
                Gap(14),
                Txt('Opening your workspace…', muted: true),
              ],
            ),
          ),
        ),
      );
    }
    final user = state.session?.user;
    // A new MaterialApp for each profile: the stack starts again, and the
    // first view of the new session is its first screen.
    return MaterialApp(
      key: ValueKey(user?.id ?? 'signed-out'),
      title: 'Fieldwork One',
      debugShowCheckedModeBanner: false,
      theme: theme,
      navigatorKey: navigatorKeyFor(user?.id ?? 'signed-out'),
      navigatorObservers: [...telemetry.observers(), _ViewObserver()],
      initialRoute: user == null ? 'Welcome' : 'Home',
      onGenerateRoute: (settings) => _route(settings, user),
      builder: (context, child) => _ToastLayer(child: child!),
    );
  }

  Route<void> _route(RouteSettings settings, User? user) {
    var name = settings.name ?? 'Home';
    if (user == null) name = 'Welcome';
    if (user != null && name == 'Welcome') name = 'Home';
    if (!(user?.office ?? false) && _officeRoutes.contains(name)) name = 'Home';
    final named = RouteSettings(name: name, arguments: settings.arguments);
    if (name == 'Welcome') {
      return MaterialPageRoute(
        settings: named,
        builder: (_) => const WelcomeScreen(),
      );
    }
    final detail = _detailRoutes[name];
    if (detail != null) {
      final (title, body) = detail;
      return MaterialPageRoute(
        settings: named,
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: SafeArea(top: false, child: Builder(builder: body)),
        ),
      );
    }
    final tab = tabRoutes.contains(name) ? name : 'Home';
    // Tabs change without an animation, as a tab bar does.
    return PageRouteBuilder<void>(
      settings: RouteSettings(name: tab),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) => _TabScaffold(tab: tab),
    );
  }
}

/// Tells the adapters that a new screen is on top, and keeps the current
/// tab for the tab bar.
class _ViewObserver extends NavigatorObserver {
  void _top(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name == null) return;
    if (tabRoutes.contains(name)) currentTab.value = name;
    telemetry.view(name);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _top(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _top(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _top(previousRoute);
}

class _TabScaffold extends StatelessWidget {
  const _TabScaffold({required this.tab});
  final String tab;

  static const _icons = {
    'Home': Icons.grid_view_rounded,
    'Schedule': Icons.calendar_today_outlined,
    'Dispatch': Icons.navigation_outlined,
    'Comms': Icons.chat_bubble_outline,
    'More': Icons.menu,
  };

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final tabs = [
      for (final t in tabRoutes)
        if (t != 'Dispatch' || app.office) t,
    ];
    return Scaffold(
      body: Column(
        children: [
          const _Header(),
          Expanded(child: _tabBody(tab)),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xfffbfcf8),
        indicatorColor: const Color(0xffe7eedc),
        height: 69,
        selectedIndex: tabs.indexOf(tab).clamp(0, tabs.length - 1),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => openTab(context, tabs[i]),
        destinations: [
          for (final t in tabs)
            NavigationDestination(
              icon: Icon(_icons[t], color: C.muted),
              selectedIcon: Icon(_icons[t], color: C.green),
              label: t,
            ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final userId = app.session?.user.id;
    final unread =
        app.data?.notifications
            .where((n) => !n.readBy.contains(userId))
            .length ??
        0;
    return Container(
      decoration: const BoxDecoration(
        color: C.bg,
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const BrandMark(),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.search, color: C.ink),
                    onPressed: () => openScreen(context, 'Search'),
                  ),
                  IconButton(
                    tooltip: 'Notifications, $unread unread',
                    icon: Badge(
                      isLabelVisible: unread > 0,
                      smallSize: 7,
                      backgroundColor: const Color(0xffcb9d45),
                      child: const Icon(Icons.notifications_none, color: C.ink),
                    ),
                    onPressed: () => openScreen(context, 'Notifications'),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10, top: 4),
                child: Row(
                  children: [
                    const Expanded(
                      child: Txt(
                        'HARBOR ENVIRONMENTAL',
                        muted: true,
                        size: 11,
                        weight: FontWeight.w600,
                        spacing: 0.4,
                      ),
                    ),
                    Pill('RUM DEMO', tone: Tone.gray),
                  ],
                ),
              ),
              if (app.office) ...[
                const Gap(12),
                Choices(
                  values: const ['office', 'field'],
                  value: app.workspace,
                  labels: const {'office': 'Office', 'field': 'My field work'},
                  onChanged: app.setWorkspace,
                ),
              ],
              if (app.queue.isNotEmpty || app.sync == SyncState.offline) ...[
                const Gap(10),
                GestureDetector(
                  onTap: () => openScreen(context, 'Queue'),
                  child: Txt(
                    app.queue.isNotEmpty
                        ? '${app.queue.length} pending actions · Tap to review'
                        : 'Offline · Showing saved data',
                    color: C.amber,
                    size: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The toast above every screen.
class _ToastLayer extends StatelessWidget {
  const _ToastLayer({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final toast = app.toast;
    return Stack(
      children: [
        child,
        if (toast != null)
          Positioned(
            left: 18,
            right: 18,
            bottom: app.session != null ? 96 : 25,
            child: SafeArea(
              top: false,
              child: Center(
                child: Semantics(
                  liveRegion: true,
                  child: Material(
                    elevation: 5,
                    color: toast.tone == ToastTone.error
                        ? const Color(0xff893b34)
                        : C.ink,
                    borderRadius: BorderRadius.circular(15),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 550),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Txt(toast.message, color: C.white, height: 1.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
