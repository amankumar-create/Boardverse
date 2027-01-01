package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.PunchlinePlugin;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.concurrent.atomic.AtomicLong;

import static org.junit.jupiter.api.Assertions.*;

class PunchlinePluginTest {

    private final AtomicLong now = new AtomicLong(1_000_000);

    private PunchlinePlugin plugin() {
        return new PunchlinePlugin(new Random(42), now::get, 60_000, 30_000, 8_000);
    }

    private Map<String, Object> game(PunchlinePlugin p, int rounds, String... players) {
        return p.initialState(List.of(players), Map.of("rounds", rounds));
    }

    private void submit(PunchlinePlugin p, Map<String, Object> s, String pid, String text) {
        p.applyMove(s, pid, Map.of("action", "submit", "text", text));
    }

    @SuppressWarnings("unchecked")
    private List<Map<String, Object>> answersFor(PunchlinePlugin p,
                                                 Map<String, Object> s, String viewer) {
        return (List<Map<String, Object>>) p.publicState(s, viewer).get("answers");
    }

    private String answerIdOf(PunchlinePlugin p, Map<String, Object> s,
                              String viewer, String text) {
        return answersFor(p, s, viewer).stream()
                .filter(a -> text.equals(a.get("text")))
                .map(a -> (String) a.get("id")).findFirst().orElseThrow();
    }

    @Test
    void fullRoundFlowScoringAndAuthorReveal() {
        var p = plugin();
        var s = game(p, 1, "1", "2", "3", "4");
        assertEquals("ANSWER", s.get("phase"));
        submit(p, s, "1", "alpha");
        submit(p, s, "2", "bravo");
        submit(p, s, "3", "charlie");
        assertEquals("ANSWER", s.get("phase"), "waits for 4th player");
        submit(p, s, "4", "delta");
        assertEquals("VOTE", s.get("phase"), "all submitted advances early");

        // 2,3,4 vote alpha; 1 votes bravo -> alpha 3 votes
        String alpha = answerIdOf(p, s, "2", "alpha");
        String bravo = answerIdOf(p, s, "1", "bravo");
        p.applyMove(s, "2", Map.of("action", "vote", "answerId", alpha));
        p.applyMove(s, "3", Map.of("action", "vote", "answerId", alpha));
        p.applyMove(s, "4", Map.of("action", "vote", "answerId", alpha));
        assertEquals("VOTE", s.get("phase"));
        p.applyMove(s, "1", Map.of("action", "vote", "answerId", bravo));
        assertEquals("RESULTS", s.get("phase"), "all voted advances early");

        @SuppressWarnings("unchecked")
        var results = (List<Map<String, Object>>) s.get("results");
        assertEquals("1", results.get(0).get("authorId"), "author revealed in results");
        assertEquals(3, results.get(0).get("votes"));
        assertEquals(3 + 2 + 1, results.get(0).get("points"), "votes+bonus+participation");
        assertEquals(true, results.get(0).get("winner"));

        now.addAndGet(8_000);
        assertTrue(p.onPhaseTimeout(s));
        assertEquals("FINAL", s.get("phase"));
        assertEquals(true, s.get("finished"));
        assertEquals("1", s.get("winner"));
        assertEquals(List.of("1"), s.get("winners"));
    }

    @Test
    void voteStateIsAnonymousAndExcludesOwnAnswer() {
        var p = plugin();
        var s = game(p, 5, "1", "2", "3");
        submit(p, s, "1", "mine");
        submit(p, s, "2", "theirs");
        submit(p, s, "3", "other");
        var view = p.publicState(s, "1");
        var answers = answersFor(p, s, "1");
        assertEquals(2, answers.size(), "own answer excluded");
        assertTrue(answers.stream().noneMatch(a -> "mine".equals(a.get("text"))));
        for (var a : answers) {
            assertEquals(java.util.Set.of("id", "text"), a.keySet(),
                    "no author fields during voting");
        }
        assertTrue(view.keySet().stream().noneMatch(k -> k.startsWith("_")),
                "server-only keys never broadcast");
        assertEquals(true, view.get("myAnswerSubmitted"));
        // Null viewer (generic broadcast) is also safe.
        assertEquals(3, answersFor(p, s, null).size());
        assertTrue(answersFor(p, s, null).stream()
                .allMatch(a -> a.keySet().equals(java.util.Set.of("id", "text"))));
    }

    @Test
    void ownVoteDuplicateAndInvalidMovesRejected() {
        var p = plugin();
        var s = game(p, 5, "1", "2", "3");
        assertThrows(IllegalMoveException.class, () -> submit(p, s, "1", "  "));
        assertThrows(IllegalMoveException.class,
                () -> submit(p, s, "1", "x".repeat(151)));
        submit(p, s, "1", "one");
        assertThrows(IllegalMoveException.class, () -> submit(p, s, "1", "again"),
                "answers immutable / one per player");
        submit(p, s, "2", "two");
        submit(p, s, "3", "three");
        String mine = answerIdOf(p, s, "2", "one");
        assertThrows(IllegalMoveException.class,
                () -> p.applyMove(s, "1", Map.of("action", "vote", "answerId", mine)),
                "cannot vote own answer");
        String two = answerIdOf(p, s, "1", "two");
        p.applyMove(s, "1", Map.of("action", "vote", "answerId", two));
        assertThrows(IllegalMoveException.class,
                () -> p.applyMove(s, "1", Map.of("action", "vote", "answerId", two)),
                "votes immutable / one per player");
        assertThrows(IllegalMoveException.class,
                () -> p.applyMove(s, "2", Map.of("action", "vote", "answerId", "nope")));
    }

