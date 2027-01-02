import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/chat_bubble.dart';
import 'profile_sheet.dart';

/// 1:1 personal chat with a friend. History is persisted server-side;
/// realtime over the same websocket as room chat, optimistic echo,
/// offline sends queue and flush on reconnect.
class DmChatScreen extends StatefulWidget {
  final User other;
  const DmChatScreen({super.key, required this.other});

  @override
  State<DmChatScreen> createState() => _DmChatScreenState();
}

class _DmChatScreenState extends State<DmChatScreen> {
  final input = TextEditingController();
  final scroll = ScrollController();
  bool _canSend = false;
  bool _loading = true;
  String? _error;
  int _seenCount = 0;

  @override
  void initState() {
    super.initState();
    input.addListener(() {
      final can = input.text.trim().isNotEmpty;
      if (can != _canSend) setState(() => _canSend = can);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final state = context.read<AppState>();
      state.openDmUserId = widget.other.id;
      state.markDmRead(widget.other.id);
      try {
        await state.loadDm(widget.other.id);
      } catch (e) {
        if (mounted) setState(() => _error = '$e');
      }
      if (mounted) {
        setState(() => _loading = false);
        _scrollToBottom(jump: true);
      }
    });
  }

  @override
  void dispose() {
    // Don't clear a newer conversation's marker if we were replaced.
    // (dispose can't read context safely for watch, read is fine.)
    try {
      final state = context.read<AppState>();
      if (state.openDmUserId == widget.other.id) state.openDmUserId = null;
    } catch (_) {}
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      if (jump) {
        scroll.jumpTo(scroll.position.maxScrollExtent);
      } else {
        scroll.animateTo(scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  void _send(AppState state) {
    state.sendDm(widget.other.id, input.text);
    input.clear();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final me = state.me!;
    final other = widget.other;
    final messages = state.dmConversations[other.id] ?? const [];
    final online = state.online.contains(other.id);

    if (messages.length > _seenCount) {
      _seenCount = messages.length;
      _scrollToBottom();
    } else if (messages.length < _seenCount) {
      _seenCount = messages.length;
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: InkWell(
          onTap: () => openProfile(context, other.id),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Stack(children: [
              avatar(other.displayName, other.avatarColor,
                  radius: 17, config: other.avatar),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: online ? lime : Colors.grey,
                    border: Border.all(color: context.pal.base, width: 2),
                  ),
                ),
              ),
            ]),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(other.displayName,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w900)),
              Text(online ? 'online' : '@${other.username}',
                  style: TextStyle(
                      fontSize: 11.5,
                      color:
                          online ? context.pal.fg(lime) : context.pal.muted)),
            ]),
          ]),
        ),
      ),
      body: Column(children: [
        if (!state.wsConnected)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: context.pal.warnBg,
            child: Text('Reconnecting…',
                style: TextStyle(
                    color: context.pal.fg(const Color(0xFFFFB020)),
                    fontSize: 13)),
          ),
        Expanded(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(color: context.pal.fg(lime)))
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: context.pal.muted)),
                      ),
                    )
                  : messages.isEmpty
                      ? Center(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            avatar(other.displayName, other.avatarColor,
                                radius: 30, config: other.avatar),
                            const SizedBox(height: 12),
                            const Text('👋', style: TextStyle(fontSize: 30)),
                            const SizedBox(height: 4),
                            Text('💬',
                                style: TextStyle(
                                    color: context.pal.muted, fontSize: 13)),
                          ]),
                        )
                      : ListView.builder(
                          controller: scroll,
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                          itemCount: messages.length,
                          itemBuilder: (context, i) {
                            final m = messages[i];
                            final mine = m.fromId == me.id;
                            final prev = i > 0 ? messages[i - 1] : null;
                            final grouped = prev != null &&
                                prev.fromId == m.fromId &&
                                m.at.difference(prev.at).inMinutes < 5;
                            return ChatBubble(
                              text: m.text,
                              mine: mine,
                              grouped: grouped,
                              pending: m.pending,
                              at: m.at,
                              fromName: other.displayName,
                              avatarColor: other.avatarColor,
                              avatarConfig: other.avatar,
                              onAvatarTap: () => openProfile(context, other.id),
                            );
                          },
                        ),
        ),
        Container(
          decoration: BoxDecoration(
            color: context.pal.panel,
            border: Border(top: BorderSide(color: context.pal.border)),
          ),
          padding: EdgeInsets.fromLTRB(
              8, 6, 8, 8 + MediaQuery.paddingOf(context).bottom),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                controller: input,
                maxLength: 500,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.send,
                decoration: InputDecoration(
                  hintText: 'Message ${other.displayName}…',
                  hintStyle: TextStyle(color: context.pal.muted),
                  counterText: '',
                  filled: true,
                  fillColor: context.pal.panel2,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide(color: context.pal.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide(color: context.pal.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                    borderSide: BorderSide(color: context.pal.fg(lime)),
                  ),
                ),
                onSubmitted: (_) => _send(state),
              ),
            ),
            const SizedBox(width: 8),
            Material(
              color: _canSend ? lime : context.pal.panel2,
              shape: CircleBorder(side: BorderSide(color: context.pal.border)),
              child: IconButton(
                onPressed: _canSend ? () => _send(state) : null,
                icon: Icon(Icons.send,
                    size: 19,
                    color: _canSend ? Colors.black : context.pal.muted),
                tooltip: 'Send',
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Push the 1:1 chat with [user] (friends only — server enforces).
void openDmChat(BuildContext context, User user) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => DmChatScreen(other: user)),
  );
}
