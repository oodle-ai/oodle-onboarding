import 'package:material_ui/material_ui.dart';

import '../model.dart';
import '../navigation.dart';
import '../state.dart';
import '../ui.dart';

class ShiftScreen extends StatefulWidget {
  const ShiftScreen({super.key});

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  String _vehicle = 'truck-12';

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    final user = app.session?.user;
    if (data == null || user == null) return const SizedBox.shrink();
    final shift = data.activeShift(user.id);
    Inspection? inspection;
    for (final i in data.inspections) {
      if (i.userId == user.id &&
          i.vehicleId == _vehicle &&
          i.createdAt.substring(0, 10) == today()) {
        inspection = i;
        break;
      }
    }
    final history = [
      for (final s in data.shifts)
        if (s.userId == user.id && s.endedAt != null) s,
    ];
    final safe = inspection?.safe ?? false;

    return ScreenPage(
      children: [
        const Heading(
          'Your day, in motion.',
          subtitle:
              'Inspect the truck. Clock in. Take a break when you need one.',
        ),
        if (shift != null)
          AppCard(
            gap: 18,
            children: [
              Pill(shift.onBreak ? 'On break' : 'On the clock'),
              Txt(
                data.vehicle(shift.vehicleId)?.name ?? '',
                size: 28,
                weight: FontWeight.w700,
              ),
              Txt(
                'Started at ${timeOf(shift.startedAt)} · '
                '${shift.breaks.length} breaks',
                muted: true,
              ),
              AppButton(
                shift.onBreak ? 'End break' : 'Start break',
                icon: Icons.coffee_outlined,
                variant: ButtonVariant.secondary,
                onPress: () => app.run({
                  'type': shift.onBreak
                      ? 'shift.break_end'
                      : 'shift.break_start',
                }),
              ),
              AppButton(
                'End my day',
                icon: Icons.bedtime_outlined,
                onPress: () async {
                  await app.run({'type': 'shift.clock_out'});
                  app.notify(
                    'Shift saved. See you next time.',
                    ToastTone.success,
                  );
                },
              ),
              AppButton(
                'Back to schedule',
                variant: ButtonVariant.ghost,
                onPress: () => openTab(context, 'Schedule'),
              ),
            ],
          )
        else
          AppCard(
            gap: 18,
            children: [
              const Txt('Select your truck', weight: FontWeight.w700, size: 17),
              Choices(
                values: [for (final v in data.vehicles) v.id],
                value: _vehicle,
                labels: {
                  for (final v in data.vehicles)
                    v.id:
                        '${v.name}${v.status == 'maintenance' ? ' · Shop' : ''}',
                },
                onChanged: (v) => setState(() => _vehicle = v),
              ),
              Pill(
                safe ? 'Inspection complete today' : 'Inspection required',
                tone: safe ? Tone.green : Tone.amber,
              ),
              AppButton(
                'Start vehicle inspection',
                icon: Icons.assignment_outlined,
                variant: ButtonVariant.secondary,
                onPress: () => openScreen(context, 'Inspection', _vehicle),
              ),
              AppButton(
                'Confirm clock in',
                icon: Icons.wb_sunny_outlined,
                onPress: () async {
                  final result = await app.run({
                    'type': 'shift.clock_in',
                    'vehicleId': _vehicle,
                  });
                  if (!result.queued) {
                    app.notify(
                      'You are clocked in. Your route is ready.',
                      ToastTone.success,
                    );
                  }
                },
              ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Shift history'),
            const Gap(12),
            if (history.isEmpty)
              const Empty(
                'A fresh start',
                'Completed shifts will appear here.',
                icon: Icons.schedule,
              )
            else
              for (final s in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    gap: 8,
                    children: [
                      Txt(dateOf(s.startedAt), weight: FontWeight.w700),
                      Txt(
                        '${timeOf(s.startedAt)} – ${timeOf(s.endedAt)} · '
                        '${s.breaks.length} breaks',
                        muted: true,
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ],
    );
  }
}

class InspectionScreen extends StatefulWidget {
  const InspectionScreen({super.key});

  @override
  State<InspectionScreen> createState() => _InspectionScreenState();
}

class _InspectionScreenState extends State<InspectionScreen> {
  bool _initialized = false;
  String _vehicle = 'truck-12';
  List<String> _checks = [];
  String _defect = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _vehicle = routeArgument(context) ?? 'truck-12';
  }

  void _toggle(String check) => setState(() {
    _checks = _checks.contains(check)
        ? _checks.where((c) => c != check).toList()
        : [..._checks, check];
  });

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    if (data == null) return const SizedBox.shrink();
    final defect = _defect.trim().isNotEmpty;
    return ScreenPage(
      children: [
        const Heading(
          'A safe start.',
          subtitle: 'Check all six items. Report any defect before you drive.',
        ),
        Choices(
          values: [for (final v in data.vehicles) v.id],
          value: _vehicle,
          labels: {for (final v in data.vehicles) v.id: v.name},
          onChanged: (v) => setState(() {
            _vehicle = v;
            _checks = [];
          }),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          children: [
            for (final check in inspectionChecks)
              Semantics(
                checked: _checks.contains(check),
                label: check,
                excludeSemantics: true,
                onTap: () => _toggle(check),
                child: InkWell(
                  onTap: () => _toggle(check),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(
                      border: check == inspectionChecks.last
                          ? null
                          : const Border(bottom: BorderSide(color: C.line)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _checks.contains(check)
                              ? Icons.check_box
                              : Icons.check_box_outline_blank,
                          color: _checks.contains(check) ? C.green : C.muted,
                        ),
                        const SizedBox(width: 14),
                        Expanded(child: Txt(check, size: 16)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        Field(
          'Defect report · leave blank if safe',
          value: _defect,
          placeholder:
              'Describe any issue. A defect will place the truck in '
              'maintenance.',
          multiline: true,
          onChanged: (v) => setState(() => _defect = v),
        ),
        AppButton(
          defect ? 'Submit defect report' : 'Submit safe inspection',
          icon: Icons.check_circle_outline,
          disabled: _checks.length != inspectionChecks.length,
          onPress: () async {
            final navigator = Navigator.of(context);
            final result = await app.run({
              'type': 'inspection.submit',
              'vehicleId': _vehicle,
              'checks': _checks,
              'defect': _defect,
            });
            if (!result.queued) {
              app.notify(
                defect
                    ? 'Defect reported. The truck needs a maintenance review.'
                    : 'Inspection saved. You can clock in.',
                ToastTone.success,
              );
            }
            // Go back to the shift screen, so the driver can clock in.
            // Open it when the inspection did not start from it.
            var reached = false;
            navigator.popUntil((route) {
              if (route.settings.name == 'Shift') reached = true;
              return reached || route.isFirst;
            });
            if (!reached) navigator.pushNamed('Shift');
          },
        ),
        Txt(
          '${_checks.length} of ${inspectionChecks.length} checks complete',
          muted: true,
          size: 12,
          align: TextAlign.center,
        ),
      ],
    );
  }
}
