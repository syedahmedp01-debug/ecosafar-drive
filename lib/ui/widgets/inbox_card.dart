import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/format.dart';
import '../../core/theme.dart';

/// One message from EcoSafar. Unread ones have an OK button; EcoSafar sees when it was read.
class MessageCard extends StatelessWidget {
  final Map<String, dynamic> m;
  const MessageCard(this.m, {super.key});

  static Color colorOf(Object? level) => switch ('$level') {
        'alarm' => C.danger,
        'warn' => C.warn,
        _ => C.blue,
      };

  @override
  Widget build(BuildContext context) {
    final a = AppState.I;
    final read = a.inbox.isRead(m);
    final col = colorOf(m['level']);
    final t = m['t'] is num ? DateTime.fromMillisecondsSinceEpoch((m['t'] as num).toInt()) : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
      decoration: BoxDecoration(
        color: read ? C.card : col.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: read ? C.line : col.withValues(alpha: 0.55)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(m['level'] == 'alarm' ? Icons.warning_amber_rounded : Icons.mark_email_unread_outlined, color: col, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Message from EcoSafar',
                style: tBody.copyWith(fontWeight: FontWeight.w700, color: read ? C.muted : C.text)),
          ),
          Text(ago(t), style: tSmall),
        ]),
        const SizedBox(height: 6),
        SelectableText('${m['text'] ?? ''}', style: tBody.copyWith(color: read ? C.muted : C.text, height: 1.35)),
        if (!read)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                await a.inbox.markRead('${m['id']}');
                unawaited(a.uploader.poll());
              },
              child: const Text('OK, read'),
            ),
          )
        else
          const SizedBox(height: 4),
      ]),
    );
  }
}
