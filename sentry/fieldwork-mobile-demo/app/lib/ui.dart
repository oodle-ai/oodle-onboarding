// The small component kit of the demo. It follows the look of the
// Fieldwork One React Native demo.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'navigation.dart';
import 'state.dart';

abstract final class C {
  static const ink = Color(0xff183e34);
  static const muted = Color(0xff698077);
  static const green = Color(0xff205b46);
  static const lime = Color(0xffd4ef91);
  static const bg = Color(0xfff3f6ef);
  static const white = Color(0xffffffff);
  static const line = Color(0xffdde5da);
  static const pale = Color(0xffe6eddf);
  static const amber = Color(0xff896021);
  static const red = Color(0xffa33c36);
  static const blue = Color(0xff3c6590);
}

Color hexColor(String hex) =>
    Color(int.parse('ff${hex.replaceFirst('#', '')}', radix: 16));

/// Text in the demo style.
class Txt extends StatelessWidget {
  const Txt(
    this.text, {
    super.key,
    this.muted = false,
    this.size = 14,
    this.weight,
    this.color,
    this.align,
    this.height,
    this.spacing,
  });

  final String text;
  final bool muted;
  final double size;
  final FontWeight? weight;
  final Color? color;
  final TextAlign? align;
  final double? height;
  final double? spacing;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    style: TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color ?? (muted ? C.muted : C.ink),
      height: height,
      letterSpacing: spacing,
    ),
  );
}

/// Vertical space.
class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(height: size, width: size);
}

/// Puts [gap] between [children].
List<Widget> spaced(List<Widget> children, double gap) => [
  for (var i = 0; i < children.length; i++) ...[
    if (i > 0) SizedBox(height: gap),
    children[i],
  ],
];

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.children,
    this.gap = 0,
    this.color = C.white,
    this.borderColor = C.line,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final List<Widget> children;
  final double gap;
  final Color color;
  final Color borderColor;
  final EdgeInsets padding;
  final BorderRadius? borderRadius;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: borderColor),
      borderRadius: borderRadius ?? BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: crossAxisAlignment,
      children: spaced(children, gap),
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(
    this.title, {
    super.key,
    this.subtitle,
    this.action,
    this.onPress,
  });

  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Txt(
                  title,
                  size: 22,
                  weight: FontWeight.w700,
                  spacing: -0.6,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const Gap(5),
                Txt(subtitle!, muted: true, height: 1.4),
              ],
            ],
          ),
        ),
        if (action != null)
          TextButton(
            onPressed: onPress,
            child: Txt('$action →', color: C.green, weight: FontWeight.w700),
          ),
      ],
    ),
  );
}

enum ButtonVariant { primary, secondary, ghost, danger }

/// A button that runs an async action. It shows a spinner while the action
/// runs, and a toast with the error message when the action fails.
class AppButton extends StatefulWidget {
  const AppButton(
    this.title, {
    super.key,
    required this.onPress,
    this.icon,
    this.variant = ButtonVariant.primary,
    this.disabled = false,
    this.small = false,
    this.color,
  });

  final String title;
  final FutureOr<void> Function() onPress;
  final IconData? icon;
  final ButtonVariant variant;
  final bool disabled;
  final bool small;
  final Color? color;

  @override
  State<AppButton> createState() => _AppButtonState();
}

class _AppButtonState extends State<AppButton> {
  bool _busy = false;

