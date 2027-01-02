package com.boardverse.service;

import com.boardverse.domain.User;
import com.boardverse.game.GamePlugin;
import com.boardverse.game.GameRegistry;
import com.boardverse.game.StateUtil;
import com.boardverse.ws.PresenceService;
import org.springframework.stereotype.Service;

import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.*;

/**
 * Server-authoritative room engine. It knows nothing about individual games:
 * every rule lives behind {@link GamePlugin}. Rooms are in-memory (single-node
 * monolith); see README for the Redis/multi-node path.
 */
@Service
public class RoomService {

    /** avatar = config snapshot at join (null for bots -> initial fallback). */
    public record Seat(String id, String displayName, boolean bot, String avatarColor,
                       Map<String, String> avatar) {
        static Seat of(User u) {
            return new Seat(String.valueOf(u.getId()), u.getDisplayName(), false,
                    u.getAvatarColor(),
                    AvatarCatalogue.parse(u.getAvatarConfig(), u.getAvatarColor()));
        }
    }

    public static class Room {
        final String code;
        final String gameId;
        final String hostId;
        /** Seats this room was created for (chosen room size, within plugin min/max). */
        final int capacity;
        final List<Seat> seats = new CopyOnWriteArrayList<>();
        volatile String status = "WAITING"; // WAITING | PLAYING | FINISHED
        volatile Map<String, Object> state;
        volatile boolean rewarded;
        /** Host-chosen game options from CREATE_ROOM (e.g. Punchline rounds). */
        volatile Map<String, Object> options = Map.of();
        /** Pending phase-deadline timer (simultaneous-phase games). */
        ScheduledFuture<?> phaseTimer;
        /** Bot seats with an action already scheduled (avoid duplicates). */
        final Set<String> botScheduled = ConcurrentHashMap.newKeySet();
        // Rematch negotiation (2-seat rooms, after FINISHED): who asked,
        // who said no, and who already left the finished room.
        volatile String rematchRequestedBy;
        volatile String rematchDeclinedBy;
        final Set<String> rematchLeft = ConcurrentHashMap.newKeySet();

        Room(String code, String gameId, String hostId, int capacity) {
            this.code = code;
            this.gameId = gameId;
            this.hostId = hostId;
            this.capacity = capacity;
        }
    }

    private static final String CODE_CHARS = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
    private final GameRegistry registry;
    private final SocialService social;
    private final PresenceService presence;
    private final Map<String, Room> rooms = new ConcurrentHashMap<>();
    private final SecureRandom random = new SecureRandom();
    private final ScheduledExecutorService botExecutor =
            Executors.newScheduledThreadPool(2, r -> {
                Thread t = new Thread(r, "bot-turns");
                t.setDaemon(true);
                return t;
            });

    public RoomService(GameRegistry registry, SocialService social, PresenceService presence) {
        this.registry = registry;
        this.social = social;
        this.presence = presence;
    }

    // ---------- lifecycle ----------
    public synchronized Room createRoom(User host, String gameId, boolean vsBot) {
        return createRoom(host, gameId, vsBot, 0);
    }

    /**
     * @param roomSize total seats chosen by the host; clamped to the game's
     *                 min/max (0 or absent = minimum). With vsBot, bots fill
     *                 every seat but the host's and the game starts at once;
     *                 otherwise the room waits for that many humans (host may
     *                 still start early once minPlayers are seated).
     */
    public synchronized Room createRoom(User host, String gameId, boolean vsBot, int roomSize) {
        return createRoom(host, gameId, vsBot, roomSize, Map.of());
    }

    public synchronized Room createRoom(User host, String gameId, boolean vsBot, int roomSize,
                                        Map<String, Object> options) {
        GamePlugin plugin = registry.require(gameId);
        int capacity = Math.max(plugin.minPlayers(),
                Math.min(plugin.maxPlayers(), roomSize <= 0 ? plugin.minPlayers() : roomSize));
        Room room = new Room(newCode(), gameId, String.valueOf(host.getId()), capacity);
        room.options = options == null ? Map.of() : options;
        room.seats.add(Seat.of(host));
        if (vsBot) {
            int bots = capacity - 1;
            for (int i = 0; i < bots; i++) {
                room.seats.add(new Seat("bot-" + room.code + "-" + i,
                        bots == 1 ? "BoardBot 🤖" : "BoardBot " + (i + 1) + " 🤖", true, "#9AA58A", null));
            }
        }
        rooms.put(room.code, room);
        if (vsBot) startGame(room);
        broadcastLobby();
        return room;
    }

