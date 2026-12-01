import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../illustrations.dart';
import '../model.dart';
import '../navigation.dart';
import '../state.dart';
import '../ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? _report;
  String? _reportKey;

  /// Loads the office report again when the profile, the connection or
  /// the workspace revision changes.
  void _loadReport(AppState app) {
    final session = app.session;
    final key =
        '${session?.token}|${app.office}|${app.offline}|${app.data?.revision}';
    if (key == _reportKey) return;
    _reportKey = key;
    if (!app.office || session == null || app.offline) return;
    fetchReport(session.token)
        .then((report) {
          if (mounted && report != null && key == _reportKey) {
            setState(() => _report = report);
          }
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    _loadReport(app);
    final data = app.data;
    final session = app.session;
    if (data == null || session == null) {
      return const ScreenPage(
        children: [
          Empty(
            'Connecting to your workspace',
            'Start the demo API, then pull down to try again.',
            icon: Icons.wifi,
          ),
        ],
      );
    }
    final field = app.field;
    final userId = session.user.id;
    final shift = data.activeShift(userId);
    final orders = data.orders
        .where((o) => o.date == today() && (!field || o.driverId == userId))
        .toList();
    final completed = orders.where((o) => o.status == 'completed').length;
    final next = orders
        .where(
          (o) =>
              const ['scheduled', 'in_progress', 'blocked'].contains(o.status),
        )
        .take(2)
        .toList();
    final report = _report;
    final moved = data.orders
        .where((o) => o.driverId == userId)
        .fold<double>(0, (n, o) => n + (o.weightTons ?? 0));
    final collected = data.payments.fold<int>(0, (n, p) => n + p.amountCents);
    return ScreenPage(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt(longToday().toUpperCase(), muted: true, size: 12, spacing: 1),
            const Gap(8),
            Text.rich(
              TextSpan(
                text: 'Hello, ${session.user.firstName}',
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  color: C.ink,
                ),
                children: const [
                  TextSpan(
                    text: '.',
                    style: TextStyle(color: C.muted),
                  ),
                ],
              ),
            ),
            const Gap(7),
            Txt(
              field
                  ? 'Try a driver journey with synthetic data.'
                  : 'Try an office journey with synthetic data.',
              muted: true,
            ),
          ],
        ),
        AppCard(
          color: C.ink,
          borderColor: C.ink,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Pill(
                        field
                            ? shift != null
                                  ? shift.onBreak
                                        ? 'On break'
                                        : 'Shift active'
                                  : 'Ready when you are'
                            : 'Operations overview',
                      ),
                      const Gap(16),
                      Txt(
                        field
                            ? 'Explore a\nsample route.'
                            : 'Explore a\nsample order.',
                        color: C.white,
                        size: 25,
                        weight: FontWeight.w600,
                        spacing: -0.8,
                      ),
                    ],
                  ),
                ),
                const TruckArt(),
              ],
            ),
            const Gap(18),
            AppButton(
              field
                  ? shift != null
                        ? 'Manage my shift'
                        : 'Start my day'
                  : 'Create an order',
              icon: field ? Icons.wb_sunny_outlined : Icons.add,
              variant: ButtonVariant.secondary,
              color: C.lime,
              onPress: () => openScreen(context, field ? 'Shift' : 'NewOrder'),
            ),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Metric(
                '$completed/${orders.length}',
                'Stops complete',
                Icons.check_circle_outline,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Metric(
                '${field ? orders.where((o) => o.status != 'completed').length : data.orders.where((o) => o.status == 'unassigned').length}',
                field ? 'Stops remaining' : 'Need assignment',
                Icons.navigation_outlined,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Metric(
                field ? '${moved.toStringAsFixed(1)}t' : money(collected),
                field ? 'Material moved' : 'Collected',
                field ? Icons.inventory_2_outlined : Icons.attach_money,
              ),
            ),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Heading(
              field ? 'On your route' : 'Keep things moving',
              action: field ? 'Schedule' : 'Dispatch',
              onPress: () => openTab(context, field ? 'Schedule' : 'Dispatch'),
            ),
            const Gap(12),
            ...spaced([
              if (next.isNotEmpty)
                for (var i = 0; i < next.length; i++)
                  OrderCard(next[i], index: i)
              else
                Empty(
                  orders.isNotEmpty
                      ? 'All clear for today'
                      : 'No stops assigned',
                  field
                      ? 'Dispatch can add jobs to your route. Use the office '
                            'workspace to assign them.'
                      : 'Create an order to plan the next stop.',
                  icon: Icons.check_circle_outline,
                ),
            ], 12),
          ],
        ),
        if (app.office && report != null)
          AppCard(
            gap: 10,
            children: [
              const Row(
                children: [
                  Expanded(child: Txt('Open account balance', muted: true)),
                  Icon(Icons.bar_chart, color: C.muted, size: 20),
                ],
              ),
              Txt(
                money((report['outstandingCents'] as num? ?? 0).toInt()),
                size: 28,
                weight: FontWeight.w700,
              ),
              Txt(
                '${money((report['revenueCents'] as num? ?? 0).toInt())} '
                'collected across the demo workspace',
                muted: true,
                size: 12,
              ),
            ],
          ),
        AppCard(
          children: [
            const Heading('Your shortcuts'),
            MenuItem(
              app.office ? 'Customers & sites' : 'Truck & inspection',
              subtitle: app.office
                  ? 'Contacts, site notes, and service history'
                  : 'A six-point check before every shift',
              icon: app.office
                  ? Icons.people_outline
                  : Icons.local_shipping_outlined,
              onPress: () =>
                  openScreen(context, app.office ? 'Customers' : 'Inspection'),
            ),
            MenuItem(
              'Team huddle',
              subtitle: 'Keep the field and office connected',
              icon: Icons.chat_bubble_outline,
              onPress: () => openTab(context, 'Comms'),
            ),
            if (app.office)
              MenuItem(
                'Invoices & payments',
                subtitle:
                    '${data.invoices.where((i) => i.status == 'open').length} '
                    'open · ${data.pendingJobs} jobs in the billing queue',
                icon: Icons.description_outlined,
                onPress: () => openScreen(context, 'Invoices'),
              ),
          ],
        ),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.eco_outlined, size: 13, color: C.muted),
            SizedBox(width: 6),
            Txt(
              'Built for the people who keep the world moving.',
              muted: true,
              size: 11,
            ),
          ],
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.value, this.title, this.icon);
  final String value;
  final String title;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 116),
    child: AppCard(
      padding: const EdgeInsets.all(12),
      gap: 9,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: C.muted, size: 17),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Txt(value, size: 24, weight: FontWeight.w700, spacing: -0.8),
        ),
        Txt(title, muted: true, size: 10),
      ],
    ),
  );
}
