import 'package:material_ui/material_ui.dart';

import '../model.dart';
import '../state.dart';
import '../ui.dart';

class CommsScreen extends StatefulWidget {
  const CommsScreen({super.key});

  @override
  State<CommsScreen> createState() => _CommsScreenState();
}

class _CommsScreenState extends State<CommsScreen> {
  String _channel = 'dispatch';
  String _text = '';

  static const _outcomes = {
    'connected': 'Connected',
    'voicemail': 'Voicemail',
    'no_answer': 'No answer',
  };

  @override
  Widget build(BuildContext context) {
    final app = AppState.of(context);
    final data = app.data;
    final session = app.session;
    if (data == null || session == null) return const SizedBox.shrink();
    final channels = [
      'dispatch',
      'huddle',
      for (final c in data.customers) 'customer:${c.id}',
    ];
    final labels = {
      'dispatch': 'Dispatch',
      'huddle': 'Team huddle',
      for (final c in data.customers) 'customer:${c.id}': c.name,
    };
    final messages = data.messages.where((m) => m.channel == _channel).toList();
    return ScreenPage(
      children: [
        const Heading(
          'A connected crew.',
          subtitle: 'From the office to the last stop of the day.',
        ),
        Choices(
          values: channels,
          value: _channel,
          labels: labels,
          onChanged: (v) => setState(() => _channel = v),
        ),
        if (_channel.startsWith('customer:') && app.office)
          AppCard(
            gap: 12,
            children: [
              const Pill('Call simulator', tone: Tone.blue),
              const Txt(
                'Record a call outcome for this demo contact. No telephone '
                'call will be placed.',
                muted: true,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(key: outcome, value: title)
                      in _outcomes.entries)
                    AppButton(
                      title,
                      icon: Icons.phone_outlined,
                      variant: ButtonVariant.secondary,
                      small: true,
                      onPress: () => AppState.read(context).run({
                        'type': 'call.record',
                        'customerId': _channel.split(':')[1],
                        'outcome': outcome,
                      }),
                    ),
                ],
              ),
            ],
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: spaced([
            for (final m in messages)
              _Bubble(
                author: data.user(m.authorId)?.name ?? 'System',
                time: timeOf(m.createdAt),
                text: m.text,
                own: m.authorId == session.user.id,
              ),
            if (messages.isEmpty)
              const Empty(
                'Start a conversation',
                'Messages stay in this demo workspace.',
                icon: Icons.chat_bubble_outline,
              ),
          ], 14),
        ),
        AppCard(
          gap: 12,
          children: [
            Field(
              'Message',
              multiline: true,
              placeholder: _channel == 'huddle'
                  ? 'Share an update with your crew…'
                  : 'Write a message…',
              value: _text,
              onChanged: (v) => setState(() => _text = v),
            ),
            AppButton(
              'Send message',
              icon: Icons.send_outlined,
              disabled: _text.trim().isEmpty,
              onPress: () async {
                final app = AppState.read(context);
                final result = await app.run({
                  'type': 'message.send',
                  'channel': _channel,
                  'text': _text,
                });
                if (mounted) setState(() => _text = '');
                if (!result.queued) {
                  app.notify('Message sent.', ToastTone.success);
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.author,
    required this.time,
    required this.text,
    required this.own,
  });

  final String author;
  final String time;
  final String text;
  final bool own;

  @override
  Widget build(BuildContext context) => Align(
    alignment: own ? Alignment.centerRight : Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: 0.92,
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: own
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Txt('$author · $time', muted: true, size: 11),
          const Gap(6),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: own ? C.ink : C.white,
              border: Border.all(color: own ? C.ink : C.line),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(20),
                topRight: const Radius.circular(20),
                bottomLeft: Radius.circular(own ? 20 : 4),
                bottomRight: Radius.circular(own ? 4 : 20),
              ),
            ),
            child: Txt(text, color: own ? C.white : C.ink, height: 1.55),
          ),
        ],
      ),
    ),
  );
}