  Future<void> _press() async {
    setState(() => _busy = true);
    final app = AppState.read(context);
    try {
      await widget.onPress();
    } catch (e) {
      app.notify(
        e is Exception || e is Error ? '$e' : 'The action failed. Try again.',
        ToastTone.error,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.variant;
    final foreground = switch (v) {
      ButtonVariant.primary => C.white,
      ButtonVariant.danger => C.red,
      _ => C.ink,
    };
    final background =
        widget.color ??
        switch (v) {
          ButtonVariant.primary => C.green,
          ButtonVariant.danger => const Color(0xfff9e7e1),
          ButtonVariant.secondary => C.pale,
          ButtonVariant.ghost => Colors.transparent,
        };
    final off = widget.disabled || _busy;
    return Semantics(
      button: true,
      enabled: !off,
      label: widget.title,
      excludeSemantics: true,
      child: Opacity(
        opacity: off ? 0.5 : 1,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: off ? null : _press,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.small ? 44 : 50),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.small ? 14 : 18,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_busy)
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: foreground,
                        ),
                      )
                    else if (widget.icon != null)
                      Icon(
                        widget.icon,
                        size: widget.small ? 17 : 19,
                        color: foreground,
                      ),
                    if (_busy || widget.icon != null) const SizedBox(width: 9),
                    Flexible(
                      child: Txt(
                        widget.title,
                        size: widget.small ? 13 : 15,
                        weight: FontWeight.w700,
                        color: foreground,
                        align: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A labeled text input. It keeps its own controller and follows a new
/// [value] from the parent, for example a cleared message.
class Field extends StatefulWidget {
  const Field(
    this.title, {
    super.key,
    required this.value,
    required this.onChanged,
    this.placeholder,
    this.multiline = false,
    this.keyboardType,
    this.maxLength,
    this.autofocus = false,
  });

  final String title;
  final String value;
  final ValueChanged<String> onChanged;
  final String? placeholder;
  final bool multiline;
  final TextInputType? keyboardType;
  final int? maxLength;
  final bool autofocus;

  @override
  State<Field> createState() => _FieldState();
}

class _FieldState extends State<Field> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(Field old) {
    super.didUpdateWidget(old);
    if (widget.value != _controller.text) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Txt(
        widget.title,
        size: 12,
        weight: FontWeight.w700,
        muted: true,
        spacing: 0.4,
      ),
      const Gap(7),
      TextField(
        controller: _controller,
        onChanged: widget.onChanged,
        autofocus: widget.autofocus,
        keyboardType: widget.multiline
            ? TextInputType.multiline
            : widget.keyboardType,
        minLines: widget.multiline ? 3 : 1,
        maxLines: widget.multiline ? 5 : 1,
        maxLength: widget.maxLength,
        style: const TextStyle(fontSize: 15, color: C.ink),
        decoration: InputDecoration(
          hintText: widget.placeholder,
          hintStyle: const TextStyle(color: Color(0xff8d9b91)),
          filled: true,
          fillColor: C.white,
          counterText: '',
          contentPadding: const EdgeInsets.all(14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: C.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: C.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: C.green, width: 1.5),
          ),
        ),
      ),
    ],
  );
}

/// Chips for one choice. A label defaults to `label(value)`.
class Choices extends StatelessWidget {
  const Choices({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
    this.labels = const {},
  });

  final List<String> values;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final v in values)
        Semantics(
          button: true,
          selected: v == value,
          label: labels[v] ?? label(v),
          excludeSemantics: true,
          child: Material(
            color: v == value ? C.ink : C.white,
            shape: StadiumBorder(
              side: BorderSide(color: v == value ? C.ink : C.line),
            ),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onChanged(v),
              child: Container(
                constraints: const BoxConstraints(minHeight: 42),
                padding: const EdgeInsets.symmetric(horizontal: 15),
                alignment: Alignment.center,
                child: Txt(
                  labels[v] ?? label(v),
                  size: 13,
                  weight: FontWeight.w600,
                  color: v == value ? C.white : C.ink,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

enum Tone { green, amber, red, gray, blue }

/// A small colored label. (Material has its own `Badge` widget.)
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.tone = Tone.green});
  final String text;
  final Tone tone;

  static const _tones = {
    Tone.green: (Color(0xffe5efd7), Color(0xff426137)),
    Tone.amber: (Color(0xfff7edd5), Color(0xff896021)),
    Tone.red: (Color(0xfff8e3df), Color(0xffa33c36)),
    Tone.gray: (Color(0xffeaf0e7), Color(0xff698077)),
    Tone.blue: (Color(0xffe6eef9), Color(0xff3c6590)),
  };

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = _tones[tone]!;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Txt(
          text,
          color: foreground,
          weight: FontWeight.w700,
          size: 11,
          spacing: 0.3,
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) => Pill(
    label(status),
    tone: switch (status) {
      'blocked' => Tone.red,
      'in_progress' => Tone.blue,
      'unassigned' => Tone.amber,
      'completed' => Tone.green,
      _ => Tone.gray,
    },
  );
}

class Empty extends StatelessWidget {
  const Empty(
    this.title,
    this.detail, {
    super.key,
    this.icon = Icons.inbox_outlined,
  });
  final String title;
  final String detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(vertical: 35, horizontal: 18),
    crossAxisAlignment: CrossAxisAlignment.center,
    gap: 12,
    children: [
      Icon(icon, size: 28, color: C.muted),
      Txt(title, weight: FontWeight.w700, size: 17, align: TextAlign.center),
      Txt(detail, muted: true, align: TextAlign.center, height: 1.5),
    ],
  );
}

/// A scrolling screen body. Pull down to sync the queue and refresh.
class ScreenPage extends StatelessWidget {
  const ScreenPage({super.key, required this.children, this.refresh = true});
  final List<Widget> children;
  final bool refresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: spaced(children, 22),
            ),
          ),
        ),
      ],
    );
    return ColoredBox(
      color: C.bg,
      child: refresh
          ? RefreshIndicator(
              color: C.green,
              onRefresh: () => AppState.read(context).flush(),
              child: list,
            )
          : list,
    );
  }
}

