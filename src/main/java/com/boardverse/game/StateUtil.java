package com.boardverse.game;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Small helpers shared by game plugins for reading/writing JSON-shaped state. */
public final class StateUtil {

    private StateUtil() {}

    public static Map<String, Object> baseState(List<String> playerIds) {
        Map<String, Object> state = new LinkedHashMap<>();
        state.put("players", new ArrayList<>(playerIds));
        state.put("turn", 0);
        state.put("finished", false);
        state.put("winner", null);
        state.put("lastEvent", "Game started");
        return state;
    }

    @SuppressWarnings("unchecked")
    public static List<String> players(Map<String, Object> state) {
        return (List<String>) state.get("players");
    }

    public static int turn(Map<String, Object> state) {
        return ((Number) state.get("turn")).intValue();
    }

    public static String currentPlayer(Map<String, Object> state) {
        return players(state).get(turn(state));
    }

    public static boolean finished(Map<String, Object> state) {
        return Boolean.TRUE.equals(state.get("finished"));
    }

    /** Guard used at the top of every applyMove. */
    public static void requireTurn(Map<String, Object> state, String playerId) {
        if (finished(state)) {
            throw new IllegalMoveException("Game is already finished");
        }
        if (!currentPlayer(state).equals(playerId)) {
            throw new IllegalMoveException("Not your turn");
        }
    }

    public static void advanceTurn(Map<String, Object> state) {
        state.put("turn", (turn(state) + 1) % players(state).size());
    }

    public static void finish(Map<String, Object> state, String winnerId, String event) {
        state.put("finished", true);
        state.put("winner", winnerId);
        state.put("lastEvent", event);
    }

    public static int intMove(Map<String, Object> move, String key) {
        Object v = move.get(key);
        if (!(v instanceof Number)) {
            throw new IllegalMoveException("Move is missing numeric field '" + key + "'");
        }
        return ((Number) v).intValue();
    }

    public static String stringMove(Map<String, Object> move, String key) {
        Object v = move.get(key);
        if (!(v instanceof String s) || s.isBlank()) {
            throw new IllegalMoveException("Move is missing field '" + key + "'");
        }
        return s;
    }

    @SuppressWarnings("unchecked")
    public static List<Integer> intList(Map<String, Object> state, String key) {
        return (List<Integer>) state.get(key);
    }
}
