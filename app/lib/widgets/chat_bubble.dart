import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';

String chatTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final min = t.minute.toString().padLeft(2, '0');
  return '$h:$min ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// One chat message, shared by room chat and personal (DM) chat:
/// own messages right in teal, theirs left in a dark bubble with avatar +
/// name (suppressed when grouped with the previous message).
class ChatBubble extends StatelessWidget {
  final String text;
  final bool mine;
  final bool grouped;
  final bool pending;
  final DateTime at;
  final String fromName;
  final String avatarColor;
  final AvatarConfig? avatarConfig;

  /// Tapping the sender avatar (e.g. open their profile); null = inert.
  final VoidCallback? onAvatarTap;

  const ChatBubble({
    super.key,
    required this.text,
    required this.mine,
    required this.at,
    this.grouped = false,
    this.pending = false,
    this.fromName = '',
    this.avatarColor = '#B4FF39',
    this.avatarConfig,
    this.onAvatarTap,
  });

  @override
  Widget build(BuildContext context) {
    final maxBubble = MediaQuery.sizeOf(context).width * 0.72;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: maxBubble),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? teal : context.pal.panel2,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(16),
          topRight: const Radius.circular(16),
          bottomLeft: Radius.circular(mine || grouped ? 16 : 4),
          bottomRight: Radius.circular(mine && !grouped ? 4 : 16),
        ),
        border: mine ? null : Border.all(color: context.pal.border),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: mine ? Colors.black : context.pal.ink,
          fontSize: 14.5,
          height: 1.3,
        ),
      ),
    );
    final meta = Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(chatTime(at),
            style: TextStyle(color: context.pal.muted, fontSize: 10.5)),
        if (pending) ...[
          const SizedBox(width: 4),
          Icon(Icons.schedule, size: 11, color: context.pal.muted),
        ],
      ]),
    );

    return Padding(
      padding: EdgeInsets.only(top: grouped ? 2 : 10),
      child: Row(
        mainAxisAlignment:
            mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!mine) ...[
            if (grouped)
              const SizedBox(width: 30)
            else
              InkWell(
                onTap: onAvatarTap,
                customBorder: const CircleBorder(),
                child: avatar(fromName, avatarColor,
                    radius: 15, config: avatarConfig),
              ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Opacity(
              opacity: pending ? 0.65 : 1,
              child: Column(
                crossAxisAlignment:
                    mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                children: [
                  if (!mine && !grouped && fromName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 3),
                      child: Text(fromName,
                          style: TextStyle(
                              color: context.pal.fg(hexColor(avatarColor)),
                              fontSize: 12,
                              fontWeight: FontWeight.w800)),
                    ),
                  bubble,
                  meta,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