/// A row in a menu card.
class MenuItem extends StatelessWidget {
  const MenuItem(
    this.title, {
    super.key,
    this.subtitle,
    required this.icon,
    required this.onPress,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: title,
    hint: subtitle,
    excludeSemantics: true,
    child: InkWell(
      onTap: onPress,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 15),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: C.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: C.pale,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: C.ink, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Txt(title, weight: FontWeight.w600),
                  if (subtitle != null) ...[
                    const Gap(5),
                    Txt(subtitle!, muted: true, size: 12),
                  ],
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: C.muted, size: 20),
          ],
        ),
      ),
    ),
  );
}

class Toggle extends StatelessWidget {
  const Toggle(
    this.title, {
    super.key,
    required this.value,
    required this.onChanged,
  });
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 48),
    child: Row(
      children: [
        Expanded(child: Txt(title, weight: FontWeight.w600)),
        Switch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: C.green,
          activeThumbColor: C.white,
          inactiveTrackColor: const Color(0xffc4cfc0),
          inactiveThumbColor: C.white,
        ),
      ],
    ),
  );
}

/// A card for one order. A tap opens the order screen.
class OrderCard extends StatelessWidget {
  const OrderCard(this.order, {super.key, this.index});
  final Order order;
  final int? index;

  @override
  Widget build(BuildContext context) {
    final data = AppState.of(context).data;
    final customer = data?.customer(order.customerId);
    return Semantics(
      button: true,
      label: 'Open ${order.id}, ${customer?.name ?? ''}, ${label(order.type)}',
      excludeSemantics: true,
      child: Material(
        color: C.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: C.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => openScreen(context, 'Order', order.id),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: C.bg,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: index != null
                          ? Txt(
                              (index! + 1).toString().padLeft(2, '0'),
                              weight: FontWeight.w700,
                              size: 13,
                            )
                          : Icon(
                              order.type == 'delivery'
                                  ? Icons.south_west
                                  : Icons.repeat,
                              size: 17,
                              color: C.ink,
                            ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Txt(
                        '${order.id} · ${order.window}',
                        muted: true,
                        size: 12,
                      ),
                    ),
                    StatusBadge(order.status),
                  ],
                ),
                const Gap(14),
                Txt(
                  customer?.name ?? 'Customer',
                  size: 18,
                  weight: FontWeight.w700,
                  spacing: -0.3,
                ),
                const Gap(6),
                Txt(customer?.address ?? '', muted: true, size: 13),
                const Gap(14),
                Container(
                  padding: const EdgeInsets.only(top: 12),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: C.line)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        size: 16,
                        color: C.muted,
                      ),
                      const SizedBox(width: 8),
                      Txt('${order.size} · ${label(order.type)}', size: 13),
                      if (order.priority == 'urgent') ...[
                        const SizedBox(width: 8),
                        const Pill('Urgent', tone: Tone.amber),
                      ],
                      const Spacer(),
                      const Icon(Icons.north_east, size: 18, color: C.ink),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The `f.` brand mark and the `fieldwork one` word mark.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: C.ink,
          borderRadius: BorderRadius.circular(9),
        ),
        child: const Txt(
          'f.',
          color: C.lime,
          weight: FontWeight.w800,
          size: 18,
        ),
      ),
      const SizedBox(width: 8),
      const Text.rich(
        TextSpan(
          text: 'fieldwork',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: C.ink,
            letterSpacing: -0.5,
          ),
          children: [
            TextSpan(
              text: ' one',
              style: TextStyle(color: C.muted, fontWeight: FontWeight.w400),
            ),
          ],
        ),
      ),
    ],
  );
}