    public synchronized Room joinRoom(User user, String code) {
        Room room = requireRoom(code);
        String uid = String.valueOf(user.getId());
        int existingSeat = -1;
        for (int i = 0; i < room.seats.size(); i++) {
            if (room.seats.get(i).id().equals(uid)) existingSeat = i;
        }
        if (existingSeat >= 0) {
            // Refresh identity snapshot (name/avatar may have changed).
            room.seats.set(existingSeat, Seat.of(user));
            if ("PLAYING".equals(room.status) && room.state != null) {
                synchronized (room) {
                    if (registry.require(room.gameId).onPlayerRejoined(room.state, uid)) {
                        afterMove(room);
                    }
                }
            }
            return room; // rejoin
        }
        if (!"WAITING".equals(room.status)) {
            throw new IllegalArgumentException("Game already started");
        }
        if (room.seats.size() >= room.capacity) {
            throw new IllegalArgumentException("Room is full");
        }
        room.seats.add(Seat.of(user));
        broadcastRoom(room);
        broadcastLobby();
        return room;
    }

    public synchronized Room startRoom(User user, String code) {
        Room room = requireRoom(code);
        if (!room.hostId.equals(String.valueOf(user.getId()))) {
            throw new IllegalArgumentException("Only the host can start the game");
        }
        startGame(room);
        broadcastLobby();
        return room;
    }

    private void startGame(Room room) {
        GamePlugin plugin = registry.require(room.gameId);
        if (room.seats.size() < plugin.minPlayers()) {
            throw new IllegalArgumentException(
                    "Need at least " + plugin.minPlayers() + " players to start");
        }
        List<String> playerIds = room.seats.stream().map(Seat::id).toList();
        room.state = plugin.initialState(playerIds, room.options);
        room.status = "PLAYING";
        room.rewarded = false;
        afterMove(room);
    }

    public synchronized void leaveRoom(User user, String code) {
        Room room = rooms.get(normalize(code));
        if (room == null) return;
        String uid = String.valueOf(user.getId());
        if ("WAITING".equals(room.status)) {
            room.seats.removeIf(s -> s.id().equals(uid));
            if (room.seats.stream().noneMatch(s -> !s.bot())) {
                rooms.remove(room.code);
            } else {
                broadcastRoom(room);
            }
            broadcastLobby();
        }
        // Mid-game leave: seat stays so the match can finish / player can
        // rejoin; the plugin may mark them inactive so phases don't wait.
        if ("PLAYING".equals(room.status) && room.state != null
                && room.seats.stream().anyMatch(s -> s.id().equals(uid))) {
            synchronized (room) {
                if (registry.require(room.gameId).onPlayerLeft(room.state, uid)) {
                    afterMove(room);
                }
            }
        }
        // Finished-room leave: seat stays (result screen still names both
        // players) but any pending rematch dies and the other player sees
        // they are gone. Room is dropped once every human has left.
        if ("FINISHED".equals(room.status)
                && room.seats.stream().anyMatch(s -> s.id().equals(uid))) {
            synchronized (room) {
                room.rematchLeft.add(uid);
                if (uid.equals(room.rematchRequestedBy)) {
                    room.rematchRequestedBy = null;
                }
                if (room.seats.stream().filter(s -> !s.bot())
                        .allMatch(s -> room.rematchLeft.contains(s.id()))) {
                    rooms.remove(room.code);
                } else {
                    broadcastRoom(room);
                }
            }
        }
    }

    // ---------- rematch (2-seat rooms) ----------
    /**
     * Rematch negotiation after a 2-player match. action is one of
     * request | accept | decline. A request against a bot restarts at
     * once (bot auto-accepts); against a human it pends until they accept
     * (or tap Rematch themselves, which counts as accepting), decline, or
     * leave. Restart swaps seats so colours/first move alternate.
     */
    public void rematch(User user, String code, String action) {
        Room room = requireRoom(code);
        String uid = String.valueOf(user.getId());
        synchronized (room) {
            if (!"FINISHED".equals(room.status)) {
                throw new IllegalArgumentException("Match is not finished");
            }
            if (room.seats.size() != 2) {
                throw new IllegalArgumentException("Rematch is for 2-player matches");
            }
            room.seats.stream().filter(s -> s.id().equals(uid))
                    .findFirst().orElseThrow(
                            () -> new IllegalArgumentException("Not in this room"));
            Seat other = room.seats.stream().filter(s -> !s.id().equals(uid))
                    .findFirst().orElseThrow();
            switch (action == null ? "" : action) {
                case "request", "accept" -> {
                    if (other.bot()) {
                        restartRematch(room);
                        return;
                    }
                    if (room.rematchLeft.contains(other.id())) {
                        throw new IllegalArgumentException(
                                other.displayName() + " already left");
                    }
                    if (other.id().equals(room.rematchRequestedBy)) {
                        restartRematch(room); // both tapped: go
                        return;
                    }
                    if (uid.equals(room.rematchDeclinedBy)) {
                        room.rematchDeclinedBy = null; // changed my mind
                    }
                    room.rematchRequestedBy = uid;
                    broadcastRoom(room);
                }
                case "decline" -> {
                    if (uid.equals(room.rematchRequestedBy)) {
                        room.rematchRequestedBy = null; // cancel my own ask
                    } else if (other.id().equals(room.rematchRequestedBy)) {
                        room.rematchRequestedBy = null;
                        room.rematchDeclinedBy = uid;
                    }
                    broadcastRoom(room);
                }
                default -> throw new IllegalArgumentException(
                        "Unknown rematch action: " + action);
            }
        }
    }

