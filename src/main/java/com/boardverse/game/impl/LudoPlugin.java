package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;

/**
 * Ludo, 2-4 players, 4 tokens each.
 *
 * <p>Token position encoding (relative to its owner):
 * -1 = base, 0..50 = main track, 51..55 = home column, 56 = finished (exact roll needed).
 * Absolute track square = (seat * 13 + relative) % 52.
 *
 * <p>Rules implemented: roll 6 to leave base; extra roll on 6, on capture and on
 * finishing a token; captures send opponents back to base except on safe squares
 * (the four start squares + stars); first to finish all 4 tokens wins.
 * Simplifications (documented in README): no three-consecutive-sixes forfeit,
 * no blockades, game ends at first place (no 2nd/3rd ranking).
 *
 * <p>Moves: {"action":"roll"} then {"action":"move","token":0..3}.
 * State exposes {@code dice}, {@code awaitingMove} and {@code movableTokens}
 * so the client can highlight legal tokens.
 */
@Component
public class LudoPlugin implements GamePlugin {

    static final int TOKENS = 4;
    static final int FINISH = 56;
    static final Set<Integer> SAFE_ABSOLUTE = Set.of(0, 8, 13, 21, 26, 34, 39, 47);

    private final Random random = new Random();

    @Override public String id() { return "ludo"; }
    @Override public String name() { return "Ludo"; }
    @Override public String description() { return "Race all four tokens home. Capture rivals, hide on safe squares."; }
    @Override public String icon() { return "🎲"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 4; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<List<Integer>> tokens = new ArrayList<>();
        for (int i = 0; i < playerIds.size(); i++) {
            tokens.add(new ArrayList<>(List.of(-1, -1, -1, -1)));
        }
        state.put("tokens", tokens);
        state.put("startOffsets", startOffsets(playerIds.size()));
        state.put("dice", 0);
        // Monotonic roll counter: lets clients tell a fresh roll apart
        // from an identical lastEvent string ("Rolled 6 — choose a
        // token" twice in a row) or a reconnect replay.
        state.put("rollSeq", 0);
        state.put("awaitingMove", false);
        state.put("movableTokens", List.of());
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        String action = StateUtil.stringMove(move, "action");
        boolean awaiting = Boolean.TRUE.equals(state.get("awaitingMove"));
        if ("roll".equals(action)) {
            if (awaiting) throw new IllegalMoveException("You must move a token first");
            roll(state, playerId);
        } else if ("move".equals(action)) {
            if (!awaiting) throw new IllegalMoveException("Roll the dice first");
            moveToken(state, playerId, StateUtil.intMove(move, "token"));
        } else {
            throw new IllegalMoveException("Unknown action: " + action);
        }
    }

    private void roll(Map<String, Object> state, String playerId) {
        int seat = StateUtil.players(state).indexOf(playerId);
        int dice = 1 + random.nextInt(6);
        state.put("dice", dice);
        state.put("rollSeq",
                ((Number) state.getOrDefault("rollSeq", 0)).intValue() + 1);
        List<Integer> movable = movableTokens(state, seat, dice);
        if (movable.isEmpty()) {
            state.put("movableTokens", List.of());
            if (dice == 6) {
                state.put("lastEvent", "Rolled 6 but no token can move — roll again");
            } else {
                state.put("lastEvent", "Rolled " + dice + " — no legal move, turn passes");
                StateUtil.advanceTurn(state);
            }
        } else {
            state.put("awaitingMove", true);
            state.put("movableTokens", movable);
            state.put("lastEvent", "Rolled " + dice + " — choose a token");
        }
    }

