package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.function.LongSupplier;

/**
 * Punchline — anonymous-answer party game (3–8 players).
 *
 * <p>Unlike the turn-based games this is simultaneous-phase: everyone answers
 * the same question against a server deadline, answers are revealed shuffled
 * and anonymous for voting (own answer excluded), then authors + votes are
 * revealed and points awarded. Phases advance early when everyone has acted,
 * otherwise the engine's phase timer calls {@link #onPhaseTimeout}.
 *
 * <p>Privacy: the author↔answer mapping lives only in underscore-prefixed
 * state keys (never broadcast). {@link #publicState} builds a per-viewer
 * view: during VOTE answers carry opaque ids and the viewer's own answer is
 * omitted entirely; authors appear only in RESULTS/FINAL.
 *
 * <p>Scoring per round: 1 pt per vote received + 2 winner bonus (each tied
 * winner) + 1 participation point if you submitted.
 */
@Component
public class PunchlinePlugin implements GamePlugin {

    static final int MAX_ANSWER = 150;
    static final long ANSWER_MS = 60_000;
    static final long VOTE_MS = 30_000;
    static final long RESULTS_MS = 8_000;

    private final Random random;
    private final LongSupplier clock;
    private final long answerMs;
    private final long voteMs;
    private final long resultsMs;

    public PunchlinePlugin() {
        this(new Random(), System::currentTimeMillis, ANSWER_MS, VOTE_MS, RESULTS_MS);
    }

    /** Test constructor: seeded random, fake clock, short phases. */
    public PunchlinePlugin(Random random, LongSupplier clock,
                    long answerMs, long voteMs, long resultsMs) {
        this.random = random;
        this.clock = clock;
        this.answerMs = answerMs;
        this.voteMs = voteMs;
        this.resultsMs = resultsMs;
    }

    @Override public String id() { return "punchline"; }
    @Override public String name() { return "Punchline"; }
    @Override public String description() {
        return "Party game: everyone answers a weird question anonymously, "
                + "then votes for the funniest. 3–8 players.";
    }
    @Override public String icon() { return "🎤"; }
    @Override public int minPlayers() { return 3; }
    @Override public int maxPlayers() { return 8; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        return initialState(playerIds, Map.of());
    }

