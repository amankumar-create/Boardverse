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

    public record Seat(String id, String displayName, boolean bot, String avatarColor) {}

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
        GamePlugin plugin = registry.require(gameId);
        int capacity = Math.max(plugin.minPlayers(),
                Math.min(plugin.maxPlayers(), roomSize <= 0 ? plugin.minPlayers() : roomSize));
        Room room = new Room(newCode(), gameId, String.valueOf(host.getId()), capacity);
        room.seats.add(new Seat(String.valueOf(host.getId()), host.getDisplayName(), false, host.getAvatarColor()));
        if (vsBot) {
            int bots = capacity - 1;
            for (int i = 0; i < bots; i++) {
                room.seats.add(new Seat("bot-" + room.code + "-" + i,
                        bots == 1 ? "BoardBot 🤖" : "BoardBot " + (i + 1) + " 🤖", true, "#9AA58A"));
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
        if (room.seats.stream().anyMatch(s -> s.id().equals(uid))) return room; // rejoin
        if (!"WAITING".equals(room.status)) {
            throw new IllegalArgumentException("Game already started");
        }
        if (room.seats.size() >= room.capacity) {
            throw new IllegalArgumentException("Room is full");
        }
        room.seats.add(new Seat(uid, user.getDisplayName(), false, user.getAvatarColor()));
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
        room.state = plugin.initialState(playerIds);
        room.status = "PLAYING";
        room.rewarded = false;
        broadcastRoom(room);
        maybeBotTurn(room);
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
        // Mid-game leave: seat stays so the match can finish / player can rejoin.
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
        maybeBotTurn(room);
    }

    private void maybeBotTurn(Room room) {
        if (!"PLAYING".equals(room.status) || room.state == null) return;
        String current = StateUtil.currentPlayer(room.state);
        Seat seat = room.seats.stream().filter(s -> s.id().equals(current)).findFirst().orElse(null);
        if (seat == null || !seat.bot()) return;
        botExecutor.schedule(() -> {
            synchronized (room) {
                if (!"PLAYING".equals(room.status)) return;
                if (!StateUtil.currentPlayer(room.state).equals(seat.id())) return;
                GamePlugin plugin = registry.require(room.gameId);
                try {
                    Map<String, Object> move = plugin.botMove(room.state, seat.id());
                    plugin.applyMove(room.state, seat.id(), move);
                } catch (RuntimeException e) {
                    // A bot bug must not wedge the room: pass the turn.
                    StateUtil.advanceTurn(room.state);
                    room.state.put("lastEvent", "Bot skipped a turn");
                }
                afterMove(room);
            }
        }, 350, TimeUnit.MILLISECONDS);
    }

    private void rewardOnce(Room room) {
        if (room.rewarded) return;
        room.rewarded = true;
        GamePlugin plugin = registry.require(room.gameId);
        List<String> humans = room.seats.stream().filter(s -> !s.bot()).map(Seat::id).toList();
        Object winner = room.state.get("winner");
        Map<String, Object> post = social.recordMatchResult(
                plugin.name(), humans, winner == null ? null : winner.toString());
        if (post != null) {
            presence.broadcast(Map.of("type", "FEED_POST", "post", post));
        }
    }

    // ---------- views / broadcast ----------
    public Map<String, Object> roomView(Room room) {
        GamePlugin plugin = registry.require(room.gameId);
        Map<String, Object> view = new LinkedHashMap<>();
        view.put("code", room.code);
        view.put("gameId", room.gameId);
        view.put("gameName", plugin.name());
        view.put("hostId", room.hostId);
        view.put("status", room.status);
        view.put("minPlayers", plugin.minPlayers());
        view.put("maxPlayers", room.capacity);
        view.put("seats", room.seats.stream().map(s -> Map.of(
                "id", s.id(), "displayName", s.displayName(), "bot", s.bot(),
                "avatarColor", s.avatarColor(),
                "online", s.bot() || presence.isOnline(s.id()))).toList());
        view.put("state", publicState(room.state));
        return view;
    }

    /**
     * State as clients may see it: a shallow copy without server-only keys
     * (keys starting with "_" plus chess positionHistory, which grows every
     * move and is only needed server-side for threefold repetition).
     * room.state itself is never mutated here.
     */
    private Map<String, Object> publicState(Map<String, Object> state) {
        if (state == null) return null;
        Map<String, Object> copy = new LinkedHashMap<>(state);
        copy.keySet().removeIf(k -> k.startsWith("_") || k.equals("positionHistory"));
        return copy;
    }

    public List<Map<String, Object>> openRooms() {
        return rooms.values().stream()
                .filter(r -> "WAITING".equals(r.status))
                .map(r -> {
                    Map<String, Object> v = roomView(r);
                    v.remove("state");
                    return v;
                })
                .toList();
    }

    public void broadcastRoom(Room room) {
        Map<String, Object> msg = Map.of("type", "ROOM_UPDATE", "room", roomView(room));
        for (Seat seat : room.seats) {
            if (!seat.bot()) presence.sendToUser(seat.id(), msg);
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
