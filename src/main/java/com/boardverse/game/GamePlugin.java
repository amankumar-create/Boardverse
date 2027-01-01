package com.boardverse.game;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * SPI for a pluggable board game.
 *
 * <p>To add a new game you implement this interface in ONE new class annotated
 * with {@code @Component}. Spring injects every implementation into
 * {@link GameRegistry}; the room engine, WebSocket layer, lobby, leaderboard
 * and feed need zero changes. See README "Add a new game in ~15 minutes".
 *
 * <p>State and moves are plain JSON-shaped maps (String keys; values are
 * numbers, strings, booleans, lists, maps or null) so the engine can broadcast
 * them verbatim over WebSocket and the frontend renderer just reads fields.
 *
 * <p>Conventions every plugin must maintain inside its state map:
 * <ul>
 *   <li>{@code players} — List&lt;String&gt; of player ids, in seat order</li>
 *   <li>{@code turn} — int index into players whose move it is</li>
 *   <li>{@code finished} — boolean</li>
 *   <li>{@code winner} — player id or null</li>
 *   <li>{@code lastEvent} — short human-readable description of the last move</li>
 * </ul>
 * The engine is server-authoritative: clients only send move intents,
 * {@link #applyMove} validates and mutates state, or throws
 * {@link IllegalMoveException} leaving state untouched.
 */
public interface GamePlugin {

    /** Unique kebab-case id, e.g. "connect-four". Used in URLs, rooms and the JS renderer map. */
    String id();

    String name();

    String description();

    /** Emoji or short glyph shown on the lobby card. */
    String icon();

    int minPlayers();

    int maxPlayers();

    /** Build the starting state for a match. Must set the convention fields above. */
    Map<String, Object> initialState(List<String> playerIds);

    /**
     * Validate and apply {@code move} for {@code playerId}, mutating {@code state}.
     * Implementations must check it is the player's turn, reject illegal moves with
     * {@link IllegalMoveException} (without mutating), advance {@code turn}
     * (or keep it for extra turns), and set finished/winner when the game ends.
     */
    void applyMove(Map<String, Object> state, String playerId, Map<String, Object> move);

    /**
     * Choose a legal move for a bot seat. Called by the engine when the turn
     * lands on a bot. Return the same move-map shape a human client would send.
     */
    Map<String, Object> botMove(Map<String, Object> state, String playerId);

    // ---- optional extensions (defaults keep turn-based games unchanged) ----

    /** Start with host-chosen options from CREATE_ROOM (e.g. rounds). */
    default Map<String, Object> initialState(List<String> playerIds,
                                             Map<String, Object> options) {
        return initialState(playerIds);
    }

    /**
     * Players who still need to act in the current phase. Turn-based games:
     * just the current player. Simultaneous-phase games (Punchline) override
     * to list everyone who has not yet submitted/voted, so the engine can
     * schedule every pending bot, not only the seat whose "turn" it is.
     */
    default List<String> pendingActors(Map<String, Object> state) {
        return StateUtil.finished(state)
                ? List.of()
                : List.of(StateUtil.currentPlayer(state));
    }

    /**
     * How long a bot waits before acting, ms. At least 1s so moves don't
     * feel jittery/instant, with a little randomisation so consecutive
     * bots don't move in lockstep. The engine also enforces the 1s floor.
     * Party games pace bots out further.
     */
    default long botDelayMillis(Map<String, Object> state, String playerId) {
        return 1_000 + java.util.concurrent.ThreadLocalRandom.current().nextInt(401);
    }

    /**
     * State as one viewer may see it. Default: shallow copy without
     * server-only keys (leading "_" plus chess positionHistory). Games with
     * hidden information (anonymous answers) override to build a per-viewer
     * view; {@code viewerId} may be null (must still be safe to broadcast).
     */
    default Map<String, Object> publicState(Map<String, Object> state, String viewerId) {
        if (state == null) return null;
        Map<String, Object> copy = new LinkedHashMap<>(state);
        copy.keySet().removeIf(k -> k.startsWith("_") || k.equals("positionHistory"));
        return copy;
    }

    /**
     * Called by the engine when state's {@code phaseDeadline} (epoch ms)
     * passes. Return true if state changed (engine rebroadcasts + reschedules).
     * The engine keys the timer on {@code phaseSeq} so stale timers for an
     * already-advanced phase are ignored.
     */
    default boolean onPhaseTimeout(Map<String, Object> state) {
        return false;
    }

    /** A player explicitly left mid-game. Return true if state changed. */
    default boolean onPlayerLeft(Map<String, Object> state, String playerId) {
        return false;
    }

    /** A player who left rejoined the same room. Return true if changed. */
    default boolean onPlayerRejoined(Map<String, Object> state, String playerId) {
        return false;
    }
}
