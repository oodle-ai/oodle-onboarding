import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oodle_flutter/oodle_flutter.dart'
    show OodlePrivacy, PrivacyLevel;
import 'package:url_launcher/url_launcher.dart';

import '../model.dart';
import '../navigation.dart';
import '../sample_photo.dart';
import '../state.dart';
import '../telemetry/telemetry.dart';
import '../ui.dart';

class _PhotoError implements Exception {
  _PhotoError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `2.0` → `2`, `2.4` → `2.4`.
String _number(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

/// Decoded evidence photos by photo ID. A rebuild must not decode the
/// same image again.
final Map<String, Uint8List> _photoBytes = {};

Uint8List _bytesOf(Photo photo) => _photoBytes[photo.id] ??= base64Decode(
  photo.uri.substring(photo.uri.indexOf(',') + 1),
);

class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key});

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  bool _initialized = false;
  String _asset = '';
  String _kind = 'site';
  String _weight = '';
  String _dumpSite = dumpSites.first;
  String _note = '';
  String _signature = '';
  String _issue = '';

  Future<void> _upload(Order order, String base64) async {
    final app = AppState.read(context);
    final kind = _kind;
    telemetry.action('Photo upload size observed', {
      'bytes': (base64.length * 0.75).floor(),
      'photo_kind': kind,
    });
    final result = await app.run({
      'type': 'order.photo',
      'orderId': order.id,
      'kind': kind,
      'base64': base64,
    });
    if (!result.queued) {
      telemetry.action('Photo upload complete', {'photo_kind': kind});
      app.notify('Evidence photo uploaded.', ToastTone.success);
    }
  }

  Future<void> _pick(Order order, bool camera) async {
    final app = AppState.read(context);
    telemetry.action(camera ? 'Take photo' : 'Open photo library');
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 45,
        maxWidth: 1600,
      );
    } on PlatformException {
      app.notify(
        'Photo access is off. Use the sample evidence or enable access in '
        'device settings.',
      );
      return;
    }
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw _PhotoError('The image has no data. Select another JPEG photo.');
    }
    await _upload(order, base64Encode(bytes));
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    final order = data?.order(routeArgument(context));
    final customer = order == null ? null : data!.customer(order.customerId);
    if (data == null || order == null || customer == null) {
      return const ScreenPage(
        children: [
          Empty(
            'Order unavailable',
            'Refresh the workspace to load this order.',
          ),
        ],
      );
    }
    if (!_initialized) {
      _initialized = true;
      _asset = order.assetId ?? '';
      _kind = requiredPhotos(order.type).first;
    }
    final active = order.status == 'in_progress';
    final needed = requiredPhotos(order.type);
    final invoice = data.invoiceFor(order.id);
    final run = app.run;

    return ScreenPage(
      children: [
        Row(
          children: [
            Expanded(
              child: Txt(
                order.id,
                muted: true,
                weight: FontWeight.w700,
                spacing: 1,
              ),
            ),
            StatusBadge(order.status),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Txt(
              customer.name,
              size: 29,
              weight: FontWeight.w700,
              spacing: -0.8,
            ),
            const Gap(8),
            Txt(customer.address, muted: true, height: 1.5),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Pill('${order.size} container'),
            Pill(label(order.type), tone: Tone.blue),
            Pill(order.date, tone: Tone.gray),
          ],
        ),
        AppCard(
          gap: 13,
          children: [
            const Row(
              children: [
                Expanded(child: Txt('Site briefing', weight: FontWeight.w700)),
                Icon(Icons.place_outlined, color: C.ink, size: 20),
              ],
            ),
            Txt(
              order.notes.isNotEmpty
                  ? order.notes
                  : customer.notes.isNotEmpty
                  ? customer.notes
                  : 'No special instructions for this site.',
              height: 1.5,
            ),
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    'Directions',
                    icon: Icons.navigation_outlined,
                    variant: ButtonVariant.secondary,
                    small: true,
                    onPress: () async {
                      telemetry.action('Show site location in maps');
                      await launchUrl(
                        Uri.parse(
                          'https://www.google.com/maps/search/?api=1&query='
                          '${customer.lat},${customer.lng}',
                        ),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                  ),
                ),
                const SizedBox(width: 10),
                AppButton(
                  'Site details',
                  variant: ButtonVariant.ghost,
                  small: true,
                  onPress: () => openScreen(context, 'Customer', customer.id),
                ),
              ],
            ),
          ],
        ),
        if (app.queue.any((q) => q.orderId == order.id))
          AppCard(
            color: const Color(0xfffff4dd),
            children: [
              const Txt(
                'Some actions are waiting to sync. This screen shows the last '
                'confirmed server state.',
              ),
              AppButton(
                'Review pending actions',
                small: true,
                variant: ButtonVariant.ghost,
                onPress: () => openScreen(context, 'Queue'),
              ),
            ],
          ),
        if (order.status == 'scheduled')
          AppCard(
            gap: 14,
            children: [
              const Heading(
                'Ready for this stop?',
                subtitle:
                    'Complete your vehicle inspection and clock in before you '
                    'start.',
              ),
              AppButton(
                'Start job',
                icon: Icons.play_arrow,
                onPress: () async {
                  final result = await run({
                    'type': 'order.start',
                    'orderId': order.id,
                  });
                  if (!result.queued) {
                    app.notify(
                      'Job started. Confirm the container next.',
                      ToastTone.success,
                    );
                  }
                },
              ),
              AppButton(
                'Open my shift',
                variant: ButtonVariant.ghost,
                small: true,
                onPress: () => openScreen(context, 'Shift'),
              ),
            ],
          ),
        if (order.status == 'unassigned')
          AppButton(
            'Assign in dispatch',
            icon: Icons.navigation_outlined,
            onPress: () => openTab(context, 'Dispatch'),
          ),
        if (active || order.status == 'completed') ...[
          AppCard(
            gap: 15,
            children: [
              _Step(
                index: 1,
                title: 'Confirm the container',
                complete: order.containerConfirmed,
              ),
              const Txt(
                'Check the container ID and size at the site.',
                muted: true,
              ),
              if (active) ...[
                Choices(
                  values: [
                    for (final a in data.assets)
                      if (a.size == order.size && a.status != 'maintenance')
                        a.id,
                  ],
                  value: _asset,
                  onChanged: (v) => setState(() => _asset = v),
                ),
                AppButton(
                  order.containerConfirmed
                      ? 'Update container'
                      : 'Confirm container',
                  variant: ButtonVariant.secondary,
                  disabled: _asset.isEmpty,
                  onPress: () => run({
                    'type': 'order.confirm_container',
                    'orderId': order.id,
                    'assetId': _asset,
                  }),
                ),
              ],
              if (order.containerConfirmed)
                Txt('${order.assetId} · Confirmed', weight: FontWeight.w600),
            ],
          ),
          AppCard(
            gap: 15,
            children: [
              _Step(
                index: 2,
                title: 'Add proof of service',
                complete: needed.every(
                  (k) => order.photos.any((p) => p.kind == k),
                ),
              ),
              Txt(
                'Required: ${needed.map(label).join(' + ')}. JPEG only, up to '
                '2 MiB each.',
                muted: true,
              ),
              if (active) ...[
                Choices(
                  values: {...needed, 'site', 'ticket'}.toList(),
                  value: _kind,
                  onChanged: (v) => setState(() => _kind = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        'Take photo',
                        icon: Icons.photo_camera_outlined,
                        variant: ButtonVariant.secondary,
                        small: true,
                        onPress: () => _pick(order, true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppButton(
                        'Photo library',
                        icon: Icons.image_outlined,
                        variant: ButtonVariant.secondary,
                        small: true,
                        onPress: () => _pick(order, false),
                      ),
                    ),
                  ],
                ),
                AppButton(
                  'Use sample ${label(_kind).toLowerCase()} photo',
                  variant: ButtonVariant.ghost,
                  small: true,
                  onPress: () => _upload(order, samplePhoto),
                ),
              ],
              for (final photo in order.photos)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      image: true,
                      label: '${label(photo.kind)} evidence',
                      excludeSemantics: true,
                      // The evidence can show people or addresses. Hide it
                      // in the Oodle replay. Sentry masks all images.
                      child: OodlePrivacy(
                        level: PrivacyLevel.hidden,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            height: 175,
                            color: C.pale,
                            child: Image.memory(
                              _bytesOf(photo),
                              fit: BoxFit.cover,
                              width: double.infinity,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Gap(10),
                    Row(
                      children: [
                        Pill(label(photo.kind)),
                        const Spacer(),
                        Txt(
                          photo.verified
                              ? 'Verified by office'
                              : 'Awaiting review',
                          muted: true,
                          size: 12,
                        ),
                      ],
                    ),
                    if (app.office && !photo.verified) ...[
                      const Gap(10),
                      AppButton(
                        'Verify photo',
                        variant: ButtonVariant.secondary,
                        small: true,
                        onPress: () => run({
                          'type': 'photo.verify',
                          'orderId': order.id,
                          'photoId': photo.id,
                        }),
                      ),
                    ],
                  ],
                ),
            ],
          ),
          if (order.type != 'delivery')
            AppCard(
              gap: 15,
              children: [
                _Step(
                  index: 3,
                  title: 'Record disposal',
                  complete: order.weightTons != null,
                ),
                if (order.weightTons != null)
                  Txt(
                    '${_number(order.weightTons!)} tons · '
                    '${order.dumpSite ?? ''}',
                  ),
                if (active) ...[
                  Field(
                    'Net weight in tons',
                    value: _weight,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    placeholder: 'e.g. 2.4',
                    onChanged: (v) => setState(() => _weight = v),
                  ),
                  Choices(
                    values: dumpSites,
                    value: _dumpSite,
                    onChanged: (v) => setState(() => _dumpSite = v),
                  ),
                  AppButton(
                    'Save disposal ticket',
                    icon: Icons.archive_outlined,
                    variant: ButtonVariant.secondary,
                    onPress: () => run({
                      'type': 'order.dump',
                      'orderId': order.id,
                      'weightTons': double.tryParse(_weight.trim()) ?? 0,
                      'dumpSite': _dumpSite,
                    }),
                  ),
                ],
              ],
            ),
          if (active)
            AppCard(
              gap: 15,
              children: [
                _Step(
                  index: order.type == 'delivery' ? 3 : 4,
                  title: 'Complete the job',
                  complete: false,
                ),
                Field(
                  'Completion note',
                  value: _note,
                  placeholder: 'Access, placement, or site conditions',
                  multiline: true,
                  onChanged: (v) => setState(() => _note = v),
                ),
                Field(
                  'Received by · optional',
                  value: _signature,
                  placeholder: 'Demo recipient name',
                  onChanged: (v) => setState(() => _signature = v),
                ),
                AppButton(
                  'Complete job',
                  icon: Icons.check_circle_outline,
                  onPress: () async {
                    final result = await run({
                      'type': 'order.complete',
                      'orderId': order.id,
                      'note': _note,
                      'signature': _signature,
                    });
                    if (!result.queued) {
                      await HapticFeedback.mediumImpact();
                      app.notify(
                        'Job complete. The billing worker will prepare the '
                        'invoice.',
                        ToastTone.success,
                      );
                    }
                  },
                ),
              ],
            ),
        ],
        if (order.status == 'completed')
          AppCard(
            color: const Color(0xffe7f0db),
            gap: 12,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: Icon(Icons.check_circle_outline, size: 30, color: C.ink),
              ),
              Heading(
                'A job well done.',
                subtitle: 'Completed ${dateTimeOf(order.completedAt)}',
              ),
              Txt(
                (order.completionNote ?? '').isNotEmpty
                    ? order.completionNote!
                    : 'All required evidence has been saved.',
              ),
              if (app.office)
                AppButton(
                  invoice != null
                      ? 'View invoice · ${money(invoice.amountCents)}'
                      : 'Open billing queue',
                  variant: ButtonVariant.secondary,
                  onPress: () => openScreen(context, 'Invoices'),
                ),
              AppButton(
                'Back to schedule',
                variant: ButtonVariant.ghost,
                onPress: () => openTab(context, 'Schedule'),
              ),
            ],
          ),
        if (order.status == 'scheduled' || order.status == 'in_progress')
          AppCard(
            gap: 13,
            children: [
              const Heading(
                'Something in the way?',
                subtitle:
                    'Report a blocked site, access issue, or equipment '
                    'problem.',
              ),
              Field(
                'Issue details',
                value: _issue,
                placeholder: 'Tell dispatch what happened',
                multiline: true,
                onChanged: (v) => setState(() => _issue = v),
              ),
              AppButton(
                'Report an issue',
                variant: ButtonVariant.danger,
                icon: Icons.warning_amber_rounded,
                disabled: _issue.trim().isEmpty,
                onPress: () => run({
                  'type': 'order.block',
                  'orderId': order.id,
                  'reason': _issue,
                }),
              ),
            ],
          ),
        if (order.status == 'blocked')
          AppCard(
            gap: 15,
            children: [
              Heading('Waiting for dispatch', subtitle: order.completionNote),
              if (app.office)
                AppButton(
                  'Resolve and return to schedule',
                  onPress: () =>
                      run({'type': 'order.resume', 'orderId': order.id}),
                ),
            ],
          ),
      ],
    );
  }
}

