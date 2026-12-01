import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../model.dart';
import '../navigation.dart';
import '../state.dart';
import '../telemetry/telemetry.dart';
import '../ui.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final user = app.session?.user;
    return ScreenPage(
      children: [
        const Heading('Everything in its place.'),
        AppCard(
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.lime,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Txt(
                    user?.initials ?? '',
                    weight: FontWeight.w800,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Txt(user?.name ?? '', weight: FontWeight.w700, size: 18),
                      const Gap(5),
                      Txt(
                        '${label(user?.role ?? '')} · Demo profile',
                        muted: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Gap(14),
            MenuItem(
              'Search',
              subtitle: 'Find orders, customers, and sites',
              icon: Icons.search,
              onPress: () => openScreen(context, 'Search'),
            ),
            MenuItem(
              'Customers & sites',
              subtitle: 'Contact details and service history',
              icon: Icons.people_outline,
              onPress: () => openScreen(context, 'Customers'),
            ),
            if (app.office)
              MenuItem(
                'Invoices & payments',
                subtitle: 'Billing and simulated payment records',
                icon: Icons.credit_card,
                onPress: () => openScreen(context, 'Invoices'),
              ),
            MenuItem(
              'Fleet & shop',
              subtitle: 'Trucks, containers, and maintenance',
              icon: Icons.local_shipping_outlined,
              onPress: () => openScreen(context, 'Fleet'),
            ),
            MenuItem(
              'Time & shifts',
              subtitle: 'Inspection, clock-in, breaks, and end of day',
              icon: Icons.schedule,
              onPress: () => openScreen(context, 'Shift'),
            ),
            MenuItem(
              'Notification inbox',
              subtitle: 'Updates from the field and office',
              icon: Icons.notifications_none,
              onPress: () => openScreen(context, 'Notifications'),
            ),
          ],
        ),
        AppCard(
          children: [
            MenuItem(
              'Pending actions',
              subtitle: '${app.queue.length} actions stored on this device',
              icon: Icons.sync,
              onPress: () => openScreen(context, 'Queue'),
            ),
            MenuItem(
              'Demo & observability',
              subtitle: 'Connection, consent, RUM, and session replay',
              icon: Icons.monitor_heart_outlined,
              onPress: () => openScreen(context, 'Diagnostics'),
            ),
          ],
        ),
        AppButton(
          'Switch profile / sign out',
          variant: ButtonVariant.ghost,
          icon: Icons.logout,
          onPress: () => AppState.read(context).logout(),
        ),
        const Txt(
          'Fieldwork One · Flutter sample · v1.0.0\n'
          'All customers, orders, and payments are fictional.',
          muted: true,
          size: 11,
          align: TextAlign.center,
          height: 1.6,
        ),
      ],
    );
  }
}

