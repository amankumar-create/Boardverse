import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import 'profile_sheet.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});
  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  final composer = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => context.read<AppState>().refreshFeed());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return RefreshIndicator(
      onRefresh: state.refreshFeed,
      child: PlayfulBackground(
        accent: coral,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          children: [
            const SectionHeader(
                icon: Icons.dynamic_feed, color: coral, label: 'Feed'),
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (state.me != null) UserAvatar(user: state.me!, radius: 20),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: composer,
                  maxLines: 3,
                  minLines: 1,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                      hintText: 'Say something… 💬', counterText: ''),
                ),
              ),
              const SizedBox(width: 10),
              Semantics(
                button: true,
                label: 'Post',
                child: PressableScale(
                  onTap: () async {
                    if (composer.text.trim().isEmpty) return;
                    await state.createPost(composer.text.trim());
                    composer.clear();
                  },
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(
                        color: coral, shape: BoxShape.circle),
                    child:
                        const Icon(Icons.send, color: Colors.black, size: 24),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            ...state.feed.map((post) => _PostCard(post: post)),
            if (state.feed.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text('🦗',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 44)),
              ),
          ],
        ),
      ),
    );
  }
}

class _PostCard extends StatefulWidget {
  final Post post;
  const _PostCard({required this.post});
  @override
  State<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<_PostCard> {
  bool showComments = false;
  List<Map<String, dynamic>> comments = [];
  final commentInput = TextEditingController();

  Future<void> _loadComments() async {
    final loaded = await context.read<AppState>().commentsOf(widget.post);
    if (mounted) setState(() => comments = loaded);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final post = widget.post;
    final isResult = post.kind == 'match-result';
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isResult
            ? gold.withValues(alpha: 0.10)
            : panel.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            UserAvatar(user: post.author, radius: 21),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                onTap: () =>
                    openProfile(context, post.author.id, seed: post.author),
                child: Text(post.author.displayName,
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, fontSize: 16)),
              ),
            ),
            if (isResult) const Text('🏆', style: TextStyle(fontSize: 22)),
          ]),
          const SizedBox(height: 10),
          Text(post.text, style: const TextStyle(fontSize: 16, height: 1.35)),
          const SizedBox(height: 12),
          Row(children: [
            Semantics(
              button: true,
              label: post.likedByMe ? 'Unlike' : 'Like',
              child: PressableScale(
                onTap: () => state.toggleLike(post),
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(post.likedByMe ? Icons.favorite : Icons.favorite_border,
                      color: pink, size: 27),
                  const SizedBox(width: 5),
                  Text('${post.likes}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: pink)),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 26),
            Semantics(
              button: true,
              label: 'Comments',
              child: PressableScale(
                onTap: () async {
                  setState(() => showComments = !showComments);
                  if (showComments) await _loadComments();
                },
                child: Container(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  alignment: Alignment.centerLeft,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.chat_bubble_outline,
                      color: teal, size: 25),
                  const SizedBox(width: 5),
                  Text('${post.comments}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: teal)),
                  ]),
                ),
              ),
            ),
          ]),
          if (showComments) ...[
            const SizedBox(height: 14),
            ...comments.map((c) {
              final author =
                  User.fromJson(Map<String, dynamic>.from(c['author'] as Map));
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UserAvatar(user: author, radius: 14),
                    const SizedBox(width: 8),
                    Expanded(
                      child: RichText(
                        text: TextSpan(children: [
                          TextSpan(
                              text: '${author.displayName} ',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          TextSpan(text: c['text'] as String? ?? ''),
                        ]),
                      ),
                    ),
                  ],
                ),
              );
            }),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: commentInput,
                  maxLength: 500,
                  decoration:
                      const InputDecoration(hintText: '💬 …', counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: 'Reply',
                child: PressableScale(
                  onTap: () async {
                    if (commentInput.text.trim().isEmpty) return;
                    await state.addComment(post, commentInput.text.trim());
                    commentInput.clear();
                    await _loadComments();
                  },
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                        color: teal, shape: BoxShape.circle),
                    child:
                        const Icon(Icons.send, color: Colors.black, size: 21),
                  ),
                ),
              ),
            ]),
          ],
        ],
      ),
    );
  }
}
