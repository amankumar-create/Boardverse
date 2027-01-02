import 'dart:async';

import 'package:flutter/material.dart';

import '../audio/audio_manager.dart';
import '../models.dart';
import '../screens/profile_sheet.dart';
import '../theme.dart';

/// Punchline renderer: simultaneous-phase party game.
/// ANSWER (write anonymously) -> VOTE (own answer excluded server-side) ->
/// RESULTS (authors revealed) -> next round / FINAL rankings.
/// The server owns deadlines; this widget only renders the countdown.
Widget punchlineRenderer(BuildContext context, Room room, String myUserId,
        void Function(Map<String, dynamic> move) sendMove) =>
    _PunchlineView(room: room, myUserId: myUserId, sendMove: sendMove);

class _PunchlineView extends StatefulWidget {
  final Room room;
  final String myUserId;
  final void Function(Map<String, dynamic> move) sendMove;
  const _PunchlineView(
      {required this.room, required this.myUserId, required this.sendMove});

  @override
  State<_PunchlineView> createState() => _PunchlineViewState();
}

class _PunchlineViewState extends State<_PunchlineView> {
  final _answerInput = TextEditingController();
  String? _selectedAnswerId;
  Timer? _ticker;
  String _phaseKey = '';

  Json get state => widget.room.state ?? const {};
  String get phase => state['phase'] as String? ?? 'ANSWER';