class QueueScreen extends StatefulWidget {
  const QueueScreen({super.key});

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  String _confirm = '';

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    return ScreenPage(
      children: [
        const Heading(
          'Work that waits for signal.',
          subtitle:
              'Actions are saved in order. The server validates each action '
              'when the connection returns.',
        ),
        AppCard(
          children: [
            Toggle(
              'Simulate offline mode',
              value: app.offline,
              onChanged: app.setOffline,
            ),
            const Gap(10),
            const Txt(
              'The app shows the last server state until actions sync. A '
              'rejected action pauses the queue so you can review it.',
              muted: true,
              height: 1.5,
            ),
          ],
        ),
        AppButton(
          'Sync pending actions',
          disabled: app.offline || app.queue.isEmpty,
          icon: Icons.sync,
          onPress: () => AppState.read(context).flush(),
        ),
        for (final q in app.queue)
          AppCard(
            gap: 12,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Txt(
                      label(q.type.replaceAll('.', ' ')),
                      weight: FontWeight.w700,
                    ),
                  ),
                  Pill(
                    q.error != null ? 'Needs review' : 'Pending',
                    tone: q.error != null ? Tone.red : Tone.amber,
                  ),
                ],
              ),
              Txt(dateTimeOf(q.createdAt), muted: true),
              if (q.orderId != null) Txt(q.orderId!),
              if (q.error != null) Txt(q.error!, color: C.red),
              AppButton(
                _confirm == q.requestId
                    ? 'Confirm discard action'
                    : 'Discard this action',
                variant: ButtonVariant.danger,
                small: true,
                onPress: () async {
                  if (_confirm == q.requestId) {
                    await AppState.read(context).discard(q.requestId);
                    if (mounted) setState(() => _confirm = '');
                  } else {
                    setState(() => _confirm = q.requestId);
                  }
                },
              ),
            ],
          ),
        if (app.queue.isEmpty)
          const Empty(
            'Everything is up to date',
            'Actions saved while offline will appear here.',
            icon: Icons.check_circle_outline,
          ),
      ],
    );
  }
}

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  String _sessionIds = '';
  String _probe = '';

  Future<void> _runProbe(String scenario) async {
    final session = AppState.read(context).session;
    if (session == null) return;
    final watch = Stopwatch()..start();
    try {
      await trpcQuery('diagnostics.probe', session.token, {
        'scenario': scenario,
      });
      if (mounted) {
        setState(
          () => _probe =
              '${label(scenario)} request completed in '
              '${watch.elapsedMilliseconds} ms.',
        );
      }
    } on ApiException catch (e, stack) {
      telemetry.error(e, stack, {'demo.scenario': scenario});
      if (mounted) setState(() => _probe = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    return ScreenPage(
      children: [
        const Heading(
          'See the whole journey.',
          subtitle:
              'Use these controls to create a small, repeatable observability '
              'demo.',
        ),
        AppCard(
          gap: 13,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.monitor_heart_outlined,
                  color: C.ink,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(child: Txt(telemetryName, weight: FontWeight.w700)),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xffe6eef9),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Txt(
                app.telemetryStatus,
                color: C.blue,
                weight: FontWeight.w700,
                size: 11,
                height: 1.4,
              ),
            ),
            const Txt(
              'Screen views, interactions, requests, errors, and workflow '
              'operations are instrumented. Native replay requires an '
              'installed build with credentials.',
              muted: true,
              height: 1.5,
            ),
            Toggle(
              'Allow telemetry collection',
              value: app.consent,
              onChanged: (v) {
                final state = AppState.read(context);
                state
                    .setConsent(v)
                    .catchError(
                      (Object e) => state.notify('$e', ToastTone.error),
                    );
              },
            ),
            Toggle(
              'Record session replay',
              value: app.replay && app.consent,
              onChanged: (v) {
                final state = AppState.read(context);
                if (!state.consent && v) {
                  state.notify('Enable telemetry consent first.');
                  return;
                }
                state
                    .setReplay(v)
                    .catchError(
                      (Object e) => state.notify('$e', ToastTone.error),
                    );
              },
            ),
            const Txt(
              'Inputs and evidence images are masked in native replay. '
              'Collection stays disabled until the build contains telemetry '
              'credentials.',
              muted: true,
              size: 12,
              height: 1.5,
            ),
            AppButton(
              'Get current session IDs',
              variant: ButtonVariant.secondary,
              small: true,
              onPress: () async {
                final ids = await telemetry.sessionIds();
                if (!mounted) return;
                setState(
                  () => _sessionIds = ids.isEmpty
                      ? 'No RUM session. Configure credentials and allow '
                            'collection.'
                      : ids.join('\n'),
                );
              },
            ),
            if (_sessionIds.isNotEmpty)
              SelectableText(
                _sessionIds,
                style: const TextStyle(fontSize: 12, color: C.ink, height: 1.5),
              ),
          ],
        ),
        AppCard(
          gap: 14,
          children: [
            const Heading(
              'Request scenarios',
              subtitle:
                  'Slow and failed requests require ENABLE_DEMO_SCENARIOS=true '
                  'on the API.',
            ),
            for (final scenario in const ['healthy', 'slow', 'error'])
              AppButton(
                '${label(scenario)} API request',
                icon: scenario == 'error'
                    ? Icons.error_outline
                    : Icons.bolt_outlined,
                variant: ButtonVariant.secondary,
                onPress: () => _runProbe(scenario),
              ),
            AppButton(
              'Capture a handled Dart error',
              variant: ButtonVariant.ghost,
              small: true,
              onPress: () {
                telemetry.error(
                  StateError('Demo: photo processing failed'),
                  StackTrace.current,
                  {'demo.scenario': 'handled_error'},
                );
                AppState.read(
                  context,
                ).notify('Handled error submitted when telemetry is enabled.');
              },
            ),
            AppButton(
              'Throw an unhandled Dart error',
              variant: ButtonVariant.ghost,
              small: true,
              onPress: () {
                // The SDK zone and platform error handlers record this error.
                // The app continues to run.
                unawaited(
                  Future<void>.delayed(
                    Duration.zero,
                    () => throw StateError(
                      'Demo: unhandled route optimizer failure',
                    ),
                  ),
                );
                AppState.read(context).notify(
                  'Unhandled error thrown. Both SDKs record it when telemetry '
                  'is enabled.',
                );
              },
            ),
            if (_probe.isNotEmpty) Txt(_probe, height: 1.5),
          ],
        ),
        AppCard(
          gap: 12,
          children: [
            const Heading('Connection'),
            Pill(
              label(app.sync.name),
              tone: app.sync == SyncState.online ? Tone.green : Tone.amber,
            ),
            Txt(apiUrl, muted: true, size: 12),
            Toggle(
              'Simulate offline mode',
              value: app.offline,
              onChanged: app.setOffline,
            ),
            const Txt(
              'This switch stops workspace synchronization. It does not '
              'disable your device network or the telemetry SDKs.',
              muted: true,
              size: 12,
            ),
          ],
        ),
      ],
    );
  }
}

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final userId = app.session?.user.id;
    return ScreenPage(
      children: [
        const Heading(
          'Stay in the loop.',
          subtitle: 'Route changes, messages, and updates from your crew.',
        ),
        const Txt(
          'Device notifications and push registration are not part of the '
          'Flutter sample. The in-app inbox works on every platform.',
          muted: true,
          height: 1.5,
        ),
        for (final n in app.data?.notifications ?? const <AppNotification>[])
          // A rounded box cannot have a border on one side only, so a
          // clipped strip marks the unread state.
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              children: [
                AppCard(
                  gap: 10,
                  children: [
                    Txt(n.title, weight: FontWeight.w700, size: 17),
                    Txt(n.body, muted: true, height: 1.5),
                    Txt(dateTimeOf(n.createdAt), muted: true, size: 11),
                    if (!n.readBy.contains(userId))
                      AppButton(
                        'Mark as read',
                        variant: ButtonVariant.ghost,
                        small: true,
                        onPress: () => AppState.read(context).run({
                          'type': 'notification.read',
                          'notificationId': n.id,
                        }),
                      ),
                  ],
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 3,
                  child: ColoredBox(
                    color: n.readBy.contains(userId) ? C.line : C.green,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
