import 'package:material_ui/material_ui.dart';

import '../model.dart';
import '../navigation.dart';
import '../state.dart';
import '../ui.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final data = AppState.of(context).data;
    final q = _query.toLowerCase();
    final customers =
        data?.customers
            .where(
              (c) => '${c.name} ${c.address} ${c.contact}'
                  .toLowerCase()
                  .contains(q),
            )
            .toList() ??
        const <Customer>[];
    return ScreenPage(
      children: [
        const Heading(
          'People behind the places.',
          subtitle: 'Customer details, site instructions, and service history.',
        ),
        Field(
          'Find a customer',
          placeholder: 'Name, contact, or address',
          value: _query,
          onChanged: (v) => setState(() => _query = v),
        ),
        for (final c in customers)
          AppCard(
            children: [
              MenuItem(
                c.name,
                subtitle: c.address,
                icon: Icons.place_outlined,
                onPress: () => openScreen(context, 'Customer', c.id),
              ),
              const Gap(14),
              Row(
                children: [
                  Expanded(child: Txt(c.contact, muted: true)),
                  Pill(
                    '${data!.orders.where((o) => o.customerId == c.id).length} orders',
                  ),
                ],
              ),
            ],
          ),
        if (customers.isEmpty)
          const Empty('No customers found', 'Try another name or address.'),
      ],
    );
  }
}

class CustomerScreen extends StatefulWidget {
  const CustomerScreen({super.key});

  @override
  State<CustomerScreen> createState() => _CustomerScreenState();
}

