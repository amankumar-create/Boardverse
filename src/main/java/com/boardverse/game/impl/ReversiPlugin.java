package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Reversi (Othello): 8x8, seat 0 is Black and moves first. A move must
 * outflank at least one opponent disc in any of the 8 directions; every
 * outflanked line flips. A player with no legal move passes automatically
 * (the mover goes again); the game ends when neither side can move or the
 * board is full, and the side with more discs wins (draw possible).
 *
 * <p>State: {@code board} (64 cells row-major, 0 empty / 1 Black / 2 White),
 * {@code legalMoves} for the player to move, {@code scores} [black, white],
 * {@code lastMove} cell (null at start), {@code lastMoveSeat},
 * {@code flipped} cells flipped by the last move (nearest-first, so the
 * client can stagger the flip animation outward), {@code passed} when the
 * last move left the opponent with no move, and {@code moveSeq} bumped once
 * per applied move so the client animates each move exactly once
 * (optimistic render pre-bumps it; the server confirm then dedupes).
 */
@Component
public class ReversiPlugin implements GamePlugin {

    static final int SIZE = 8;
    private static final int[][] DIRS = {
            {-1, -1}, {-1, 0}, {-1, 1},
            {0, -1},           {0, 1},
            {1, -1},  {1, 0},  {1, 1},
    };

    // Positional weights: corners are gold, the squares next to an empty
    // corner (C/X squares) are poison, edges and the centre ring are safe.
    private static final int[][] WEIGHTS = {
            {120, -20,  20,   5,   5,  20, -20, 120},
            {-20, -40,  -5,  -5,  -5,  -5, -40, -20},
            { 20,  -5,  15,   3,   3,  15,  -5,  20},
            {  5,  -5,   3,   3,   3,   3,  -5,   5},
            {  5,  -5,   3,   3,   3,   3,  -5,   5},
            { 20,  -5,  15,   3,   3,  15,  -5,  20},
            {-20, -40,  -5,  -5,  -5,  -5, -40, -20},
            {120, -20,  20,   5,   5,  20, -20, 120},
    };

    private final Random random = new Random();

    @Override public String id() { return "reversi"; }
    @Override public String name() { return "Reversi"; }
    @Override public String description() { return "Outflank and flip discs — own more of the board when it fills."; }
    @Override public String icon() { return "⚫"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 2; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<Integer> board = new ArrayList<>();
        for (int i = 0; i < SIZE * SIZE; i++) board.add(0);
        // Standard centre four: White on the main diagonal, Black off it.
        board.set(3 * SIZE + 3, 2);
        board.set(3 * SIZE + 4, 1);
        board.set(4 * SIZE + 3, 1);
        board.set(4 * SIZE + 4, 2);
        state.put("board", board);
        state.put("scores", List.of(2, 2));
        state.put("legalMoves", legalMoves(board, 1));
        state.put("lastMove", null);
        state.put("lastMoveSeat", null);
        state.put("flipped", List.of());
        state.put("passed", false);
        state.put("moveSeq", 0);
        state.put("lastEvent", "Black to move");
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        int cell = StateUtil.intMove(move, "cell");
        if (cell < 0 || cell >= SIZE * SIZE) {
            throw new IllegalMoveException("Cell out of range");
        }
        List<Integer> board = StateUtil.intList(state, "board");
        int seat = StateUtil.players(state).indexOf(playerId);
        int disc = seat + 1;
        List<Integer> flips = flipsFor(board, cell, disc);
        if (flips.isEmpty()) {
            throw new IllegalMoveException("That move flips nothing");
        }
        // Nearest-first so the client flip wave rolls outward from the disc.
        flips.sort(Comparator.comparingInt(
                f -> Math.max(Math.abs(f / SIZE - cell / SIZE),
                              Math.abs(f % SIZE - cell % SIZE))));
        board.set(cell, disc);
        for (int f : flips) board.set(f, disc);

        int black = 0, white = 0;
        for (int c : board) {
            if (c == 1) black++;
            else if (c == 2) white++;
        }
        state.put("scores", List.of(black, white));
        state.put("lastMove", cell);
        state.put("lastMoveSeat", seat);
        state.put("flipped", flips);
        state.put("moveSeq", ((Number) state.getOrDefault("moveSeq", 0)).intValue() + 1);

        int opponent = 1 - seat;
        List<Integer> opponentMoves = legalMoves(board, opponent + 1);
        if (!opponentMoves.isEmpty()) {
            state.put("passed", false);
            state.put("turn", opponent);
            state.put("legalMoves", opponentMoves);
            state.put("lastEvent", (seat == 0 ? "Black" : "White")
                    + " flips " + flips.size());
            return;
        }
        List<Integer> myMoves = legalMoves(board, disc);
        if (!myMoves.isEmpty()) {
            // Opponent has no legal move: automatic pass, mover goes again.
            state.put("passed", true);
            state.put("turn", seat);
            state.put("legalMoves", myMoves);
            state.put("lastEvent", "No moves — pass");
            return;
        }
        state.put("passed", false);
        state.put("legalMoves", List.of());
        List<String> players = StateUtil.players(state);
        if (black == white) {
            StateUtil.finish(state, null, "Draw " + black + "–" + white);
        } else {
            int winnerSeat = black > white ? 0 : 1;
            StateUtil.finish(state, players.get(winnerSeat),
                    (winnerSeat == 0 ? "Black" : "White") + " wins "
                            + Math.max(black, white) + "–" + Math.min(black, white));
        }
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        List<Integer> board = StateUtil.intList(state, "board");
        int seat = StateUtil.players(state).indexOf(playerId);
        int disc = seat + 1;
        int empties = 0;
        for (int c : board) if (c == 0) empties++;

        int bestCell = -1;
        double bestScore = Double.NEGATIVE_INFINITY;
        for (int cell : legalMoves(board, disc)) {
            List<Integer> flips = flipsFor(board, cell, disc);
            List<Integer> next = new ArrayList<>(board);
            next.set(cell, disc);
            for (int f : flips) next.set(f, disc);

            double score = positionalWeight(board, cell, disc);
            // Greedy flips matter little early (mobility wins), a lot late.
            score += flips.size() * (empties <= 12 ? 6 : 2);
            if (empties <= 12) {
                int mine = 0, theirs = 0;
                for (int c : next) {
                    if (c == disc) mine++;
                    else if (c != 0) theirs++;
                }
                score += (mine - theirs) * 4;
            }
            List<Integer> opponentMoves = legalMoves(next, 3 - disc);
            // Mobility: starve the opponent; forcing a pass is a big win.
            score -= opponentMoves.size() * 6;
            if (opponentMoves.isEmpty()) {
                score += legalMoves(next, disc).isEmpty() ? 0 : 90;
            }
            // Never hand the opponent a corner on the reply.
            for (int reply : opponentMoves) {
                if (isCorner(reply)) {
                    score -= 600;
                    break;
                }
            }
            score += random.nextDouble(); // tiny jitter: varied games
            if (score > bestScore) {
                bestScore = score;
                bestCell = cell;
            }
        }
        // Engine only asks when the bot is the pending actor, and a pass is
        // applied server-side, so there is always at least one legal move.
        if (bestCell < 0) throw new IllegalStateException("Bot has no legal move");
        return Map.of("cell", bestCell);
    }

