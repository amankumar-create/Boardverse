package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Dots and Boxes: 2-4 players on a 4x4 grid of boxes (5x5 dots — big
 * enough for chains, small enough that every edge is a generous phone
 * tap target). A move claims one unclaimed edge between adjacent dots;
 * completing a box scores it and the same player moves again (one edge
 * can complete two boxes). The game ends when every edge is claimed;
 * most boxes wins, with joint winners when the top score is shared but
 * not by everyone, and a draw when everyone ties.
 *
 * <p>Edge encoding: horizontal edges are {@code row * 4 + col} for
 * row 0..4, col 0..3 (ids 0..19); vertical edges are
 * {@code 20 + row * 5 + col} for row 0..3, col 0..4 (ids 20..39).
 * Boxes are {@code row * 4 + col} for row/col 0..3.
 *
 * <p>State: {@code size} (boxes per side), {@code edges} (40 entries,
 * -1 unclaimed else the claiming seat), {@code boxes} (16 entries,
 * -1 unowned else the owning seat), {@code scores} per seat,
 * {@code lastEdge}/{@code lastEdgeSeat} (null at start),
 * {@code lastCompleted} boxes finished by the last move,
 * {@code extraTurn} when the mover goes again, {@code winners}
 * (sole or joint winner ids; empty on a draw, with {@code winner}
 * set only for a sole winner, like Punchline), and {@code moveSeq}
 * bumped once per applied move so the client animates each move
 * exactly once (optimistic render pre-bumps it; the server confirm
 * then dedupes).
 */
@Component
public class DotsAndBoxesPlugin implements GamePlugin {

    static final int SIZE = 4;               // boxes per side
    static final int H_EDGES = (SIZE + 1) * SIZE; // 20 horizontal
    static final int EDGE_COUNT = 2 * H_EDGES;    // 40 total

    private final Random random = new Random();

    @Override public String id() { return "dots-and-boxes"; }
    @Override public String name() { return "Dots and Boxes"; }
    @Override public String description() {
        return "Claim edges, complete boxes, move again — most boxes wins.";
    }
    @Override public String icon() { return "⬛"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 4; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        state.put("size", SIZE);
        state.put("edges", filled(EDGE_COUNT, -1));
        state.put("boxes", filled(SIZE * SIZE, -1));
        state.put("scores", filled(playerIds.size(), 0));
        state.put("lastEdge", null);
        state.put("lastEdgeSeat", null);
        state.put("lastCompleted", List.of());
        state.put("extraTurn", false);
        state.put("winners", List.of());
        state.put("moveSeq", 0);
        state.put("lastEvent", "Claim an edge");
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId,
                          Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        int edge = StateUtil.intMove(move, "edge");
        if (edge < 0 || edge >= EDGE_COUNT) {
            throw new IllegalMoveException("Edge out of range");
        }
        List<Integer> edges = StateUtil.intList(state, "edges");
        if (edges.get(edge) != -1) {
            throw new IllegalMoveException("Edge already claimed");
        }
        // All validation done above; nothing below can reject, so a
        // rejected move never mutates state.
        int seat = StateUtil.players(state).indexOf(playerId);
        edges.set(edge, seat);

        List<Integer> boxes = StateUtil.intList(state, "boxes");
        List<Integer> completed = new ArrayList<>();
        for (int box : adjacentBoxes(edge)) {
            if (boxes.get(box) == -1 && boxSides(edges, box) == 4) {
                boxes.set(box, seat);
                completed.add(box);
            }
        }
        List<Integer> scores = new ArrayList<>(StateUtil.intList(state, "scores"));
        scores.set(seat, scores.get(seat) + completed.size());
        state.put("scores", scores);
        state.put("lastEdge", edge);
        state.put("lastEdgeSeat", seat);
        state.put("lastCompleted", completed);
        state.put("moveSeq", ((Number) state.getOrDefault("moveSeq", 0)).intValue() + 1);

        boolean allClaimed = edges.stream().noneMatch(e -> e == -1);
        if (allClaimed) {
            state.put("extraTurn", false);
            finishGame(state, scores);
            return;
        }
        if (!completed.isEmpty()) {
            // Box claimed: same player moves again (turn stays put).
            state.put("extraTurn", true);
            state.put("lastEvent", completed.size() == 2
                    ? "Double box! Go again" : "Box! Go again");
        } else {
            state.put("extraTurn", false);
            StateUtil.advanceTurn(state);
            state.put("lastEvent", "Edge claimed");
        }
    }

