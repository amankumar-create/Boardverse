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
 * Tic-Tac-Toe — the reference example of the plugin SPI.
 * This whole game is this one class (+ a small JS renderer). Nothing in the
 * engine, rooms, WebSocket or lobby code knows it exists. Copy this file to
 * start a new game.
 */
@Component
public class TicTacToePlugin implements GamePlugin {

    private static final int[][] LINES = {
            {0, 1, 2}, {3, 4, 5}, {6, 7, 8},
            {0, 3, 6}, {1, 4, 7}, {2, 5, 8},
            {0, 4, 8}, {2, 4, 6}};

    private final Random random = new Random();

    @Override public String id() { return "tic-tac-toe"; }
    @Override public String name() { return "Tic-Tac-Toe"; }
    @Override public String description() { return "The classic 3x3. Three in a row wins — the plugin example game."; }
    @Override public String icon() { return "❌"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 2; }

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<Integer> board = new ArrayList<>();
        for (int i = 0; i < 9; i++) board.add(0);
        state.put("board", board);
        state.put("winCells", List.of());
        return state;
    }

    @Override
    public void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        int cell = StateUtil.intMove(move, "cell");
        if (cell < 0 || cell > 8) throw new IllegalMoveException("Cell out of range");
        List<Integer> board = StateUtil.intList(state, "board");
        if (board.get(cell) != 0) throw new IllegalMoveException("Cell already taken");
        int seat = StateUtil.players(state).indexOf(playerId);
        board.set(cell, seat + 1);
        List<Integer> win = winningLine(board, seat + 1);
        if (!win.isEmpty()) {
            state.put("winCells", win);
            StateUtil.finish(state, playerId, "Three in a row!");
        } else if (board.stream().noneMatch(c -> c == 0)) {
            StateUtil.finish(state, null, "It's a draw");
        } else {
            state.put("lastEvent", (seat == 0 ? "X" : "O") + " played cell " + (cell + 1));
            StateUtil.advanceTurn(state);
        }
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        List<Integer> board = StateUtil.intList(state, "board");
        int seat = StateUtil.players(state).indexOf(playerId);
        for (int target : new int[]{seat + 1, 2 - seat}) { // win, then block
            for (int cell = 0; cell < 9; cell++) {
                if (board.get(cell) != 0) continue;
                board.set(cell, target);
                boolean wins = !winningLine(board, target).isEmpty();
                board.set(cell, 0);
                if (wins) return Map.of("cell", cell);
            }
        }
        if (board.get(4) == 0) return Map.of("cell", 4);
        List<Integer> open = new ArrayList<>();
        for (int i = 0; i < 9; i++) if (board.get(i) == 0) open.add(i);
        return Map.of("cell", open.get(random.nextInt(open.size())));
    }

    static List<Integer> winningLine(List<Integer> board, int mark) {
        for (int[] line : LINES) {
            if (board.get(line[0]) == mark && board.get(line[1]) == mark && board.get(line[2]) == mark) {
                return List.of(line[0], line[1], line[2]);
            }
        }
        return List.of();
    }
}
