package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.ReversiPlugin;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class ReversiPluginTest {

    private final ReversiPlugin game = new ReversiPlugin();

    @SuppressWarnings("unchecked")
    private List<Integer> board(Map<String, Object> state) {
        return (List<Integer>) state.get("board");
    }

    @SuppressWarnings("unchecked")
    private List<Integer> intList(Map<String, Object> state, String key) {
        return (List<Integer>) state.get(key);
    }

    private Map<String, Object> stateWithBoard(List<Integer> cells, int turn) {
        Map<String, Object> state = game.initialState(List.of("black", "white"));
        List<Integer> board = board(state);
        for (int i = 0; i < 64; i++) board.set(i, cells.get(i));
        state.put("turn", turn);
        return state;
    }

    private List<Integer> filled(int disc) {
        List<Integer> cells = new ArrayList<>();
        for (int i = 0; i < 64; i++) cells.add(disc);
        return cells;
    }

    @Test
    void initialPositionHasFourLegalMovesForBlack() {
        Map<String, Object> state = game.initialState(List.of("black", "white"));
        assertEquals(List.of(2, 2), state.get("scores"));
        assertEquals(List.of(19, 26, 37, 44), state.get("legalMoves"));
        assertEquals(0, ((Number) state.get("turn")).intValue());
        assertEquals(0, ((Number) state.get("moveSeq")).intValue());
        assertNull(state.get("lastMove"));
        // Centre four: white main diagonal, black off-diagonal.
        assertEquals(2, board(state).get(27));
        assertEquals(1, board(state).get(28));
        assertEquals(1, board(state).get(35));
        assertEquals(2, board(state).get(36));
    }

    @Test
    void moveFlipsAndHandsTurnOverWithFreshLegalMoves() {
        Map<String, Object> state = game.initialState(List.of("black", "white"));
        game.applyMove(state, "black", Map.of("cell", 19)); // d3 flips d4
        assertEquals(1, board(state).get(19));
        assertEquals(1, board(state).get(27), "outflanked white disc flips");
        assertEquals(List.of(4, 1), state.get("scores"));
        assertEquals(List.of(27), state.get("flipped"));
        assertEquals(19, state.get("lastMove"));
        assertEquals(1, ((Number) state.get("moveSeq")).intValue());
        assertEquals(1, ((Number) state.get("turn")).intValue());
        assertFalse(intList(state, "legalMoves").isEmpty());
        assertEquals(Boolean.FALSE, state.get("passed"));
    }

    @Test
    void multiDirectionFlipFlipsEveryOutflankedLine() {
        List<Integer> cells = filled(0);
        // Black to play centre (3,3)=27; white neighbours right, below and
        // diagonal, each bracketed by a black disc.
        cells.set(28, 2); cells.set(29, 1);   // right
        cells.set(35, 2); cells.set(43, 1);   // below
        cells.set(36, 2); cells.set(45, 1);   // diagonal
        Map<String, Object> state = stateWithBoard(cells, 0);
        game.applyMove(state, "black", Map.of("cell", 27));
        assertEquals(List.of(28, 35, 36), state.get("flipped"));
        for (int cell : List.of(27, 28, 35, 36)) {
            assertEquals(1, board(state).get(cell));
        }
        assertEquals(List.of(7, 0), state.get("scores"));
    }

    @Test
    void illegalMovesAreRejectedWithoutMutating() {
        Map<String, Object> state = game.initialState(List.of("black", "white"));
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "white", Map.of("cell", 19))); // wrong turn
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "black", Map.of("cell", 27))); // occupied
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "black", Map.of("cell", 0))); // flips nothing
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "black", Map.of("cell", 64))); // out of range
        assertEquals(List.of(2, 2), state.get("scores"));
        assertEquals(0, ((Number) state.get("moveSeq")).intValue());
    }

    @Test
    void opponentWithNoLegalMovePassesAutomatically() {
        // All black except white at 1 and 62, empties at 0 and 61.
        // Black plays 0 (flips 1); white then has no move anywhere, so
        // black goes again and can take 61 (flipping 62) to finish.
        List<Integer> cells = filled(1);
        cells.set(0, 0);
        cells.set(1, 2);
        cells.set(61, 0);
        cells.set(62, 2);
        Map<String, Object> state = stateWithBoard(cells, 0);

        game.applyMove(state, "black", Map.of("cell", 0));
        assertEquals(Boolean.FALSE, state.get("finished"));
        assertEquals(Boolean.TRUE, state.get("passed"));
        assertEquals("No moves — pass", state.get("lastEvent"));
        assertEquals(0, ((Number) state.get("turn")).intValue(),
                "pass keeps the turn with the mover");
        assertEquals(List.of(61), state.get("legalMoves"));

        game.applyMove(state, "black", Map.of("cell", 61));
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals("black", state.get("winner"));
        assertEquals(List.of(64, 0), state.get("scores"));
    }

    @Test
    void gameEndsWhenNeitherSideCanMoveEvenWithEmptiesLeft() {
        // Black plays 0 (flips 1); the only empty left (62) flips nothing
        // for either side (white at 63 has no bracket), so it ends 62-1.
        List<Integer> cells = filled(1);
        cells.set(0, 0);
        cells.set(1, 2);
        cells.set(62, 0);
        cells.set(63, 2);
        Map<String, Object> state = stateWithBoard(cells, 0);

        game.applyMove(state, "black", Map.of("cell", 0));
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals("black", state.get("winner"));
        assertEquals(List.of(62, 1), state.get("scores"));
        assertEquals(List.of(), state.get("legalMoves"));
    }

    @Test
    void fullBoardDrawHasNoWinner() {
        // 30 black (cells 2..31), 33 white, empty 0. Black plays 0 and
        // flips cell 1: 32-32 on a full board.
        List<Integer> cells = filled(2);
        for (int i = 2; i <= 31; i++) cells.set(i, 1);
        cells.set(0, 0);
        Map<String, Object> state = stateWithBoard(cells, 0);

        game.applyMove(state, "black", Map.of("cell", 0));
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertNull(state.get("winner"));
        assertEquals(List.of(32, 32), state.get("scores"));
        assertTrue(((String) state.get("lastEvent")).startsWith("Draw"));
    }

    @Test
    void botTakesAnAvailableCorner() {
        List<Integer> cells = filled(0);
        // White (bot) can take corner 0: black at 1 bracketed by white 2.
        cells.set(1, 1);
        cells.set(2, 2);
        // A tempting greedy flip elsewhere: white at 37 flips 28/29... set
        // up black 28,29 with white 30 so 27 flips two.
        cells.set(28, 1);
        cells.set(29, 1);
        cells.set(30, 2);
        Map<String, Object> state = stateWithBoard(cells, 1);
        Map<String, Object> move = game.botMove(state, "white");
        assertEquals(0, ((Number) move.get("cell")).intValue());
    }

    @Test
    void botDelayIsAtLeastOneSecond() {
        for (int i = 0; i < 50; i++) {
            assertTrue(game.botDelayMillis(Map.of(), "bot") >= 1_000);
        }
    }

    @Test
    void botVsBotFullGameCompletesWithValidFinalBoard() {
        Map<String, Object> state = game.initialState(List.of("bot-a", "bot-b"));
        int guard = 0;
        while (!Boolean.TRUE.equals(state.get("finished")) && guard++ < 200) {
            @SuppressWarnings("unchecked")
            List<String> players = (List<String>) state.get("players");
            String current = players.get(((Number) state.get("turn")).intValue());
            assertFalse(intList(state, "legalMoves").isEmpty(),
                    "side to move must always have a move (pass is automatic)");
            Map<String, Object> move = game.botMove(state, current);
            assertTrue(intList(state, "legalMoves")
                            .contains(((Number) move.get("cell")).intValue()),
                    "bot move must be legal");
            game.applyMove(state, current, move); // must never throw
        }
        assertEquals(Boolean.TRUE, state.get("finished"), "bot game must terminate");
        List<Integer> scores = intList(state, "scores");
        int black = 0, white = 0;
        for (int c : board(state)) {
            if (c == 1) black++;
            else if (c == 2) white++;
        }
        assertEquals(List.of(black, white), scores);
        assertTrue(black + white > 4 && black + white <= 64);
        if (black == white) {
            assertNull(state.get("winner"));
        } else {
            assertEquals(black > white ? "bot-a" : "bot-b", state.get("winner"));
        }
        assertEquals(guard, ((Number) state.get("moveSeq")).intValue(),
                "one moveSeq bump per applied move");
    }
}