    // ------------------------------------------------------------ rules

    /** Cells that would flip if {@code disc} (1/2) plays at {@code cell}. */
    static List<Integer> flipsFor(List<Integer> board, int cell, int disc) {
        List<Integer> flips = new ArrayList<>();
        if (board.get(cell) != 0) return flips;
        int row = cell / SIZE, col = cell % SIZE;
        int opponent = 3 - disc;
        for (int[] d : DIRS) {
            List<Integer> line = new ArrayList<>();
            int r = row + d[0], c = col + d[1];
            while (r >= 0 && r < SIZE && c >= 0 && c < SIZE
                    && board.get(r * SIZE + c) == opponent) {
                line.add(r * SIZE + c);
                r += d[0];
                c += d[1];
            }
            if (!line.isEmpty() && r >= 0 && r < SIZE && c >= 0 && c < SIZE
                    && board.get(r * SIZE + c) == disc) {
                flips.addAll(line);
            }
        }
        return flips;
    }

    static List<Integer> legalMoves(List<Integer> board, int disc) {
        List<Integer> moves = new ArrayList<>();
        for (int cell = 0; cell < SIZE * SIZE; cell++) {
            if (board.get(cell) == 0 && !flipsFor(board, cell, disc).isEmpty()) {
                moves.add(cell);
            }
        }
        return moves;
    }

    private static boolean isCorner(int cell) {
        return cell == 0 || cell == SIZE - 1
                || cell == SIZE * (SIZE - 1) || cell == SIZE * SIZE - 1;
    }

    /**
     * Table weight, adjusted for corner adjacency: squares next to an
     * <em>empty</em> corner are far worse than the table alone (they hand
     * the corner over); once I own the corner they become safe.
     */
    private static int positionalWeight(List<Integer> board, int cell, int disc) {
        int row = cell / SIZE, col = cell % SIZE;
        int weight = WEIGHTS[row][col];
        int[][] corners = {{0, 0}, {0, SIZE - 1}, {SIZE - 1, 0}, {SIZE - 1, SIZE - 1}};
        for (int[] corner : corners) {
            if (Math.abs(row - corner[0]) <= 1 && Math.abs(col - corner[1]) <= 1
                    && !isCorner(cell)) {
                int owner = board.get(corner[0] * SIZE + corner[1]);
                if (owner == 0) weight -= 35;
                else if (owner == disc) weight += 25;
            }
        }
        return weight;
    }
}