    @Override
    public Map<String, Object> initialState(List<String> playerIds,
                                            Map<String, Object> options) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        int rounds = options.get("rounds") instanceof Number n
                ? Math.max(1, Math.min(10, n.intValue())) : 5;
        state.put("totalRounds", rounds);
        state.put("winners", List.of());
        state.put("_scores", zeroMap(playerIds));
        state.put("_votesTotal", zeroMap(playerIds));
        state.put("_roundsWon", zeroMap(playerIds));
        state.put("_usedQuestions", new ArrayList<Integer>());
        state.put("_inactive", new ArrayList<String>());
        state.put("standings", standings(state));
        startRound(state, 1);
        return state;
    }

    // ---------- moves ----------

    @Override
    public void applyMove(Map<String, Object> state, String playerId,
                          Map<String, Object> move) {
        if (StateUtil.finished(state)) {
            throw new IllegalMoveException("Game is already finished");
        }
        if (!StateUtil.players(state).contains(playerId)) {
            throw new IllegalMoveException("You are not in this game");
        }
        String action = String.valueOf(move.getOrDefault("action", ""));
        switch (phase(state)) {
            case "ANSWER" -> {
                if (!"submit".equals(action)) {
                    throw new IllegalMoveException("Submit an answer first");
                }
                String text = move.get("text") instanceof String s ? s.trim() : "";
                if (text.isEmpty()) throw new IllegalMoveException("Answer can't be empty");
                if (text.length() > MAX_ANSWER) {
                    throw new IllegalMoveException("Answer is over " + MAX_ANSWER + " characters");
                }
                Map<String, String> answers = answers(state);
                if (answers.containsKey(playerId)) {
                    throw new IllegalMoveException("You already submitted — answers are final");
                }
                answers.put(playerId, text);
                state.put("submittedCount", answers.size());
                state.put("lastEvent", answers.size() + " of "
                        + activePlayers(state).size() + " answers in");
                if (allActiveActed(state, answers.keySet())) toVote(state);
            }
            case "VOTE" -> {
                if (!"vote".equals(action)) {
                    throw new IllegalMoveException("Vote for an answer");
                }
                String answerId = String.valueOf(move.getOrDefault("answerId", ""));
                Map<String, String> ids = answerIds(state); // author -> opaque id
                String author = null;
                for (var e : ids.entrySet()) {
                    if (e.getValue().equals(answerId)) author = e.getKey();
                }
                if (author == null) throw new IllegalMoveException("Unknown answer");
                if (author.equals(playerId)) {
                    throw new IllegalMoveException("You can't vote for your own answer");
                }
                Map<String, String> votes = votes(state);
                if (votes.containsKey(playerId)) {
                    throw new IllegalMoveException("You already voted — votes are final");
                }
                votes.put(playerId, answerId);
                state.put("votedCount", votes.size());
                state.put("lastEvent", votes.size() + " of "
                        + activePlayers(state).size() + " votes in");
                if (allActiveActed(state, votes.keySet())) toResults(state);
            }
            default -> throw new IllegalMoveException("Nothing to do in this phase");
        }
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        return switch (phase(state)) {
            case "ANSWER" -> Map.of("action", "submit", "text", botAnswer(state));
            case "VOTE" -> {
                List<String> eligible = new ArrayList<>();
                for (var e : answerIds(state).entrySet()) {
                    if (!e.getKey().equals(playerId)) eligible.add(e.getValue());
                }
                yield Map.of("action", "vote",
                        "answerId", eligible.get(random.nextInt(eligible.size())));
            }
            default -> Map.of("action", "noop");
        };
    }

    @Override
    public long botDelayMillis(Map<String, Object> state, String playerId) {
        // Pace bots like humans thinking, well inside the phase deadlines.
        return switch (phase(state)) {
            case "ANSWER" -> 1_200 + random.nextInt(4_000);
            case "VOTE" -> 1_000 + random.nextInt(2_000);
            default -> 1_000;
        };
    }

    @Override
    public List<String> pendingActors(Map<String, Object> state) {
        if (StateUtil.finished(state)) return List.of();
        return switch (phase(state)) {
            case "ANSWER" -> activePlayers(state).stream()
                    .filter(p -> !answers(state).containsKey(p)).toList();
            case "VOTE" -> activePlayers(state).stream()
                    .filter(p -> !votes(state).containsKey(p)).toList();
            default -> List.of();
        };
    }

    @Override
    public boolean onPhaseTimeout(Map<String, Object> state) {
        if (StateUtil.finished(state)) return false;
        switch (phase(state)) {
            case "ANSWER" -> toVote(state);
            case "VOTE" -> toResults(state);
            case "RESULTS" -> {
                int round = (Integer) state.get("round");
                if (round >= (Integer) state.get("totalRounds")) finishGame(state);
                else startRound(state, round + 1);
            }
            default -> { return false; }
        }
        return true;
    }

    @Override
    public boolean onPlayerLeft(Map<String, Object> state, String playerId) {
        List<String> inactive = inactive(state);
        if (inactive.contains(playerId)) return false;
        inactive.add(playerId);
        // Their submitted answer stays; phases just stop waiting for them.
        maybeAdvance(state);
        return true;
    }

    @Override
    public boolean onPlayerRejoined(Map<String, Object> state, String playerId) {
        return inactive(state).remove(playerId);
    }

    // ---------- phases ----------

    private void startRound(Map<String, Object> state, int round) {
        List<Integer> used = usedQuestions(state);
        List<Integer> fresh = new ArrayList<>();
        for (int i = 0; i < PunchlineQuestions.ALL.size(); i++) {
            if (!used.contains(i)) fresh.add(i);
        }
        int idx = fresh.get(random.nextInt(fresh.size()));
        used.add(idx);
        PunchlineQuestions.Question q = PunchlineQuestions.ALL.get(idx);
        state.put("round", round);
        state.put("question", q.text());
        state.put("category", q.category());
        state.put("_answers", new LinkedHashMap<String, String>());
        state.put("_votes", new LinkedHashMap<String, String>());
        state.put("_answerOrder", new ArrayList<String>());
        state.put("_answerIds", new LinkedHashMap<String, String>());
        state.put("submittedCount", 0);
        state.put("votedCount", 0);
        state.put("results", List.of());
        state.put("lastEvent", "Round " + round + " — answer the question!");
        setPhase(state, "ANSWER", answerMs);
    }

    private void toVote(Map<String, Object> state) {
        Map<String, String> answers = answers(state);
        if (answers.isEmpty()) {
            state.put("lastEvent", "Nobody answered that one");
            toResults(state);
            return;
        }
        List<String> order = new ArrayList<>(answers.keySet());
        // Fisher-Yates with the plugin random (seeded in tests).
        for (int i = order.size() - 1; i > 0; i--) {
            int j = random.nextInt(i + 1);
            order.set(i, order.set(j, order.get(i)));
        }
        Map<String, String> ids = new LinkedHashMap<>();
        for (int i = 0; i < order.size(); i++) ids.put(order.get(i), "a" + (i + 1));
        state.put("_answerOrder", order);
        state.put("_answerIds", ids);
        state.put("lastEvent", "Answers are in — vote for the funniest!");
        setPhase(state, "VOTE", voteMs);
        // Degenerate: every active player is the sole author — nobody can vote.
        if (pendingActors(state).stream()
                .allMatch(p -> answers.size() == 1 && answers.containsKey(p))) {
            toResults(state);
        }
    }

    private void toResults(Map<String, Object> state) {
        Map<String, String> answers = answers(state);
        Map<String, String> ids = answerIds(state);
        Map<String, Integer> votesPerAuthor = new LinkedHashMap<>();
        for (String author : answers.keySet()) votesPerAuthor.put(author, 0);
        for (String answerId : votes(state).values()) {
            for (var e : ids.entrySet()) {
                if (e.getValue().equals(answerId)) {
                    votesPerAuthor.merge(e.getKey(), 1, Integer::sum);
                }
            }
        }
        int maxVotes = votesPerAuthor.values().stream()
                .mapToInt(Integer::intValue).max().orElse(0);
        List<Map<String, Object>> results = new ArrayList<>();
        for (var e : votesPerAuthor.entrySet()) {
            String author = e.getKey();
            int v = e.getValue();
            boolean won = maxVotes > 0 && v == maxVotes;
            int points = v + (won ? 2 : 0) + 1; // votes + winner bonus + participation
            scores(state).merge(author, points, Integer::sum);
            votesTotal(state).merge(author, v, Integer::sum);
            if (won) roundsWon(state).merge(author, 1, Integer::sum);
            Map<String, Object> row = new LinkedHashMap<>();
            row.put("authorId", author);
            row.put("text", answers.get(author));
            row.put("votes", v);
            row.put("points", points);
            row.put("winner", won);
            results.add(row);
        }
        results.sort(Comparator.comparingInt(
                (Map<String, Object> r) -> (Integer) r.get("votes")).reversed());
        state.put("results", results);
        state.put("standings", standings(state));
        state.put("lastEvent", results.isEmpty()
                ? "No answers this round"
                : "Round " + state.get("round") + " results are in!");
        setPhase(state, "RESULTS", resultsMs);
    }

    private void finishGame(Map<String, Object> state) {
        List<Map<String, Object>> table = standings(state);
        int best = table.isEmpty() ? 0 : (Integer) table.get(0).get("score");
        List<String> winners = table.stream()
                .filter(r -> (Integer) r.get("score") == best)
                .map(r -> (String) r.get("playerId")).toList();
        state.put("standings", table);
        state.put("winners", winners);
        setPhase(state, "FINAL", 0);
        // winner = sole winner or null; joint winners ride in `winners`
        // and RoomService/SocialService award each of them.
        StateUtil.finish(state, winners.size() == 1 ? winners.get(0) : null,
                winners.size() > 1 ? "Joint winners!" : "We have a winner!");
    }

    private void maybeAdvance(Map<String, Object> state) {
        switch (phase(state)) {
            case "ANSWER" -> {
                if (allActiveActed(state, answers(state).keySet())) toVote(state);
            }
            case "VOTE" -> {
                if (allActiveActed(state, votes(state).keySet())) toResults(state);
            }
            default -> { }
        }
    }

    private void setPhase(Map<String, Object> state, String phase, long durationMs) {
        state.put("phase", phase);
        state.put("phaseDurationMs", durationMs);
        state.put("phaseDeadline", durationMs > 0 ? clock.getAsLong() + durationMs : 0L);
        int seq = state.get("phaseSeq") instanceof Number n ? n.intValue() : 0;
        state.put("phaseSeq", seq + 1);
    }

    // ---------- per-viewer public state ----------

    @Override
    public Map<String, Object> publicState(Map<String, Object> state, String viewerId) {
        if (state == null) return null;
        Map<String, Object> view = new LinkedHashMap<>();
        for (var e : state.entrySet()) {
            if (!e.getKey().startsWith("_")) view.put(e.getKey(), e.getValue());
        }
        Map<String, String> answers = answers(state);
        view.put("playerCount", activePlayers(state).size());
        view.put("myAnswerSubmitted", viewerId != null && answers.containsKey(viewerId));
        view.put("myAnswer", viewerId == null ? null : answers.get(viewerId));
        view.put("myVoteAnswerId", viewerId == null ? null : votes(state).get(viewerId));
        // Anonymous answers for voting: opaque id + text only, shuffled
        // order, viewer's own answer omitted. Authors never included here.
        List<Map<String, Object>> anonymous = new ArrayList<>();
        if ("VOTE".equals(phase(state))) {
            for (String author : answerOrder(state)) {
                if (author.equals(viewerId)) continue;
                anonymous.add(Map.of(
                        "id", answerIds(state).get(author),
                        "text", answers.get(author)));
            }
        }
        view.put("answers", anonymous);
        return view;
    }

    // ---------- helpers ----------

    private String botAnswer(Map<String, Object> state) {
        List<String> pool = new ArrayList<>(PunchlineBotAnswers.BY_CATEGORY
                .getOrDefault((String) state.get("category"), List.of()));
        pool.addAll(PunchlineBotAnswers.GENERIC);
        List<String> unused = pool.stream()
                .filter(a -> !answers(state).containsValue(a)).toList();
        List<String> from = unused.isEmpty() ? pool : unused;
        return from.get(random.nextInt(from.size()));
    }

    private List<Map<String, Object>> standings(Map<String, Object> state) {
        List<Map<String, Object>> table = new ArrayList<>();
        for (String pid : StateUtil.players(state)) {
            Map<String, Object> row = new LinkedHashMap<>();
            row.put("playerId", pid);
            row.put("score", scores(state).getOrDefault(pid, 0));
            row.put("roundsWon", roundsWon(state).getOrDefault(pid, 0));
            row.put("totalVotes", votesTotal(state).getOrDefault(pid, 0));
            table.add(row);
        }
        table.sort(Comparator.comparingInt(
                (Map<String, Object> r) -> (Integer) r.get("score")).reversed());
        return table;
    }

    private boolean allActiveActed(Map<String, Object> state,
                                   java.util.Set<String> acted) {
        List<String> active = activePlayers(state);
        return !active.isEmpty() && acted.containsAll(active);
    }

    private List<String> activePlayers(Map<String, Object> state) {
        List<String> inactive = inactive(state);
        return StateUtil.players(state).stream()
                .filter(p -> !inactive.contains(p)).toList();
    }

    private static Map<String, Integer> zeroMap(List<String> ids) {
        Map<String, Integer> m = new LinkedHashMap<>();
        for (String id : ids) m.put(id, 0);
        return m;
    }

    private static String phase(Map<String, Object> s) { return (String) s.get("phase"); }

    @SuppressWarnings("unchecked")
    private static Map<String, String> answers(Map<String, Object> s) {
        return (Map<String, String>) s.get("_answers");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, String> votes(Map<String, Object> s) {
        return (Map<String, String>) s.get("_votes");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, String> answerIds(Map<String, Object> s) {
        return (Map<String, String>) s.get("_answerIds");
    }

    @SuppressWarnings("unchecked")
    private static List<String> answerOrder(Map<String, Object> s) {
        return (List<String>) s.get("_answerOrder");
    }

    @SuppressWarnings("unchecked")
    private static List<String> inactive(Map<String, Object> s) {
        return (List<String>) s.get("_inactive");
    }

    @SuppressWarnings("unchecked")
    private static List<Integer> usedQuestions(Map<String, Object> s) {
        return (List<Integer>) s.get("_usedQuestions");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Integer> scores(Map<String, Object> s) {
        return (Map<String, Integer>) s.get("_scores");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Integer> votesTotal(Map<String, Object> s) {
        return (Map<String, Integer>) s.get("_votesTotal");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Integer> roundsWon(Map<String, Object> s) {
        return (Map<String, Integer>) s.get("_roundsWon");
    }
}