    private void moveToken(Map<String, Object> state, String playerId, int token) {
        int seat = StateUtil.players(state).indexOf(playerId);
        int dice = ((Number) state.get("dice")).intValue();
        @SuppressWarnings("unchecked")
        List<Integer> movable = (List<Integer>) state.get("movableTokens");
        if (!movable.contains(token)) throw new IllegalMoveException("That token cannot move");
        List<List<Integer>> tokens = tokens(state);
        List<Integer> mine = tokens.get(seat);
        int from = mine.get(token);
        int to = from == -1 ? 0 : from + dice;
        mine.set(token, to);
        state.put("awaitingMove", false);
        state.put("movableTokens", List.of());

        boolean captured = false;
        if (to >= 0 && to <= 50) {
            int absolute = absolute(state, seat, to);
            if (!SAFE_ABSOLUTE.contains(absolute)) {
                for (int other = 0; other < tokens.size(); other++) {
                    if (other == seat) continue;
                    List<Integer> theirs = tokens.get(other);
                    for (int t = 0; t < TOKENS; t++) {
                        int pos = theirs.get(t);
                        if (pos >= 0 && pos <= 50 && absolute(state, other, pos) == absolute) {
                            theirs.set(t, -1);
                            captured = true;
                        }
                    }
                }
            }
        }

        if (mine.stream().allMatch(p -> p == FINISH)) {
            StateUtil.finish(state, playerId, "All four tokens home — wins! 🏆");
            return;
        }
        boolean extra = dice == 6 || captured || to == FINISH;
        String event = from == -1 ? "Token out of base"
                : captured ? "Capture! Rival sent back to base ⚔️"
                : to == FINISH ? "Token home! 🏠"
                : "Token moved to " + to;
        state.put("lastEvent", event + (extra ? " — extra roll!" : ""));
        if (!extra) StateUtil.advanceTurn(state);
    }

    /** Start-square offset per seat; 2P opposite corners, else consecutive. */
    static List<Integer> startOffsets(int players) {
        return players == 2 ? List.of(0, 26)
                : players == 3 ? List.of(0, 13, 26)
                : List.of(0, 13, 26, 39);
    }

    @SuppressWarnings("unchecked")
    static int absolute(Map<String, Object> state, int seat, int relative) {
        List<Integer> offsets = (List<Integer>) state.get("startOffsets");
        int offset = offsets != null && seat < offsets.size()
                ? offsets.get(seat) : seat * 13;
        return (offset + relative) % 52;
    }

    static List<List<Integer>> tokens(Map<String, Object> state) {
        @SuppressWarnings("unchecked")
        List<List<Integer>> tokens = (List<List<Integer>>) state.get("tokens");
        return tokens;
    }

    static List<Integer> movableTokens(Map<String, Object> state, int seat, int dice) {
        List<Integer> mine = tokens(state).get(seat);
        List<Integer> movable = new ArrayList<>();
        for (int t = 0; t < TOKENS; t++) {
            int pos = mine.get(t);
            if (pos == FINISH) continue;
            if (pos == -1 && dice != 6) continue;
            if (pos >= 0 && pos + dice > FINISH) continue;
            movable.add(t);
        }
        return movable;
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        if (!Boolean.TRUE.equals(state.get("awaitingMove"))) {
            return Map.of("action", "roll");
        }
        int seat = StateUtil.players(state).indexOf(playerId);
        int dice = ((Number) state.get("dice")).intValue();
        @SuppressWarnings("unchecked")
        List<Integer> movable = (List<Integer>) state.get("movableTokens");
        List<List<Integer>> tokens = tokens(state);
        int best = movable.get(0);
        int bestScore = Integer.MIN_VALUE;
        for (int token : movable) {
            int from = tokens.get(seat).get(token);
            int to = from == -1 ? 0 : from + dice;
            int score = to; // prefer advancing the furthest token
            if (from == -1) score += 30;                 // leave base
            if (to == FINISH) score += 50;               // finish a token
            if (to >= 0 && to <= 50) {
                int abs = absolute(state, seat, to);
                if (SAFE_ABSOLUTE.contains(abs)) score += 15;
                for (int other = 0; other < tokens.size(); other++) {
                    if (other == seat) continue;
                    for (int pos : tokens.get(other)) {
                        if (pos >= 0 && pos <= 50 && absolute(state, other, pos) == abs
                                && !SAFE_ABSOLUTE.contains(abs)) {
                            score += 60; // capture
                        }
                    }
                }
            }
            if (score > bestScore) {
                bestScore = score;
                best = token;
            }
        }
        return Map.of("action", "move", "token", best);
    }
}