    /** Fresh match in the same room: seats swap, points record anew. */
    private void restartRematch(Room room) {
        Seat first = room.seats.get(0);
        room.seats.set(0, room.seats.get(1));
        room.seats.set(1, first);
        room.rematchRequestedBy = null;
        room.rematchDeclinedBy = null;
        room.rematchLeft.clear();
        room.botScheduled.clear();
        // startGame re-inits plugin state with the swapped seat order and
        // resets rewarded, so this match's result records separately.
        startGame(room);
        broadcastLobby(); // live human game reappears in Rooms tab
    }

    // ---------- gameplay ----------
    public void makeMove(User user, String code, Map<String, Object> move) {
        Room room = requireRoom(code);
        synchronized (room) {
            if (!"PLAYING".equals(room.status)) {
                throw new IllegalArgumentException("Game is not in progress");
            }
            GamePlugin plugin = registry.require(room.gameId);
            plugin.applyMove(room.state, String.valueOf(user.getId()), move);
            afterMove(room);
        }
    }

    private void afterMove(Room room) {
        boolean finishedNow = false;
        if (StateUtil.finished(room.state) && !"FINISHED".equals(room.status)) {
            room.status = "FINISHED";
            rewardOnce(room);
            finishedNow = true;
        }
        broadcastRoom(room);
        // The open-rooms list only changes when a room leaves WAITING or
        // finishes; broadcasting the full lobby to everyone on every move
        // was pure payload on a free-tier CPU. Create/join/start/leave
        // already broadcast it.
        if (finishedNow) broadcastLobby();
        schedulePhaseTimer(room);
        maybeBotTurn(room);
    }

    /**
     * Simultaneous-phase games publish phaseDeadline (epoch ms) + phaseSeq
     * in state. One timer per room on the shared executor; rescheduled after
     * every move, keyed on phaseSeq so a timer for an already-advanced
     * phase (everyone acted early) fires as a no-op. No thread per room.
     */
    private void schedulePhaseTimer(Room room) {
        if (room.phaseTimer != null) {
            room.phaseTimer.cancel(false);
            room.phaseTimer = null;
        }
        if (!"PLAYING".equals(room.status) || room.state == null) return;
        if (!(room.state.get("phaseDeadline") instanceof Number deadline)) return;
        Object seq = room.state.get("phaseSeq");
        long delay = Math.max(0, deadline.longValue() - System.currentTimeMillis());
        room.phaseTimer = botExecutor.schedule(() -> {
            synchronized (room) {
                if (!"PLAYING".equals(room.status) || room.state == null) return;
                if (!Objects.equals(seq, room.state.get("phaseSeq"))) return;
                if (registry.require(room.gameId).onPhaseTimeout(room.state)) {
                    afterMove(room);
                }
            }
        }, delay, TimeUnit.MILLISECONDS);
    }

    private void maybeBotTurn(Room room) {
        if (!"PLAYING".equals(room.status) || room.state == null) return;
        GamePlugin plugin = registry.require(room.gameId);
        for (String actorId : plugin.pendingActors(room.state)) {
            Seat seat = room.seats.stream().filter(s -> s.id().equals(actorId))
                    .findFirst().orElse(null);
            if (seat == null || !seat.bot()) continue;
            if (!room.botScheduled.add(seat.id())) continue;
            // Floor of 1s from turn start (this scheduling point, right
            // after the previous move was broadcast) so bot moves never
            // feel instant/jittery, whatever a plugin asks for. Bot
            // compute time adds on top; each chained bot turn reschedules
            // through afterMove, so every bot gets its own >=1s wait.
            long delay = Math.max(1_000, plugin.botDelayMillis(room.state, seat.id()));
            botExecutor.schedule(() -> {
                synchronized (room) {
                    room.botScheduled.remove(seat.id());
                    if (!"PLAYING".equals(room.status) || room.state == null) return;
                    // Phase may have advanced while waiting (timer/early
                    // completion); only act if still a pending actor.
                    if (!plugin.pendingActors(room.state).contains(seat.id())) return;
                    try {
                        Map<String, Object> move = plugin.botMove(room.state, seat.id());
                        plugin.applyMove(room.state, seat.id(), move);
                    } catch (RuntimeException e) {
                        // A bot bug must not wedge the room. Turn-based games
                        // pass the turn; simultaneous games rely on the phase
                        // deadline to move on without this bot.
                        if (plugin.pendingActors(room.state).size() <= 1
                                && StateUtil.currentPlayer(room.state).equals(seat.id())) {
                            StateUtil.advanceTurn(room.state);
                        }
                        room.state.put("lastEvent", "Bot skipped a turn");
                    }
                    afterMove(room);
                }
            }, delay, TimeUnit.MILLISECONDS);
        }
    }

