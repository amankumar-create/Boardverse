package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.ChessPlugin;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class ChessPluginTest {

    private final ChessPlugin game = new ChessPlugin();

    /** Fresh state with the position replaced by a FEN (turn: 0=white, 1=black). */
    private Map<String, Object> fromFen(String fen, int turn) {
        Map<String, Object> state = game.initialState(List.of("white", "black"));
        state.put("fen", fen);
        state.put("turn", turn);
        return state;
    }

    private void move(Map<String, Object> s, String player, String from, String to) {
        game.applyMove(s, player, Map.of("from", from, "to", to));
    }

    @Test
    void initialStateHasFenLegalMovesAndWhiteToMove() {
        Map<String, Object> state = game.initialState(List.of("white", "black"));
        assertTrue(((String) state.get("fen")).startsWith("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w"));
        @SuppressWarnings("unchecked")
        Map<String, List<Map<String, Object>>> legal =
                (Map<String, List<Map<String, Object>>>) state.get("legalMoves");
        assertEquals(2, legal.get("e2").size()); // e3, e4
        assertEquals(2, legal.get("g1").size()); // Nf3, Nh3
        assertFalse(legal.containsKey("e7"));    // black pieces not movable
        assertEquals("playing", state.get("status"));
    }

    @Test
    void legalMoveAdvancesTurnAndIllegalMovesAreRejected() {
        Map<String, Object> state = game.initialState(List.of("white", "black"));
        assertThrows(IllegalMoveException.class, () -> move(state, "black", "e7", "e5")); // wrong turn
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "e2", "e5")); // pawn can't jump 3
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "e1", "e2")); // own piece there
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "a3", "a4")); // empty square
        move(state, "white", "e2", "e4");
        assertEquals(1, ((Number) state.get("turn")).intValue());
        assertTrue(((String) state.get("fen")).contains(" b "));
        assertThrows(IllegalMoveException.class, () -> move(state, "black", "e7", "e4")); // blocked/too far
        move(state, "black", "e7", "e5");
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "e4", "e5")); // occupied by enemy pawn, pawns don't capture straight
    }

    @Test
    void foolsMateIsCheckmateForBlack() {
        Map<String, Object> state = game.initialState(List.of("white", "black"));
        move(state, "white", "f2", "f3");
        move(state, "black", "e7", "e5");
        move(state, "white", "g2", "g4");
        move(state, "black", "d8", "h4");
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals("black", state.get("winner"));
        assertEquals("checkmate", state.get("status"));
        assertEquals(Boolean.TRUE, state.get("check"));
        assertTrue(((Map<?, ?>) state.get("legalMoves")).isEmpty());
    }

    @Test
    void castlingWorksAndIsBlockedThroughCheck() {
        // White can castle both sides.
        Map<String, Object> state = fromFen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", 0);
        move(state, "white", "e1", "g1");
        assertTrue(((String) state.get("fen")).startsWith("r3k2r/8/8/8/8/8/8/R4RK1"));
        assertTrue(((String) state.get("lastEvent")).contains("O-O"));

        // Black rook on f8 attacks f1: kingside castle passes through check -> illegal,
        // queenside still fine.
        Map<String, Object> throughCheck = fromFen("5r2/8/8/8/8/8/8/R3K2R w KQ - 0 1", 0);
        // add black king so position is sane
        throughCheck.put("fen", "4kr2/8/8/8/8/8/8/R3K2R w KQ - 0 1");
        assertThrows(IllegalMoveException.class, () -> move(throughCheck, "white", "e1", "g1"));
        move(throughCheck, "white", "e1", "c1");
        assertTrue(((String) throughCheck.get("fen")).contains("2KR3R"));

        // Rights lost after king moves.
        Map<String, Object> noRights = fromFen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1", 0);
        move(noRights, "white", "e1", "e2");
        move(noRights, "black", "a8", "a7");
        assertThrows(IllegalMoveException.class, () -> move(noRights, "white", "e2", "g1"));
    }

    @Test
    void enPassantCaptureRemovesThePassedPawn() {
        Map<String, Object> state = game.initialState(List.of("white", "black"));
        move(state, "white", "e2", "e4");
        move(state, "black", "a7", "a6");
        move(state, "white", "e4", "e5");
        move(state, "black", "d7", "d5"); // double push beside white pawn
        move(state, "white", "e5", "d6"); // en passant
        String fen = (String) state.get("fen");
        assertTrue(fen.contains("p2P4"), fen); // white pawn on d6, black d-pawn gone
        assertEquals(List.of("p"), state.get("capturedByWhite"));
    }

    @Test
    void promotionDefaultsToQueenAndHonoursChoice() {
        Map<String, Object> state = fromFen("8/P7/8/8/8/8/k6K/8 w - - 0 1", 0);
        move(state, "white", "a7", "a8");
        assertTrue(((String) state.get("fen")).startsWith("Q7"));

        Map<String, Object> under = fromFen("8/P7/8/8/8/8/k6K/8 w - - 0 1", 0);
        game.applyMove(under, "white", Map.of("from", "a7", "to", "a8", "promotion", "n"));
        assertTrue(((String) under.get("fen")).startsWith("N7"));
        assertThrows(IllegalMoveException.class, () -> game.applyMove(
                fromFen("8/P7/8/8/8/8/k6K/8 w - - 0 1", 0), "white",
                Map.of("from", "a7", "to", "a8", "promotion", "k")));
    }

    @Test
    void stalemateAndInsufficientMaterialAreDraws() {
        // Black king h8, white Qf7 + Kg6: black to move has no legal move, not in check.
        Map<String, Object> stale = fromFen("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", 1);
        // Trigger status evaluation by making the move that creates it:
        Map<String, Object> before = fromFen("7k/8/5QK1/8/8/8/8/8 w - - 0 1", 0);
        move(before, "white", "f6", "f7");
        assertEquals(Boolean.TRUE, before.get("finished"));
        assertNull(before.get("winner"));
        assertEquals("stalemate", before.get("status"));
        assertNotNull(stale); // (position sanity only)

        Map<String, Object> bare = fromFen("8/8/4k3/8/8/3NK3/8/8 w - - 0 1", 0);
        move(bare, "white", "d3", "e5"); // K+N vs K can never mate
        assertEquals(Boolean.TRUE, bare.get("finished"));
        assertEquals("draw", bare.get("status"));
        assertNull(bare.get("winner"));
    }

    @Test
    void pinnedPieceCannotExposeKing() {
        // White knight e2 pinned by black rook e8 against king e1.
        Map<String, Object> state = fromFen("4r3/8/8/8/8/8/4N3/4K2k w - - 0 1", 0);
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "e2", "g3"));
        assertThrows(IllegalMoveException.class, () -> move(state, "white", "e2", "g1"));
    }

    @Test
    void botTakesMateInOneAndAlwaysMovesLegally() {
        // Black to move can mate with Qh4 (fool's mate pattern).
        Map<String, Object> state = game.initialState(List.of("white", "bot"));
        move(state, "white", "f2", "f3");
        move(state, "bot", "e7", "e5");
        move(state, "white", "g2", "g4");
        Map<String, Object> botMove = game.botMove(state, "bot");
        assertEquals("d8", botMove.get("from"));
        assertEquals("h4", botMove.get("to"));
        game.applyMove(state, "bot", botMove);
        assertEquals("bot", state.get("winner"));

        // Bot vs bot from start: every bot move must apply cleanly.
        Map<String, Object> self = game.initialState(List.of("b1", "b2"));
        int guard = 0;
        while (!Boolean.TRUE.equals(self.get("finished")) && guard++ < 300) {
            String current = ((List<String>) self.get("players"))
                    .get(((Number) self.get("turn")).intValue());
            game.applyMove(self, current, game.botMove(self, current));
        }
        // Either finished or a long legal game — never an exception / illegal state.
        assertTrue(guard > 20, "bot game should progress, guard=" + guard);
    }

    @Test
    void botCapturesFreeQueen() {
        // Black queen en prise to white pawn; white (bot) to move should take it.
        Map<String, Object> state = fromFen("4k3/8/8/3q4/4P3/8/8/4K3 w - - 0 1", 0);
        Map<String, Object> botMove = game.botMove(state, "white");
        assertEquals("e4", botMove.get("from"));
        assertEquals("d5", botMove.get("to"));
    }
}
