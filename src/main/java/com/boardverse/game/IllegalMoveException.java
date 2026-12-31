package com.boardverse.game;

/** Thrown by a GamePlugin when a move is not legal. State must be left unmutated. */
public class IllegalMoveException extends RuntimeException {
    public IllegalMoveException(String message) {
        super(message);
    }
}