  @override
  void initState() {
    super.initState();
    _phaseKey = _key;
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted && phase != 'FINAL') setState(() {});
    });
  }

  String get _key => '${state['round']}-$phase';

  @override
  void didUpdateWidget(covariant _PunchlineView old) {
    super.didUpdateWidget(old);
    if (_key != _phaseKey) {
      _phaseKey = _key;
      _answerInput.clear();
      _selectedAnswerId = null;
      // Phase transition is the visual event; sting fires with it.
      // (FINAL also gets win/lose from AppState — phaseChange would
      // double up, so skip it there.)
      if (phase != 'FINAL') {
        AudioManager.instance.play(AudioEvent.phaseChange,
            dedupeKey: 'punchline:${widget.room.code}:$_key');
      }
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _answerInput.dispose();
    super.dispose();
  }

  Seat? seatOf(String id) {
    for (final s in widget.room.seats) {
      if (s.id == id) return s;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(),
        const SizedBox(height: 10),
        if (phase != 'FINAL') _countdown(),
        const SizedBox(height: 12),
        switch (phase) {
          'VOTE' => _votePhase(),
          'RESULTS' => _resultsPhase(final_: false),
          'FINAL' => _resultsPhase(final_: true),
          _ => _answerPhase(),
        },
      ],
    );
  }

  Widget _header() {
    final round = (state['round'] as num?)?.toInt() ?? 1;
    final total = (state['totalRounds'] as num?)?.toInt() ?? 5;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: context.pal.panel2,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: context.pal.border),
          ),
          child: Text('Round $round/$total',
              style: TextStyle(
                  color: context.pal.fg(pink),
                  fontWeight: FontWeight.w800,
                  fontSize: 12)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(state['category'] as String? ?? '',
              style: TextStyle(color: context.pal.muted, fontSize: 12),
              overflow: TextOverflow.ellipsis),
        ),
        Text(
          switch (phase) {
            'VOTE' => '🗳️ Vote',
            'RESULTS' => '🏆 Results',
            'FINAL' => '🎉 Final',
            _ => '✍️ Answer',
          },
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
      ],
    );
  }

  Widget _countdown() {
    final deadline = (state['phaseDeadline'] as num?)?.toInt() ?? 0;
    final duration = (state['phaseDurationMs'] as num?)?.toInt() ?? 0;
    final remainingMs = deadline - DateTime.now().millisecondsSinceEpoch;
    final seconds = remainingMs <= 0 ? 0 : (remainingMs / 1000).ceil();
    final fraction =
        duration <= 0 ? 0.0 : (remainingMs / duration).clamp(0.0, 1.0);
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              backgroundColor: context.pal.panel2,
              valueColor: AlwaysStoppedAnimation(seconds <= 5 ? danger : pink),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('${seconds}s',
            style: TextStyle(
                fontWeight: FontWeight.w900,
                color: context.pal.fg(seconds <= 5 ? danger : pink))),
      ],
    );
  }

  Widget _questionCard({bool big = true}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: context.pal.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: pink.withValues(alpha: 0.45), width: 1.4),
      ),
      child: Text(
        state['question'] as String? ?? '',
        textAlign: TextAlign.center,
        style: TextStyle(
            fontSize: big ? 23 : 17, fontWeight: FontWeight.w900, height: 1.25),
      ),
    );
  }

  Widget _waiting(String label, int done) {
    final total =
        (state['playerCount'] as num?)?.toInt() ?? widget.room.seats.length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                  color: context.pal.fg(pink), strokeWidth: 2)),
          const SizedBox(width: 10),
          Text('$label $done/$total',
              style: TextStyle(
                  color: context.pal.muted, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _answerPhase() {
    final submitted = state['myAnswerSubmitted'] == true;
    final count = (state['submittedCount'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _questionCard(),
        const SizedBox(height: 14),
        if (submitted) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.pal.panel2,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pink),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('🤫 Your answer',
                    style: TextStyle(
                        color: context.pal.fg(pink),
                        fontWeight: FontWeight.w800,
                        fontSize: 12)),
                const SizedBox(height: 4),
                Text(state['myAnswer'] as String? ?? '',
                    style: const TextStyle(fontSize: 16)),
              ],
            ),
          ),
          _waiting('Waiting for answers…', count),
        ] else ...[
          TextField(
            controller: _answerInput,
            maxLength: 150,
            maxLines: 3,
            minLines: 2,
            textInputAction: TextInputAction.done,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Your funniest answer… (anonymous)',
              counterStyle: TextStyle(color: context.pal.muted),
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _answerInput.text.trim().isEmpty
                ? null
                : () {
                    AudioManager.instance.play(AudioEvent.submitPop);
                    widget.sendMove(
                        {'action': 'submit', 'text': _answerInput.text.trim()});
                  },
            icon: const Icon(Icons.send),
            label: const Text('Submit 🚀'),
            style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14)),
          ),
          _waiting('Answers in:', count),
        ],
        _standings(compact: true),
      ],
    );
  }

  Widget _votePhase() {
    final answers = ((state['answers'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final myVote = state['myVoteAnswerId'] as String?;
    final count = (state['votedCount'] as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _questionCard(big: false),
        const SizedBox(height: 8),
        Text('😂 Funniest wins',
            textAlign: TextAlign.center,
            style: TextStyle(
                color: context.pal.muted, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        if (answers.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('🦗',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.pal.muted)),
          ),
        for (final a in answers) ...[
          _answerCard(a, myVote),
          const SizedBox(height: 10),
        ],
        if (myVote == null && answers.isNotEmpty)
          FilledButton.icon(
            onPressed: _selectedAnswerId == null
                ? null
                : () {
                    AudioManager.instance.play(AudioEvent.votePop);
                    widget.sendMove(
                        {'action': 'vote', 'answerId': _selectedAnswerId});
                  },
            icon: const Icon(Icons.how_to_vote),
            label: const Text('Vote 🗳️'),
            style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14)),
          ),
        if (myVote != null) _waiting('Vote locked! Waiting…', count),
      ],
    );
  }

  Widget _answerCard(Json a, String? myVote) {
    final id = a['id'] as String;
    final selected =
        myVote == id || (myVote == null && _selectedAnswerId == id);
    return Material(
      color: selected ? pink : context.pal.panel,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: myVote == null
            ? () => setState(() => _selectedAnswerId = id)
            : null,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: selected ? pink : context.pal.border, width: 1.4),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(a['text'] as String? ?? '',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.black : context.pal.ink)),
              ),
              if (selected) const Icon(Icons.check_circle, color: Colors.black),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultsPhase({required bool final_}) {
    final results = ((state['results'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final winners =
        ((state['winners'] as List?) ?? []).map((e) => '$e').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (final_) ...[
          const Text('🎉',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 44)),
          Text(
            winners.length > 1
                ? 'Joint winners: ${winners.map((id) => seatOf(id)?.displayName ?? id).join(' & ')}'
                : 'Winner: ${winners.isEmpty ? '—' : seatOf(winners.first)?.displayName ?? winners.first}',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: context.pal.fg(pink)),
          ),
          const SizedBox(height: 14),
        ] else ...[
          _questionCard(big: false),
          const SizedBox(height: 12),
        ],
        for (final r in results) ...[
          _resultCard(r),
          const SizedBox(height: 10),
        ],
        if (results.isEmpty && !final_)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Nobody answered — no points this round.',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.pal.muted)),
          ),
        const SizedBox(height: 4),
        _standings(compact: false),
      ],
    );
  }

  Widget _resultCard(Json r) {
    final seat = seatOf('${r['authorId']}');
    final won = r['winner'] == true;
    final votes = (r['votes'] as num?)?.toInt() ?? 0;
    final points = (r['points'] as num?)?.toInt() ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: won ? context.pal.panel2 : context.pal.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: won ? pink : context.pal.border, width: won ? 1.8 : 1),
        boxShadow: won
            ? [BoxShadow(color: pink.withValues(alpha: 0.25), blurRadius: 14)]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (seat != null && !seat.bot)
                UserAvatar(
                  user: User.fromJson({
                    'id': seat.id,
                    'displayName': seat.displayName,
                    'avatarColor': seat.avatarColor,
                    if (seat.avatar != null) 'avatar': seat.avatar!.toJson(),
                  }),
                  radius: 15,
                )
              else
                avatar(seat?.displayName ?? '?', seat?.avatarColor ?? '#B4FF39',
                    radius: 15, config: seat?.avatar),
              const SizedBox(width: 8),
              Expanded(
                child: Text(seat?.displayName ?? '${r['authorId']}',
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
              if (won) const Text('🏆 ', style: TextStyle(fontSize: 16)),
              Text('$votes ${votes == 1 ? 'vote' : 'votes'} • +$points pts',
                  style: TextStyle(
                      color: won ? context.pal.fg(pink) : context.pal.muted,
                      fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 8),
          Text(r['text'] as String? ?? '',
              style: const TextStyle(fontSize: 16, height: 1.3)),
        ],
      ),
    );
  }

  Widget _standings({required bool compact}) {
    final rows = ((state['standings'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (rows.isEmpty) return const SizedBox.shrink();
    if (compact && rows.every((r) => (r['score'] as num? ?? 0) == 0)) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.pal.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.pal.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('⭐ Scores',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(height: 8),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                      width: 28,
                      child: Text('${i + 1}.',
                          style: TextStyle(
                              color: i == 0
                                  ? context.pal.fg(pink)
                                  : context.pal.muted,
                              fontWeight: FontWeight.w900))),
                  Expanded(
                    child: Text(
                        seatOf('${rows[i]['playerId']}')?.displayName ??
                            '${rows[i]['playerId']}',
                        style: TextStyle(
                            fontWeight: rows[i]['playerId'] == widget.myUserId
                                ? FontWeight.w900
                                : FontWeight.w600)),
                  ),
                  if (!compact)
                    Text(
                        '🏆${rows[i]['roundsWon']}  🗳️${rows[i]['totalVotes']}  ',
                        style:
                            TextStyle(color: context.pal.muted, fontSize: 12)),
                  Text('${rows[i]['score']} pts',
                      style: TextStyle(
                          color: context.pal.fg(pink),
                          fontWeight: FontWeight.w900)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