    @Test
    void tieIsSharedWinAndBothGetBonus() {
        var p = plugin();
        var s = game(p, 1, "1", "2", "3", "4");
        submit(p, s, "1", "alpha");
        submit(p, s, "2", "bravo");
        submit(p, s, "3", "charlie");
        submit(p, s, "4", "delta");
        // alpha and bravo get 2 votes each
        p.applyMove(s, "2", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "2", "alpha")));
        p.applyMove(s, "3", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "3", "alpha")));
        p.applyMove(s, "1", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "1", "bravo")));
        p.applyMove(s, "4", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "4", "bravo")));
        @SuppressWarnings("unchecked")
        var results = (List<Map<String, Object>>) s.get("results");
        var winners = results.stream().filter(r -> (Boolean) r.get("winner")).toList();
        assertEquals(2, winners.size(), "shared win");
        assertTrue(winners.stream().allMatch(r -> (Integer) r.get("points") == 2 + 2 + 1));
    }

    @Test
    void timersSkipNonSubmittersWhoCanStillVoteWithoutParticipation() {
        var p = plugin();
        var s = game(p, 1, "1", "2", "3");
        submit(p, s, "1", "alpha");
        submit(p, s, "2", "bravo");
        now.addAndGet(60_000);
        assertTrue(p.onPhaseTimeout(s), "answer deadline advances phase");
        assertEquals("VOTE", s.get("phase"));
        // Player 3 skipped answering but may vote.
        p.applyMove(s, "3", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "3", "alpha")));
        p.applyMove(s, "1", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "1", "bravo")));
        p.applyMove(s, "2", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "2", "alpha")));
        assertEquals("RESULTS", s.get("phase"));
        @SuppressWarnings("unchecked")
        var standings = (List<Map<String, Object>>) s.get("standings");
        var p3 = standings.stream().filter(r -> "3".equals(r.get("playerId")))
                .findFirst().orElseThrow();
        assertEquals(0, p3.get("score"), "no participation point for skipped player");
    }

    @Test
    void questionsNeverRepeatWithinSession() {
        var p = plugin();
        var s = game(p, 10, "1", "2", "3");
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (int round = 0; round < 10; round++) {
            assertTrue(seen.add((String) s.get("question")),
                    "question repeated: " + s.get("question"));
            // Nobody answers: timeouts walk ANSWER -> RESULTS -> next/FINAL.
            p.onPhaseTimeout(s);
            assertEquals("RESULTS", s.get("phase"));
            p.onPhaseTimeout(s);
        }
        assertEquals("FINAL", s.get("phase"));
        assertEquals(10, seen.size());
    }

    @Test
    void finalRankingsAndJointWinners() {
        var p = plugin();
        var s = game(p, 1, "1", "2", "3", "4");
        submit(p, s, "1", "alpha");
        submit(p, s, "2", "bravo");
        submit(p, s, "3", "charlie");
        submit(p, s, "4", "delta");
        p.applyMove(s, "2", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "2", "alpha")));
        p.applyMove(s, "3", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "3", "alpha")));
        p.applyMove(s, "1", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "1", "bravo")));
        p.applyMove(s, "4", Map.of("action", "vote",
                "answerId", answerIdOf(p, s, "4", "bravo")));
        p.onPhaseTimeout(s); // RESULTS -> FINAL
        assertEquals("FINAL", s.get("phase"));
        assertNull(s.get("winner"), "no sole winner on a tie");
        @SuppressWarnings("unchecked")
        var winners = (List<String>) s.get("winners");
        assertEquals(java.util.Set.of("1", "2"), new java.util.HashSet<>(winners));
        @SuppressWarnings("unchecked")
        var standings = (List<Map<String, Object>>) s.get("standings");
        assertEquals(5, standings.get(0).get("score"));
        assertEquals(1, standings.get(0).get("roundsWon"));
        assertEquals(2, standings.get(0).get("totalVotes"));
    }

    @Test
    void botOnlyGameTerminates() {
        var p = plugin();
        var s = game(p, 3, "bot-1", "bot-2", "bot-3", "bot-4");
        int guard = 0;
        while (!Boolean.TRUE.equals(s.get("finished")) && guard++ < 200) {
            var pending = p.pendingActors(s);
            if (pending.isEmpty()) {
                p.onPhaseTimeout(s); // RESULTS auto-advance
            } else {
                for (String bot : pending) {
                    p.applyMove(s, bot, p.botMove(s, bot));
                }
            }
        }
        assertEquals(true, s.get("finished"));
        @SuppressWarnings("unchecked")
        var standings = (List<Map<String, Object>>) s.get("standings");
        assertEquals(4, standings.size());
        assertTrue((Integer) standings.get(0).get("score") > 0);
    }

    @Test
    void playerLeavingStopsBlockingPhaseButAnswerStays() {
        var p = plugin();
        var s = game(p, 5, "1", "2", "3");
        submit(p, s, "1", "alpha");
        submit(p, s, "2", "bravo");
        assertTrue(p.onPlayerLeft(s, "3"));
        assertEquals("VOTE", s.get("phase"), "phase advances without the leaver");
        assertEquals(2, answersFor(p, s, null).size());
        assertFalse(p.pendingActors(s).contains("3"));
    }

    @Test
    void metadataAndPoolSize() {
        var p = plugin();
        assertEquals("punchline", p.id());
        assertEquals(3, p.minPlayers());
        assertEquals(8, p.maxPlayers());
    }
}