class _CustomerScreenState extends State<CustomerScreen> {
  String? _note;

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    final customer = data?.customer(routeArgument(context));
    if (data == null || customer == null) return const SizedBox.shrink();
    // Set the note one time, so a workspace refresh does not replace an edit.
    final note = _note ??= customer.notes;
    return ScreenPage(
      children: [
        Heading(customer.name, subtitle: customer.address),
        AppCard(
          gap: 14,
          children: [
            Row(
              children: [
                const Icon(Icons.person_outline, color: C.ink, size: 20),
                const SizedBox(width: 9),
                Expanded(child: Txt(customer.contact, weight: FontWeight.w700)),
              ],
            ),
            Txt(customer.email, muted: true),
            Txt('${customer.phone} · fictional contact', muted: true),
            Txt(customer.notes, height: 1.5),
          ],
        ),
        if (app.office) ...[
          AppButton(
            'Schedule service',
            icon: Icons.add,
            onPress: () => openScreen(context, 'NewOrder', customer.id),
          ),
          AppCard(
            gap: 13,
            children: [
              Field(
                'Site instructions',
                multiline: true,
                value: note,
                onChanged: (v) => setState(() => _note = v),
              ),
              AppButton(
                'Save site notes',
                variant: ButtonVariant.secondary,
                onPress: () async {
                  final state = AppState.read(context);
                  await state.run({
                    'type': 'customer.note',
                    'customerId': customer.id,
                    'note': _note ?? '',
                  });
                  state.notify('Site notes saved.', ToastTone.success);
                },
              ),
            ],
          ),
        ],
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Service history'),
            const Gap(12),
            ...spaced([
              for (final o in data.orders.where(
                (o) => o.customerId == customer.id,
              ))
                OrderCard(o),
            ], 12),
          ],
        ),
        if (app.office)
          AppCard(
            children: [
              const Heading('Account balance'),
              const Gap(12),
              Txt(
                money(
                  data.invoices
                      .where((i) => i.customerId == customer.id)
                      .fold(0, (n, i) => n + i.balanceCents),
                ),
                size: 30,
                weight: FontWeight.w700,
              ),
              AppButton(
                'Open invoices & payments',
                variant: ButtonVariant.ghost,
                onPress: () => openScreen(context, 'Invoices'),
              ),
            ],
          ),
      ],
    );
  }
}

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  String _filter = 'open';
  String _selected = '';
  String _amount = '';
  String _method = 'card_demo';

  @override
  Widget build(BuildContext context) {
    final data = AppState.of(context).data;
    if (data == null) return const SizedBox.shrink();
    final invoices = data.invoices
        .where((i) => _filter == 'all' || i.status == _filter)
        .toList();
    return ScreenPage(
      children: [
        const Heading(
          'Good work. Clear accounts.',
          subtitle:
              'Invoices are created by the worker after a job is complete.',
        ),
        AppCard(
          color: C.ink,
          borderColor: C.ink,
          gap: 8,
          children: [
            const Txt('Outstanding balance', color: Color(0xffbecfb9)),
            Txt(
              money(data.invoices.fold(0, (n, i) => n + i.balanceCents)),
              color: C.white,
              size: 36,
              weight: FontWeight.w700,
              spacing: -1,
            ),
            Txt(
              '${data.pendingJobs} billing jobs pending',
              color: C.lime,
              size: 12,
            ),
          ],
        ),
        Choices(
          values: const ['open', 'paid', 'all'],
          value: _filter,
          onChanged: (v) => setState(() => _filter = v),
        ),
        for (final invoice in invoices) _invoiceCard(context, data, invoice),
        if (invoices.isEmpty)
          const Empty(
            'No invoices in this view',
            'Complete a job, then refresh after the billing worker runs.',
            icon: Icons.description_outlined,
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Payment activity'),
            const Gap(12),
            if (data.payments.isEmpty)
              const Txt('Recorded demo payments will appear here.', muted: true)
            else
              ...spaced([
                for (final p in data.payments.reversed)
                  AppCard(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Txt(p.invoiceId, weight: FontWeight.w700),
                          ),
                          Txt(money(p.amountCents), weight: FontWeight.w700),
                        ],
                      ),
                      const Gap(8),
                      Txt(
                        '${label(p.method)} · ${dateTimeOf(p.createdAt)}',
                        muted: true,
                        size: 12,
                      ),
                    ],
                  ),
              ], 12),
          ],
        ),
      ],
    );
  }

  Widget _invoiceCard(BuildContext context, Snapshot data, Invoice invoice) {
    return AppCard(
      gap: 15,
      children: [
        Row(
          children: [
            Expanded(child: Txt(invoice.id, weight: FontWeight.w700)),
            Pill(
              label(invoice.status),
              tone: invoice.status == 'paid' ? Tone.green : Tone.amber,
            ),
          ],
        ),
        Txt(
          data.customer(invoice.customerId)?.name ?? '',
          size: 18,
          weight: FontWeight.w700,
        ),
        Row(
          children: [
            Expanded(child: Txt(invoice.orderId, muted: true)),
            Txt(money(invoice.amountCents), weight: FontWeight.w700, size: 21),
          ],
        ),
        Txt(
          'Paid ${money(invoice.paidCents)} · Balance '
          '${money(invoice.balanceCents)}',
          muted: true,
        ),
        if (invoice.status == 'open')
          if (_selected == invoice.id)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: spaced([
                Field(
                  'Payment amount · USD',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  value: _amount,
                  onChanged: (v) => setState(() => _amount = v),
                ),
                Choices(
                  values: const ['card_demo', 'cash_demo'],
                  value: _method,
                  labels: const {
                    'card_demo': 'Demo card',
                    'cash_demo': 'Demo cash',
                  },
                  onChanged: (v) => setState(() => _method = v),
                ),
                const Txt(
                  'This is a simulated payment. No card details are collected '
                  'and no money is transferred.',
                  muted: true,
                  size: 12,
                  height: 1.5,
                ),
                AppButton(
                  'Record demo payment',
                  icon: Icons.check,
                  onPress: () async {
                    final state = AppState.read(context);
                    final result = await state.run({
                      'type': 'payment.record',
                      'invoiceId': invoice.id,
                      'amountCents': ((double.tryParse(_amount) ?? 0) * 100)
                          .round(),
                      'method': _method,
                    });
                    if (!result.queued) {
                      state.notify('Demo payment recorded.', ToastTone.success);
                    }
                    if (mounted) setState(() => _selected = '');
                  },
                ),
                AppButton(
                  'Cancel payment',
                  variant: ButtonVariant.ghost,
                  small: true,
                  onPress: () => setState(() => _selected = ''),
                ),
              ], 14),
            )
          else
            AppButton(
              'Pay ${invoice.id}',
              variant: ButtonVariant.secondary,
              icon: Icons.credit_card,
              onPress: () => setState(() {
                _selected = invoice.id;
                _amount = (invoice.balanceCents / 100).toStringAsFixed(2);
              }),
            ),
      ],
    );
  }
}