    private void rewardOnce(Room room) {
        if (room.rewarded) return;
        room.rewarded = true;
        GamePlugin plugin = registry.require(room.gameId);
        List<String> humans = room.seats.stream().filter(s -> !s.bot()).map(Seat::id).toList();
        List<String> winnerIds = new ArrayList<>();
        if (room.state.get("winners") instanceof List<?> ws) {
            for (Object w : ws) winnerIds.add(String.valueOf(w));
        } else if (room.state.get("winner") != null) {
            winnerIds.add(room.state.get("winner").toString());
        }
        Map<String, Object> post = social.recordMatchResult(
                plugin.name(), humans, winnerIds);
        if (post != null) {
            presence.broadcast(Map.of("type", "FEED_POST", "post", post));
        }
    }

    // ---------- views / broadcast ----------
    public Map<String, Object> roomView(Room room) {
        return roomView(room, null);
    }

    /** Room as one viewer sees it (hidden-info games differ per viewer). */
    public Map<String, Object> roomView(Room room, String viewerId) {
        GamePlugin plugin = registry.require(room.gameId);
        Map<String, Object> view = new LinkedHashMap<>();
        view.put("code", room.code);
        view.put("gameId", room.gameId);
        view.put("gameName", plugin.name());
        view.put("hostId", room.hostId);
        view.put("status", room.status);
        view.put("minPlayers", plugin.minPlayers());
        view.put("maxPlayers", room.capacity);
        view.put("seats", room.seats.stream().map(s -> {
            Map<String, Object> seat = new LinkedHashMap<>();
            seat.put("id", s.id());
            seat.put("displayName", s.displayName());
            seat.put("bot", s.bot());
            seat.put("avatarColor", s.avatarColor());
            if (s.avatar() != null) seat.put("avatar", s.avatar());
            seat.put("wins", s.bot() ? 0 : social.winsOf(s.id()));
            seat.put("online", s.bot() || presence.isOnline(s.id()));
            return seat;
        }).toList());
        view.put("state", registry.require(room.gameId).publicState(room.state, viewerId));
        view.put("rematchRequestedBy", room.rematchRequestedBy);
        view.put("rematchDeclinedBy", room.rematchDeclinedBy);
        view.put("rematchLeft", List.copyOf(room.rematchLeft));
        return view;
    }

    /**
     * Rooms tab list: every WAITING room (joinable) plus live all-human
     * games (shown with a LIVE badge, not joinable). Bot games are private
     * practice, not lobby activity, so PLAYING rooms with bots are hidden;
     * FINISHED rooms drop off. Joinable rooms sort first.
     */
    public List<Map<String, Object>> openRooms() {
        return rooms.values().stream()
                .filter(r -> "WAITING".equals(r.status)
                        || ("PLAYING".equals(r.status)
                            && r.seats.stream().noneMatch(Seat::bot)))
                .sorted(Comparator
                        .comparingInt((Room r) -> "WAITING".equals(r.status) ? 0 : 1)
                        .thenComparing(r -> r.code))
                .map(r -> {
                    Map<String, Object> v = roomView(r);
                    v.remove("state");
                    return v;
                })
                .toList();
    }

    public void broadcastRoom(Room room) {
        for (Seat seat : room.seats) {
            if (!seat.bot()) {
                presence.sendToUser(seat.id(), Map.of(
                        "type", "ROOM_UPDATE", "room", roomView(room, seat.id())));
            }
        }
    }

    public void broadcastLobby() {
        presence.broadcast(Map.of("type", "LOBBY", "rooms", openRooms()));
    }

    public Room requireRoom(String code) {
        Room room = rooms.get(normalize(code));
        if (room == null) throw new IllegalArgumentException("Room not found: " + code);
        return room;
    }

    public Optional<Room> findRoom(String code) {
        return Optional.ofNullable(rooms.get(normalize(code)));
    }

    private String normalize(String code) {
        return code == null ? "" : code.trim().toUpperCase();
    }

    private String newCode() {
        StringBuilder sb = new StringBuilder();
        do {
            sb.setLength(0);
            for (int i = 0; i < 6; i++) sb.append(CODE_CHARS.charAt(random.nextInt(CODE_CHARS.length())));
        } while (rooms.containsKey(sb.toString()));
        return sb.toString();
    }
}
