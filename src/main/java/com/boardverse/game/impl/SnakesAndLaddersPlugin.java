package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Snakes &amp; Ladders, 2-4 players. Move = {"action":"roll"}.
 * Rules: roll a six for an extra turn; landing exactly on 100 wins;
 * overshooting 100 means you stay put.
 */
@Component
public class SnakesAndLaddersPlugin implements GamePlugin {

    static final Map<Integer, Integer> LADDERS = Map.of(
            2, 38, 4, 14, 9, 31, 21, 42, 28, 84, 36, 44, 51, 67, 71, 91, 80, 100);
    static final Map<Integer, Integer> SNAKES = Map.of(
            16, 6, 47, 26, 49, 11, 56, 53, 62, 19, 64, 60, 87, 24, 93, 73, 95, 75, 98, 78);

    private final Random random = new Random();

    @Override public String id() { return "snakes-and-ladders"; }
    @Override public String name() { return "Snakes & Ladders"; }
    @Override public String description() { return "Race to 100. Climb ladders, dodge snakes, roll sixes to surge."; }
    @Override public String icon() { return "🐍"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 4; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<Integer> positions = new ArrayList<>();
        for (int i = 0; i < playerIds.size(); i++) positions.add(0);
        state.put("positions", positions);
        state.put("dice", 0);
        // Monotonic roll counter (see LudoPlugin): fresh-roll detection
        // must not rely on the lastEvent string changing — the winning
        // roll's event doesn't even start with "Rolled".
        state.put("rollSeq", 0);
        state.put("snakes", SNAKES);
        state.put("ladders", LADDERS);
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        StateUtil.stringMove(move, "action"); // must be "roll"; value checked below
        if (!"roll".equals(move.get("action"))) {
            throw new com.boardverse.game.IllegalMoveException("Only action=roll is supported");
        }
        int seat = StateUtil.players(state).indexOf(playerId);
        List<Integer> positions = StateUtil.intList(state, "positions");
        int dice = 1 + random.nextInt(6);
        state.put("dice", dice);
        state.put("rollSeq",
                ((Number) state.getOrDefault("rollSeq", 0)).intValue() + 1);
        int from = positions.get(seat);
        int to = from + dice;
        String event;
        if (to > 100) {
            event = "Rolled " + dice + " — needs exact " + (100 - from) + ", stays on " + from;
            to = from;
        } else if (LADDERS.containsKey(to)) {
            event = "Rolled " + dice + ", climbed a ladder " + to + " → " + LADDERS.get(to) + " 🪜";
            to = LADDERS.get(to);
        } else if (SNAKES.containsKey(to)) {
            event = "Rolled " + dice + ", snake bite! " + to + " → " + SNAKES.get(to) + " 🐍";
            to = SNAKES.get(to);
        } else {
            event = "Rolled " + dice + ", moved " + from + " → " + to;
        }
        positions.set(seat, to);
        if (to == 100) {
            StateUtil.finish(state, playerId, "Reached 100 and wins! 🏆");
        } else if (dice == 6) {
            state.put("lastEvent", event + " — rolled a six, extra turn!");
        } else {
            state.put("lastEvent", event);
            StateUtil.advanceTurn(state);
        }
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        return Map.of("action", "roll");
    }
}