/// A numbered step of the job. A complete step shows a check mark.
class _Step extends StatelessWidget {
  const _Step({
    required this.index,
    required this.title,
    required this.complete,
  });

  final int index;
  final String title;
  final bool complete;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: complete ? C.lime : C.pale,
          shape: BoxShape.circle,
        ),
        child: complete
            ? const Icon(Icons.check, size: 17, color: C.ink)
            : Txt('$index', weight: FontWeight.w700),
      ),
      const SizedBox(width: 12),
      Expanded(child: Txt(title, size: 17, weight: FontWeight.w700)),
    ],
  );
}

class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key});

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  bool _initialized = false;
  String _customerId = 'c1';
  String _type = 'delivery';
  String _size = '20 yd';
  String _date = today();
  String _priority = 'normal';
  String _notes = '';
  String _price = '425';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _customerId = routeArgument(context) ?? 'c1';
  }

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    if (data == null) return const SizedBox.shrink();
    return ScreenPage(
      children: [
        const Heading(
          'Make room for the next job.',
          subtitle: 'Create an order, then assign it to a route.',
        ),
        AppCard(
          gap: 19,
          children: [
            const Txt('Customer & site', weight: FontWeight.w700),
            Choices(
              values: [for (final c in data.customers) c.id],
              labels: {for (final c in data.customers) c.id: c.name},
              value: _customerId,
              onChanged: (v) => setState(() => _customerId = v),
            ),
            Txt(data.customer(_customerId)?.address ?? '', muted: true),
          ],
        ),
        AppCard(
          gap: 18,
          children: [
            const Txt('Service details', weight: FontWeight.w700),
            Choices(
              values: const ['delivery', 'pickup', 'swap', 'live_load'],
              value: _type,
              onChanged: (v) => setState(() => _type = v),
            ),
            Choices(
              values: const ['10 yd', '20 yd', '30 yd', '40 yd'],
              value: _size,
              onChanged: (v) => setState(() => _size = v),
            ),
            Field(
              'Service date · YYYY-MM-DD',
              value: _date,
              onChanged: (v) => setState(() => _date = v),
            ),
            Field(
              'Service price · USD',
              value: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (v) => setState(() => _price = v),
            ),
            Choices(
              values: const ['normal', 'urgent'],
              value: _priority,
              onChanged: (v) => setState(() => _priority = v),
            ),
            Field(
              'Site instructions',
              value: _notes,
              multiline: true,
              placeholder: 'Where should the driver place the container?',
              onChanged: (v) => setState(() => _notes = v),
            ),
          ],
        ),
        AppButton(
          'Create order',
          icon: Icons.add,
          onPress: () async {
            final navigator = Navigator.of(context);
            final result = await app.run({
              'type': 'order.create',
              'customerId': _customerId,
              'orderType': _type,
              'size': _size,
              'date': _date,
              'priceCents': ((double.tryParse(_price.trim()) ?? 0) * 100)
                  .round(),
              'notes': _notes,
              'priority': _priority,
            });
            final id = result.entityId;
            if (id != null) {
              app.notify('$id is ready for dispatch.', ToastTone.success);
              navigator.pushReplacementNamed('Order', arguments: id);
            } else {
              navigator.pop();
            }
          },
        ),
      ],
    );
  }
}