class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key});

  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

class _FleetScreenState extends State<FleetScreen> {
  String _vehicle = 'truck-12';
  String _title = '';

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    if (data == null) return const SizedBox.shrink();
    return ScreenPage(
      children: [
        const Heading(
          'Ready for the road.',
          subtitle: 'Trucks, containers, and the work that keeps them moving.',
        ),
        for (final v in data.vehicles)
          AppCard(
            gap: 13,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.local_shipping_outlined,
                    size: 25,
                    color: C.ink,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Txt(v.name, size: 20, weight: FontWeight.w700),
                  ),
                  Pill(
                    label(v.status),
                    tone: v.status == 'ready' ? Tone.green : Tone.amber,
                  ),
                ],
              ),
              Txt('${v.plate} · ${v.capacity}', muted: true),
              AppButton(
                'Inspect ${v.name}',
                small: true,
                variant: ButtonVariant.secondary,
                onPress: () => openScreen(context, 'Inspection', v.id),
              ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Shop board'),
            const Gap(12),
            ...spaced([
              for (final t in data.tasks.where((t) => t.status == 'open'))
                AppCard(
                  gap: 12,
                  children: [
                    Pill(label(t.type), tone: Tone.amber),
                    Txt(t.title, weight: FontWeight.w700),
                    Txt(data.vehicle(t.vehicleId)?.name ?? '', muted: true),
                    if (app.office)
                      AppButton(
                        'Mark maintenance complete',
                        variant: ButtonVariant.secondary,
                        small: true,
                        onPress: () =>
                            AppState.read(context)
                                .run({'type': 'task.complete', 'taskId': t.id}),
                      ),
                  ],
                ),
            ], 12),
          ],
        ),
        if (app.office)
          AppCard(
            gap: 14,
            children: [
              const Heading('New maintenance task'),
              Choices(
                values: data.vehicles.map((v) => v.id).toList(),
                labels: {for (final v in data.vehicles) v.id: v.name},
                value: _vehicle,
                onChanged: (v) => setState(() => _vehicle = v),
              ),
              Field(
                'Work required',
                value: _title,
                placeholder: 'Describe the work',
                onChanged: (v) => setState(() => _title = v),
              ),
              AppButton(
                'Create shop task',
                disabled: _title.trim().isEmpty,
                variant: ButtonVariant.secondary,
                onPress: () async {
                  final state = AppState.read(context);
                  await state.run({
                    'type': 'maintenance.create',
                    'vehicleId': _vehicle,
                    'title': _title,
                  });
                  if (mounted) setState(() => _title = '');
                  state.notify(
                    'Task created. The truck is in maintenance.',
                    ToastTone.success,
                  );
                },
              ),
            ],
          ),
        AppCard(
          children: [
            const Heading('Container inventory'),
            for (final a in data.assets)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: C.line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Txt('${a.id} · ${a.size}', weight: FontWeight.w700),
                          if (a.customerId != null) ...[
                            const Gap(4),
                            Txt(
                              data.customer(a.customerId)?.name ??
                                  'At customer site',
                              muted: true,
                              size: 12,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Pill(label(a.status), tone: Tone.gray),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _query = '';

  bool _match(String text) => text.toLowerCase().contains(_query.toLowerCase());

  @override
  Widget build(BuildContext context) {
    final data = AppState.of(context).data;
    return ScreenPage(
      children: [
        const Heading('Find your next detail.'),
        Field(
          'Search orders and customers',
          placeholder: 'Order ID, site, or address',
          value: _query,
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
        ),
        if (data != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced([
              for (final c in data.customers.where(
                (c) => _match('${c.name} ${c.address}'),
              ))
                AppCard(
                  children: [
                    MenuItem(
                      c.name,
                      subtitle: c.address,
                      icon: Icons.people_outline,
                      onPress: () => openScreen(context, 'Customer', c.id),
                    ),
                  ],
                ),
              for (final o in data.orders.where(
                (o) => _match(
                  '${o.id} ${o.type} ${data.customer(o.customerId)?.name}',
                ),
              ))
                OrderCard(o),
            ], 12),
          ),
      ],
    );
  }
}
