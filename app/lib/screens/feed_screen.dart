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
    WidgetsBinding.instance.addPostFrameCallback(
        (_) => context.read<AppState>().refreshFeed());
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return RefreshIndicator(
      onRefresh: state.refreshFeed,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Player feed',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: composer,
                    maxLines: 3,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                        hintText: 'Trash talk, match results, challenges…',
                        counterText: ''),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    onPressed: () async {
                      if (composer.text.trim().isEmpty) return;
                      await state.createPost(composer.text.trim());
                      composer.clear();
                    },
                    child: const Text('Post'),
                  ),
                ],
              ),
            ),
          ),
          ...state.feed.map((post) => _PostCard(post: post)),
          if (state.feed.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Nothing here yet — win a game or post something!',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted)),
            ),
        ],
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
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: post.kind == 'match-result' ? lime : borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              UserAvatar(user: post.author),
              const SizedBox(width: 10),
              InkWell(
                onTap: () =>
                    openProfile(context, post.author.id, seed: post.author),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(post.author.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                      Text(
                          '@${post.author.username} • ${post.author.points} pts',
                          style:
                              const TextStyle(color: muted, fontSize: 12)),
                    ]),
              ),
            ]),
            const SizedBox(height: 10),
            Text(post.text, style: const TextStyle(fontSize: 15.5)),
            const SizedBox(height: 10),
            Row(children: [
              OutlinedButton.icon(
                onPressed: () => state.toggleLike(post),
                icon: Text(post.likedByMe ? '❤️' : '🤍'),
                label: Text('${post.likes}'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  setState(() => showComments = !showComments);
                  if (showComments) await _loadComments();
                },
                icon: const Text('💬'),
                label: Text('${post.comments}'),
              ),
            ]),
            if (showComments) ...[
              const Divider(color: borderColor),
              ...comments.map((c) {
                final author = User.fromJson(
                    Map<String, dynamic>.from(c['author'] as Map));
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
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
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
                    decoration: const InputDecoration(
                        hintText: 'Add a comment…', counterText: ''),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    if (commentInput.text.trim().isEmpty) return;
                    await state.addComment(post, commentInput.text.trim());
                    commentInput.clear();
                    await _loadComments();
                  },
                  child: const Text('Reply'),
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
