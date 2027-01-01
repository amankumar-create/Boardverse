package com.boardverse;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.GameRegistry;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.ChessPlugin;
import com.boardverse.game.impl.ConnectFourPlugin;
import com.boardverse.game.impl.LudoPlugin;
import com.boardverse.game.impl.SnakesAndLaddersPlugin;
import com.boardverse.game.impl.TicTacToePlugin;
import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class GamePluginTest {

    // ---------- registry / plugin discovery ----------
    @Test
    void registryDiscoversAllPluginsAndRejectsDuplicates() {
        GameRegistry registry = new GameRegistry(List.of(
                new ConnectFourPlugin(), new SnakesAndLaddersPlugin(),
                new LudoPlugin(), new TicTacToePlugin(), new ChessPlugin()));
        assertEquals(5, registry.all().size());
        assertTrue(registry.find("ludo").isPresent());
        assertTrue(registry.find("chess").isPresent());
        assertThrows(IllegalArgumentException.class, () -> registry.require("checkers"));
        assertThrows(IllegalStateException.class, () -> new GameRegistry(
                List.of(new TicTacToePlugin(), new TicTacToePlugin())));
    }

    @Test
    void aBrandNewPluginIsPickedUpWithZeroEngineChanges() {
        // Simulates dropping in a new @Component game: registry just takes the list.
        GamePlugin coinFlip = new GamePlugin() {
            public String id() { return "coin-flip"; }
            public String name() { return "Coin Flip"; }
            public String description() { return "Heads wins"; }
            public String icon() { return "🪙"; }
            public int minPlayers() { return 2; }
            public int maxPlayers() { return 2; }
            public Map<String, Object> initialState(List<String> p) {
                return com.boardverse.game.StateUtil.baseState(p);
            }
            public void applyMove(Map<String, Object> s, String pid, Map<String, Object> m) {
                com.boardverse.game.StateUtil.finish(s, pid, "won");
            }
            public Map<String, Object> botMove(Map<String, Object> s, String pid) { return Map.of(); }
        };
        GameRegistry registry = new GameRegistry(List.of(new TicTacToePlugin(), coinFlip));
        assertEquals("Coin Flip", registry.require("coin-flip").name());
    }

    @Test
    void defaultBotDelayIsAtLeastOneSecond() {
        // Bots must not move instantly (jittery); default pace is 1.0-1.4s.
        for (GamePlugin game : List.of(new ConnectFourPlugin(),
                new SnakesAndLaddersPlugin(), new LudoPlugin(),
                new TicTacToePlugin(), new ChessPlugin())) {
            for (int i = 0; i < 50; i++) {
                long delay = game.botDelayMillis(Map.of(), "bot");
                assertTrue(delay >= 1_000 && delay <= 1_400,
                        game.id() + " delay " + delay);
            }
        }
    }

    // ---------- Connect Four ----------
    @Test
    void connectFourDetectsVerticalWinAndRejectsIllegalMoves() {
        ConnectFourPlugin game = new ConnectFourPlugin();
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        // a drops in col 0 four times, b in col 1 three times
        for (int i = 0; i < 3; i++) {
            game.applyMove(state, "a", Map.of("col", 0));
            game.applyMove(state, "b", Map.of("col", 1));
        }
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "b", Map.of("col", 2))); // wrong turn
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "a", Map.of("col", 9))); // out of range
        game.applyMove(state, "a", Map.of("col", 0));
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals("a", state.get("winner"));
        assertEquals(4, ((List<?>) state.get("winCells")).size());
    }

    @Test
    void connectFourBotBlocksImmediateThreat() {
        ConnectFourPlugin game = new ConnectFourPlugin();
        Map<String, Object> state = game.initialState(List.of("human", "bot"));
        for (int i = 0; i < 3; i++) {
            game.applyMove(state, "human", Map.of("col", 3));
            if (i < 2) game.applyMove(state, "bot", Map.of("col", 0));
        }
        // human has 3 stacked in col 3; bot must block col 3 (its turn after human's 3rd? no—)
        // After sequence above it is bot's turn only if counts line up; force turn to bot:
        state.put("turn", 1);
        Map<String, Object> move = game.botMove(state, "bot");
        assertEquals(3, ((Number) move.get("col")).intValue());
    }

    // ---------- Tic-Tac-Toe ----------
    @Test
    void ticTacToeWinDrawAndIllegalCell() {
        TicTacToePlugin game = new TicTacToePlugin();
        Map<String, Object> state = game.initialState(List.of("x", "o"));
        game.applyMove(state, "x", Map.of("cell", 0));
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "o", Map.of("cell", 0)));
        game.applyMove(state, "o", Map.of("cell", 3));
        game.applyMove(state, "x", Map.of("cell", 1));
        game.applyMove(state, "o", Map.of("cell", 4));
        game.applyMove(state, "x", Map.of("cell", 2));
        assertEquals("x", state.get("winner"));
    }

    // ---------- Snakes & Ladders ----------
    @Test
    void snakesAndLaddersOnlyRollsAndStaysInBounds() {
        SnakesAndLaddersPlugin game = new SnakesAndLaddersPlugin();
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "a", Map.of("action", "move")));
        int guard = 0;
        while (!Boolean.TRUE.equals(state.get("finished")) && guard++ < 5000) {
            String current = ((List<String>) state.get("players"))
                    .get(((Number) state.get("turn")).intValue());
            game.applyMove(state, current, Map.of("action", "roll"));
            for (Object pos : (List<?>) state.get("positions")) {
                int p = ((Number) pos).intValue();
                assertTrue(p >= 0 && p <= 100, "position out of bounds: " + p);
            }
        }
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertNotNull(state.get("winner"));
    }

    // ---------- Ludo ----------
    @Test
    void ludoRequiresSixToLeaveBaseAndRejectsMoveBeforeRoll() {
        LudoPlugin game = new LudoPlugin();
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "a", Map.of("action", "move", "token", 0)));
        // Force a non-six roll outcome by setting up awaiting state manually:
        state.put("dice", 3);
        state.put("awaitingMove", true);
        state.put("movableTokens", List.of());
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "a", Map.of("action", "move", "token", 0)));
    }

    @Test
    void ludoCaptureSendsRivalBackToBase() {
        LudoPlugin game = new LudoPlugin();
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        @SuppressWarnings("unchecked")
        List<List<Integer>> tokens = (List<List<Integer>>) state.get("tokens");
        // 2P start offsets are [0, 26] (opposite corners). a token0 at
        // relative 10 (absolute 10). Put b token0 at relative 37 ->
        // absolute (26+37)%52 = 11. a rolls 1 -> lands 11, captures.
        tokens.get(0).set(0, 10);
        tokens.get(1).set(0, 37);
        state.put("dice", 1);
        state.put("awaitingMove", true);
        state.put("movableTokens", List.of(0));
        game.applyMove(state, "a", Map.of("action", "move", "token", 0));
        assertEquals(11, tokens.get(0).get(0));
        assertEquals(-1, tokens.get(1).get(0), "captured token must return to base");
        assertEquals(0, ((Number) state.get("turn")).intValue(), "capture grants extra roll");
    }

    @Test
    void ludoSafeSquarePreventsCapture() {
        LudoPlugin game = new LudoPlugin();
        Map<String, Object> state = game.initialState(List.of("a", "b"));
        @SuppressWarnings("unchecked")
        List<List<Integer>> tokens = (List<List<Integer>>) state.get("tokens");
        // absolute 8 is safe. a at 7 rolls 1 -> 8. b token at rel (8-26+52)=34 -> absolute 8.
        tokens.get(0).set(0, 7);
        tokens.get(1).set(0, 34);
        state.put("dice", 1);
        state.put("awaitingMove", true);
        state.put("movableTokens", List.of(0));
        game.applyMove(state, "a", Map.of("action", "move", "token", 0));
        assertEquals(34, tokens.get(1).get(0), "safe square token must not be captured");
    }

    @Test
    void ludoStartOffsetsOppositeCornersForTwoPlayers() {
        LudoPlugin game = new LudoPlugin();
        assertEquals(List.of(0, 26),
                game.initialState(List.of("a", "b")).get("startOffsets"));
        assertEquals(List.of(0, 13, 26, 39),
                game.initialState(List.of("a", "b", "c", "d")).get("startOffsets"));
    }

    @Test
    void ludoBotAlwaysProducesLegalMove() {
        LudoPlugin game = new LudoPlugin();
        Map<String, Object> state = game.initialState(List.of("bot", "human"));
        int guard = 0;
        while (!Boolean.TRUE.equals(state.get("finished")) && guard++ < 20000) {
            String current = ((List<String>) state.get("players"))
                    .get(((Number) state.get("turn")).intValue());
            Map<String, Object> move = game.botMove(state, current);
            game.applyMove(state, current, move); // must never throw
        }
        assertEquals(Boolean.TRUE, state.get("finished"), "bot-vs-bot ludo should terminate");
    }
}
