package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Random;

/** Connect Four: 7x6 board, drop a disc into a column, first to four in a row wins. */
@Component
public class ConnectFourPlugin implements GamePlugin {

    static final int COLS = 7;
    static final int ROWS = 6;
    private final Random random = new Random();

    @Override public String id() { return "connect-four"; }
    @Override public String name() { return "Connect Four"; }
    @Override public String description() { return "Drop discs, line up four in a row before your rival does."; }
    @Override public String icon() { return "🔴"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 2; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<Integer> board = new ArrayList<>();
        for (int i = 0; i < COLS * ROWS; i++) board.add(0); // 0 empty, 1/2 = seat+1
        state.put("board", board);
        state.put("cols", COLS);
        state.put("rows", ROWS);
        state.put("winCells", List.of());
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        int col = StateUtil.intMove(move, "col");
        if (col < 0 || col >= COLS) throw new IllegalMoveException("Column out of range");
        List<Integer> board = StateUtil.intList(state, "board");
        int row = landingRow(board, col);
        if (row < 0) throw new IllegalMoveException("Column is full");
        int seat = StateUtil.players(state).indexOf(playerId);
        board.set(row * COLS + col, seat + 1);
        List<Integer> win = winningCells(board, seat + 1);
        if (!win.isEmpty()) {
            state.put("winCells", win);
            StateUtil.finish(state, playerId, "Four in a row!");
        } else if (board.stream().noneMatch(c -> c == 0)) {
            StateUtil.finish(state, null, "Board full — it's a draw");
        } else {
            state.put("lastEvent", "Disc dropped in column " + (col + 1));
            StateUtil.advanceTurn(state);
        }
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        List<Integer> board = StateUtil.intList(state, "board");
        int seat = StateUtil.players(state).indexOf(playerId);
        // 1) win now, 2) block opponent's win, 3) prefer centre-ish columns
        for (int target : new int[]{seat + 1, 2 - seat}) {
            for (int col = 0; col < COLS; col++) {
                int row = landingRow(board, col);
                if (row < 0) continue;
                board.set(row * COLS + col, target);
                boolean wins = !winningCells(board, target).isEmpty();
                board.set(row * COLS + col, 0);
                if (wins) return Map.of("col", col);
            }
        }
        int[] preference = {3, 2, 4, 1, 5, 0, 6};
        List<Integer> open = new ArrayList<>();
        for (int col : preference) if (landingRow(board, col) >= 0) open.add(col);
        return Map.of("col", open.get(random.nextInt(Math.min(3, open.size()))));
    }

    static int landingRow(List<Integer> board, int col) {
        for (int row = ROWS - 1; row >= 0; row--) {
            if (board.get(row * COLS + col) == 0) return row;
        }
        return -1;
    }

    static List<Integer> winningCells(List<Integer> board, int disc) {
        int[][] dirs = {{1, 0}, {0, 1}, {1, 1}, {1, -1}};
        for (int row = 0; row < ROWS; row++) {
            for (int col = 0; col < COLS; col++) {
                if (board.get(row * COLS + col) != disc) continue;
                for (int[] d : dirs) {
                    List<Integer> cells = new ArrayList<>();
                    for (int k = 0; k < 4; k++) {
                        int r = row + d[1] * k, c = col + d[0] * k;
                        if (r < 0 || r >= ROWS || c < 0 || c >= COLS || board.get(r * COLS + c) != disc) {
                            cells.clear();
                            break;
                        }
                        cells.add(r * COLS + c);
                    }
                    if (cells.size() == 4) return cells;
                }
            }
        }
        return List.of();
    }
}