    private void finishGame(Map<String, Object> state, List<Integer> scores) {
        List<String> players = StateUtil.players(state);
        int best = scores.stream().mapToInt(Integer::intValue).max().orElse(0);
        List<String> winners = new ArrayList<>();
        for (int i = 0; i < players.size(); i++) {
            if (scores.get(i) == best) winners.add(players.get(i));
        }
        if (winners.size() == players.size()) {
            // Everyone tied: a draw, not joint winners.
            state.put("winners", List.of());
            StateUtil.finish(state, null, "Draw " + best + "–" + best);
        } else if (winners.size() == 1) {
            state.put("winners", winners);
            StateUtil.finish(state, winners.get(0), "Most boxes wins " + best);
        } else {
            state.put("winners", winners);
            StateUtil.finish(state, null, "Joint winners with " + best + " boxes");
        }
    }

    /**
     * Bot: take a completing edge first (double box best, then the
     * longest chain it can keep taking). Otherwise play a safe edge —
     * one that does not leave a box with three sides for the next
     * player. Only when every move gives a box away does it open a
     * chain, choosing the edge whose giveaway chain (simulated greedy
     * completions by the next player) is smallest. No double-cross
     * sacrifice: it always takes the whole chain it is offered.
     */
    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        List<Integer> edges = StateUtil.intList(state, "edges");
        int bestEdge = -1;
        double bestScore = Double.NEGATIVE_INFINITY;
        for (int edge = 0; edge < EDGE_COUNT; edge++) {
            if (edges.get(edge) != -1) continue;
            List<Integer> next = new ArrayList<>(edges);
            next.set(edge, 0); // seat value is irrelevant to the geometry
            int completed = 0;
            int threeSided = 0;
            int twoSided = 0;
            for (int box : adjacentBoxes(edge)) {
                int sides = boxSides(next, box);
                if (sides == 4) completed++;
                else if (sides == 3) threeSided++;
                else if (sides == 2) twoSided++;
            }
            double score;
            if (completed > 0) {
                // Claim now, then keep claiming: reward the whole chain.
                score = 10_000 + completed * 1_000 + chainLength(next) * 100;
            } else if (threeSided == 0) {
                // Safe. Mildly prefer not to build two-sided boxes up,
                // which shrinks the pool of safe moves.
                score = -twoSided * 2;
            } else {
                // Forced to give boxes away: open the smallest chain.
                score = -1_000 - chainLength(next) * 100 - threeSided * 10;
            }
            score += random.nextDouble(); // tiny jitter: varied games
            if (score > bestScore) {
                bestScore = score;
                bestEdge = edge;
            }
        }
        if (bestEdge < 0) throw new IllegalStateException("Bot has no legal move");
        return Map.of("edge", bestEdge);
    }

    /**
     * How many boxes a player who keeps completing boxes (extra turn
     * each time) takes from this position before no completing edge
     * remains. Greedy simulation on a copy; the real edges never move.
     */
    static int chainLength(List<Integer> edges) {
        List<Integer> sim = new ArrayList<>(edges);
        int taken = 0;
        boolean progressed = true;
        while (progressed) {
            progressed = false;
            for (int box = 0; box < SIZE * SIZE; box++) {
                if (boxSides(sim, box) != 3) continue;
                for (int edge : boxEdges(box)) {
                    if (sim.get(edge) == -1) {
                        sim.set(edge, 0);
                        taken++;
                        progressed = true;
                    }
                }
            }
        }
        return taken;
    }

    // ------------------------------------------------------------ geometry

    static int hEdge(int row, int col) { return row * SIZE + col; }
    static int vEdge(int row, int col) { return H_EDGES + row * (SIZE + 1) + col; }

    /** The 1-2 boxes an edge borders (border edges touch one box). */
    static List<Integer> adjacentBoxes(int edge) {
        List<Integer> boxes = new ArrayList<>();
        if (edge < H_EDGES) {
            int row = edge / SIZE, col = edge % SIZE;
            if (row > 0) boxes.add((row - 1) * SIZE + col); // box above
            if (row < SIZE) boxes.add(row * SIZE + col);    // box below
        } else {
            int v = edge - H_EDGES;
            int row = v / (SIZE + 1), col = v % (SIZE + 1);
            if (col > 0) boxes.add(row * SIZE + col - 1);   // box left
            if (col < SIZE) boxes.add(row * SIZE + col);    // box right
        }
        return boxes;
    }

    /** The four edges of a box: top, bottom, left, right. */
    static List<Integer> boxEdges(int box) {
        int row = box / SIZE, col = box % SIZE;
        return List.of(
                hEdge(row, col),
                hEdge(row + 1, col),
                vEdge(row, col),
                vEdge(row, col + 1));
    }

    static int boxSides(List<Integer> edges, int box) {
        int sides = 0;
        for (int edge : boxEdges(box)) {
            if (edges.get(edge) != -1) sides++;
        }
        return sides;
    }

    private static List<Integer> filled(int count, int value) {
        List<Integer> list = new ArrayList<>();
        for (int i = 0; i < count; i++) list.add(value);
        return list;
    }
}
