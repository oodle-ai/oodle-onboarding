import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../illustrations.dart';
import '../model.dart';
import '../navigation.dart';
import '../state.dart';
import '../telemetry/telemetry.dart';
import '../ui.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  String _date = today();
  String _filter = 'all';

  Future<void> _centerOnLocation() async {
    final app = AppState.read(context);
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      app.notify(
        'Location access is off. You can still open each site in maps.',
      );
      return;
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
      ),
    );
    telemetry.action('Center map');
    await launchUrl(
      Uri.parse(
        'https://www.google.com/maps/search/?api=1&query='
        '${position.latitude},${position.longitude}',
      ),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final userId = app.session?.user.id;
    final orders = (app.data?.orders ?? const <Order>[])
        .where(
          (o) =>
              o.date == _date &&
              (app.workspace == 'office' || o.driverId == userId) &&
              (_filter == 'all' ||
                  (_filter == 'remaining'
                      ? o.status != 'completed'
                      : o.status == _filter)),
        )
        .toList();
    return ScreenPage(
      children: [
        const Heading(
          'Your schedule',
          subtitle: 'One stop at a time. Every detail in reach.',
        ),
        Field(
          'Service date · YYYY-MM-DD',
          value: _date,
          onChanged: (v) => setState(() => _date = v),
        ),
        AppCard(
          padding: const EdgeInsets.all(12),
          children: [
            const RouteArt(),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt(
                    '${orders.length} stops on the board',
                    weight: FontWeight.w700,
                  ),
                  const Gap(4),
                  const Txt(
                    'Illustrated route · open a stop for directions',
                    muted: true,
                    size: 11,
                  ),
                ],
              ),
            ),
            AppButton(
              'Center on my location',
              variant: ButtonVariant.ghost,
              small: true,
              icon: Icons.my_location,
              onPress: _centerOnLocation,
            ),
          ],
        ),
        Choices(
          values: const ['all', 'remaining', 'completed'],
          value: _filter,
          onChanged: (v) => setState(() => _filter = v),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: spaced([
            if (orders.isNotEmpty)
              for (var i = 0; i < orders.length; i++)
                OrderCard(orders[i], index: i)
            else
              const Empty(
                'No stops in this view',
                'Try another date or filter.',
              ),
          ], 12),
        ),
      ],
    );
  }
}

class DispatchScreen extends StatefulWidget {
  const DispatchScreen({super.key});

  @override
  State<DispatchScreen> createState() => _DispatchScreenState();
}

class _DispatchScreenState extends State<DispatchScreen> {
  String _selected = '';
  String _position = 'end';

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    if (data == null) return const SizedBox.shrink();
    final open = data.orders
        .where((o) => o.status == 'unassigned' || o.status == 'scheduled')
        .map((o) => o.id)
        .toList();
    final blocked = data.orders.where((o) => o.status == 'blocked').toList();
    return ScreenPage(
      children: [
        const Heading(
          'Dispatch board',
          subtitle: 'The right job. The right truck. A clear plan.',
        ),
        AppButton(
          'New order',
          icon: Icons.add,
          onPress: () => openScreen(context, 'NewOrder'),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading(
              'Needs a route',
              subtitle: 'Choose an order, then place it on a route.',
            ),
            const Gap(12),
            Choices(
              values: open,
              value: _selected,
              onChanged: (v) => setState(() => _selected = v),
            ),
            if (open.isEmpty)
              const Empty(
                'All jobs are moving',
                'New orders will appear here.',
              ),
            const Gap(12),
            Choices(
              values: const ['end', 'first'],
              value: _position,
              labels: const {'end': 'At end of route', 'first': 'First stop'},
              onChanged: (v) => setState(() => _position = v),
            ),
          ],
        ),
        for (final route in data.routes)
          AppCard(
            gap: 15,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Txt(route.name, weight: FontWeight.w700, size: 19),
                        const Gap(5),
                        Txt(
                          '${data.user(route.driverId)?.name ?? ''} · '
                          '${data.vehicle(route.vehicleId)?.name ?? ''}',
                          muted: true,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: hexColor(route.color),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
              for (final (i, id) in route.orderIds.indexed)
                if (data.order(id) case final order?)
                  OrderCard(order, index: i),
              AppButton(
                _selected.isNotEmpty
                    ? 'Assign $_selected'
                    : 'Select an order above',
                disabled: _selected.isEmpty,
                variant: ButtonVariant.secondary,
                icon: Icons.subdirectory_arrow_right,
                onPress: () async {
                  await AppState.read(context).run({
                    'type': 'order.assign',
                    'orderId': _selected,
                    'routeId': route.id,
                    if (_position == 'first') 'position': 0,
                  });
                  if (!context.mounted) return;
                  AppState.read(context)
                      .notify('Route assignment saved.', ToastTone.success);
                  setState(() => _selected = '');
                },
              ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Needs attention'),
            const Gap(12),
            if (blocked.isEmpty)
              const Txt('No blocked jobs. The routes are clear.', muted: true)
            else
              ...spaced([for (final o in blocked) OrderCard(o)], 12),
          ],
        ),
      ],
    );
  }
}
