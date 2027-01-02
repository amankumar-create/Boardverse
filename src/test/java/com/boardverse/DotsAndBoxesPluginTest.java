package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.DotsAndBoxesPlugin;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class DotsAndBoxesPluginTest {

    private final DotsAndBoxesPlugin game = new DotsAndBoxesPlugin();

    // Edge ids mirror the plugin encoding: h 0..19, v 20..39.
    private static int h(int row, int col) { return row * 4 + col; }
    private static int v(int row, int col) { return 20 + row * 5 + col; }

    @SuppressWarnings("unchecked")
    private List<Integer> intList(Map<String, Object> state, String key) {
        return (List<Integer>) state.get(key);
    }

    private void move(Map<String, Object> state, String player, int edge) {
        game.applyMove(state, player, Map.of("edge", edge));
    }

    /** Claim every edge except {@code open}, crediting boxes to seats. */
    private Map<String, Object> nearlyFinished(List<String> players,
                                               List<Integer> boxOwners,
                                               int openEdge, int turn) {
        Map<String, Object> state = game.initialState(players);
        List<Integer> edges = intList(state, "edges");
        for (int i = 0; i < edges.size(); i++) edges.set(i, 0);
        edges.set(openEdge, -1);
        List<Integer> boxes = intList(state, "boxes");
        List<Integer> scores = new ArrayList<>();
        for (int i = 0; i < players.size(); i++) scores.add(0);
        for (int i = 0; i < boxes.size(); i++) {
            boxes.set(i, boxOwners.get(i));
            if (boxOwners.get(i) >= 0) {
                scores.set(boxOwners.get(i), scores.get(boxOwners.get(i)) + 1);
            }
        }
        state.put("scores", scores);
        state.put("turn", turn);
        return state;
    }

    @Test
    void initialStateIsEmptyFourByFour() {
        Map<String, Object> state = game.initialState(List.of("a", "b", "c"));
        assertEquals(2, game.minPlayers());
        assertEquals(4, game.maxPlayers());
        assertEquals(40, intList(state, "edges").size());
        assertEquals(16, intList(state, "boxes").size());
        assertTrue(intList(state, "edges").stream().allMatch(e -> e == -1));
        assertTrue(intList(state, "boxes").stream().allMatch(b -> b == -1));
        assertEquals(List.of(0, 0, 0), state.get("scores"));
        assertEquals(List.of(), state.get("winners"));
        assertNull(state.get("lastEdge"));
        assertEquals(0, ((Number) state.get("moveSeq")).intValue());
    }

    @Test
    void claimingAnEdgeHandsTurnOver() {
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        move(state, "a", h(0, 0));
        assertEquals(0, intList(state, "edges").get(h(0, 0)));
        assertEquals(h(0, 0), state.get("lastEdge"));
        assertEquals(0, state.get("lastEdgeSeat"));
        assertEquals(List.of(), state.get("lastCompleted"));
        assertEquals(Boolean.FALSE, state.get("extraTurn"));
        assertEquals(1, ((Number) state.get("turn")).intValue());
        assertEquals(1, ((Number) state.get("moveSeq")).intValue());
        assertEquals(List.of(0, 0), state.get("scores"));
    }

    @Test
    void completingABoxScoresAndGrantsExtraTurn() {
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        move(state, "a", h(0, 0)); // top of box 0
        move(state, "b", h(1, 0)); // bottom
        move(state, "a", v(0, 0)); // left
        move(state, "b", h(0, 3)); // elsewhere
        move(state, "a", v(0, 1)); // right: completes box 0
        assertEquals(0, intList(state, "boxes").get(0));
        assertEquals(List.of(1, 0), state.get("scores"));
        assertEquals(List.of(0), state.get("lastCompleted"));
        assertEquals(Boolean.TRUE, state.get("extraTurn"));
        assertEquals(0, ((Number) state.get("turn")).intValue(),
                "box claim keeps the turn with the mover");
        // And the extra turn is real: a moves again, b still cannot.
        assertThrows(IllegalMoveException.class, () -> move(state, "b", h(2, 2)));
        move(state, "a", h(2, 2));
        assertEquals(1, ((Number) state.get("turn")).intValue());
    }

    @Test
    void oneEdgeCanCompleteTwoBoxes() {
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        // Boxes 0 and 1 share vertical edge v(0,1); claim their other
        // six edges between the two players, then a takes the shared one.
        move(state, "a", h(0, 0));
        move(state, "b", h(1, 0));
        move(state, "a", v(0, 0));
        move(state, "b", h(0, 1));
        move(state, "a", h(1, 1));
        move(state, "b", v(0, 2));
        move(state, "a", v(0, 1)); // completes both boxes at once
        assertEquals(List.of(0, 1), state.get("lastCompleted"));
        assertEquals(0, intList(state, "boxes").get(0));
        assertEquals(0, intList(state, "boxes").get(1));
        assertEquals(List.of(2, 0), state.get("scores"));
        assertEquals(Boolean.TRUE, state.get("extraTurn"));
        assertEquals(0, ((Number) state.get("turn")).intValue());
    }

    @Test
    void illegalMovesAreRejectedWithoutMutating() {
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        move(state, "a", h(0, 0));
        List<Integer> edgesBefore = new ArrayList<>(intList(state, "edges"));
        assertThrows(IllegalMoveException.class, () -> move(state, "a", h(0, 1)),
                "wrong turn");
        assertThrows(IllegalMoveException.class, () -> move(state, "b", h(0, 0)),
                "duplicate edge");
        assertThrows(IllegalMoveException.class, () -> move(state, "b", 40),
                "out of range");
        assertThrows(IllegalMoveException.class, () -> move(state, "b", -1),
                "negative");
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "b", Map.of()), "missing edge");
        assertEquals(edgesBefore, intList(state, "edges"));
        assertEquals(List.of(0, 0), state.get("scores"));
        assertEquals(1, ((Number) state.get("moveSeq")).intValue());
        assertEquals(1, ((Number) state.get("turn")).intValue());
    }

    @Test
    void lastEdgeEndsGameWithSoleWinner() {
        // 15 boxes owned (a 8, b 7), box 15 open on its right edge;
        // b completes it: 8-8 would tie, so give a 9 first: a 9, b 6,
        // b takes the last: 9-7, a wins outright.
        List<Integer> owners = new ArrayList<>();
        for (int i = 0; i < 9; i++) owners.add(0);
        for (int i = 0; i < 6; i++) owners.add(1);
        owners.add(-1);
        Map<String, Object> state =
                nearlyFinished(List.of("a", "b"), owners, v(3, 4), 1);
        move(state, "b", v(3, 4));
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals(List.of(9, 7), state.get("scores"));
        assertEquals("a", state.get("winner"));
        assertEquals(List.of("a"), state.get("winners"));
        assertEquals(Boolean.FALSE, state.get("extraTurn"),
                "no extra turn once the board is full");
        assertThrows(IllegalMoveException.class, () -> move(state, "b", h(0, 0)),
                "finished game rejects moves");
    }

    @Test
    void tiedTopScoreIsJointWinnersButFullTieIsDraw() {
        // 4P: a 6, b 5, c 4, box 15 open; b completes it -> 6-6-4-0,
        // a and b share the top: joint winners, no sole winner.
        List<Integer> owners = new ArrayList<>();
        for (int i = 0; i < 6; i++) owners.add(0);
        for (int i = 0; i < 5; i++) owners.add(1);
        for (int i = 0; i < 4; i++) owners.add(2);
        owners.add(-1);
        Map<String, Object> joint =
                nearlyFinished(List.of("a", "b", "c", "d"), owners, v(3, 4), 1);
        move(joint, "b", v(3, 4));
        assertEquals(Boolean.TRUE, joint.get("finished"));
        assertEquals(List.of(6, 6, 4, 0), joint.get("scores"));
        assertNull(joint.get("winner"));
        assertEquals(List.of("a", "b"), joint.get("winners"));

        // 2P: a 8, b 7, b takes the last box -> 8-8, everyone tied: draw.
        List<Integer> drawOwners = new ArrayList<>();
        for (int i = 0; i < 8; i++) drawOwners.add(0);
        for (int i = 0; i < 7; i++) drawOwners.add(1);
        drawOwners.add(-1);
        Map<String, Object> draw =
                nearlyFinished(List.of("a", "b"), drawOwners, v(3, 4), 1);
        move(draw, "b", v(3, 4));
        assertEquals(Boolean.TRUE, draw.get("finished"));
        assertEquals(List.of(8, 8), draw.get("scores"));
        assertNull(draw.get("winner"));
        assertEquals(List.of(), draw.get("winners"), "full tie is a draw");
        assertTrue(((String) draw.get("lastEvent")).startsWith("Draw"));
    }

    @Test
    void botTakesCompletingEdge() {
        Map<String, Object> state = game.initialState(List.of("human", "bot"));
        // Box 0 has three sides; only v(0,1) completes it.
        intList(state, "edges").set(h(0, 0), 0);
        intList(state, "edges").set(h(1, 0), 1);
        intList(state, "edges").set(v(0, 0), 0);
        state.put("turn", 1);
        Map<String, Object> move = game.botMove(state, "bot");
        assertEquals(v(0, 1), ((Number) move.get("edge")).intValue());
    }

    @Test
    void botAvoidsGivingAwayABoxWhenSafeMoveExists() {
        Map<String, Object> state = game.initialState(List.of("human", "bot"));
        // Box 5 (row 1, col 1) has two sides; either of its open edges
        // would make it three-sided and hand it over. Safe edges abound.
        intList(state, "edges").set(h(1, 1), 0); // top of box 5
        intList(state, "edges").set(v(1, 1), 0); // left of box 5
        state.put("turn", 1);
        int edge = ((Number) game.botMove(state, "bot").get("edge")).intValue();
        assertNotEquals(h(2, 1), edge, "bottom of box 5 gives it away");
        assertNotEquals(v(1, 2), edge, "right of box 5 gives it away");
    }

    @Test
    void botOpensChainFromTheEndWhenForced() {
        // Top row is a chain of four two-sided boxes (tops and bottoms
        // claimed, every vertical open); everything else is claimed.
        // Any move gives the chain away, but an end vertical leaves
        // only one three-sided box while an internal one leaves two,
        // so the bot must open from an end.
        Map<String, Object> state = game.initialState(List.of("human", "bot"));
        List<Integer> edges = intList(state, "edges");
        for (int i = 0; i < edges.size(); i++) edges.set(i, 0);
        for (int col = 0; col <= 4; col++) edges.set(v(0, col), -1);
        state.put("turn", 1);
        int edge = ((Number) game.botMove(state, "bot").get("edge")).intValue();
        assertTrue(edge == v(0, 0) || edge == v(0, 4),
                "bot opens the chain from an end, not the middle: " + edge);
    }

    @Test
    void botDelayIsAtLeastOneSecond() {
        for (int i = 0; i < 50; i++) {
            assertTrue(game.botDelayMillis(Map.of(), "bot") >= 1_000);
        }
    }

    @Test
    void botVsBotFullGamesCompleteTwoAndFourPlayers() {
        for (List<String> players : List.of(
                List.of("bot-a", "bot-b"),
                List.of("bot-a", "bot-b", "bot-c", "bot-d"))) {
            Map<String, Object> state = game.initialState(players);
            int guard = 0;
            while (!Boolean.TRUE.equals(state.get("finished")) && guard++ < 100) {
                @SuppressWarnings("unchecked")
                List<String> seats = (List<String>) state.get("players");
                String current = seats.get(((Number) state.get("turn")).intValue());
                Map<String, Object> move = game.botMove(state, current);
                int edge = ((Number) move.get("edge")).intValue();
                assertEquals(-1, intList(state, "edges").get(edge),
                        "bot move must claim an unclaimed edge");
                game.applyMove(state, current, move); // must never throw
            }
            assertEquals(Boolean.TRUE, state.get("finished"),
                    players.size() + "P bot game must terminate");
            assertEquals(40, guard, "exactly one move per edge");
            assertEquals(40, ((Number) state.get("moveSeq")).intValue());
            assertTrue(intList(state, "edges").stream().noneMatch(e -> e == -1));
            assertTrue(intList(state, "boxes").stream().noneMatch(b -> b == -1));
            List<Integer> scores = intList(state, "scores");
            assertEquals(16, scores.stream().mapToInt(Integer::intValue).sum());
            for (int seat = 0; seat < players.size(); seat++) {
                int owned = 0;
                for (int owner : intList(state, "boxes")) {
                    if (owner == seat) owned++;
                }
                assertEquals(owned, scores.get(seat),
                        "score matches owned boxes for seat " + seat);
            }
            int best = scores.stream().mapToInt(Integer::intValue).max().orElse(0);
            @SuppressWarnings("unchecked")
            List<String> winners = (List<String>) state.get("winners");
            for (String winner : winners) {
                assertEquals(best, scores.get(players.indexOf(winner)));
            }
            if (winners.size() == 1) {
                assertEquals(winners.get(0), state.get("winner"));
            } else {
                assertNull(state.get("winner"));
            }
        }
    }
}
