package com.boardverse.ws;

import com.boardverse.domain.User;
import com.boardverse.repo.UserRepository;
import com.boardverse.service.AuthService;
import com.boardverse.service.DmService;
import com.boardverse.service.Dtos;
import com.boardverse.service.RoomService;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;

import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Raw-JSON WebSocket protocol (no STOMP/CDN client needed).
 * Connect: ws://host/ws?token=&lt;JWT&gt;
 *
 * Client -> server:
 *   {"type":"CREATE_ROOM","gameId":"ludo","vsBot":true,"roomSize":4}
 *   {"type":"JOIN_ROOM","code":"ABC123"}
 *   {"type":"START_GAME","code":"ABC123"}
 *   {"type":"MOVE","code":"ABC123","move":{...game-specific...}}
 *   {"type":"CHAT","code":"ABC123","text":"gg"}
 *   {"type":"DM_SEND","toUserId":"7","text":"hi","clientTag":"..."}
 *   {"type":"DM_READ","userId":"7"}
 *   {"type":"LEAVE_ROOM","code":"ABC123"}
 *   {"type":"REMATCH","code":"ABC123","action":"request|accept|decline"}
 *   {"type":"PING"}
 * Server -> client:
 *   WELCOME {user, online:[userIds]}, PRESENCE {online}, LOBBY {rooms},
 *   ROOM_UPDATE {room}, CHAT {code, from, text, at}, FEED_POST {post},
 *   DM_MESSAGE {message, clientTag},
 *   ERROR {message}, PONG
 */
@Component
public class GameWebSocketHandler extends TextWebSocketHandler {

    private final AuthService auth;
    private final UserRepository users;
    private final RoomService rooms;
    private final DmService dm;
    private final PresenceService presence;
    private final ObjectMapper json = new ObjectMapper();

    public GameWebSocketHandler(AuthService auth, UserRepository users,
                                RoomService rooms, DmService dm, PresenceService presence) {
        this.auth = auth;
        this.users = users;
        this.rooms = rooms;
        this.dm = dm;
        this.presence = presence;
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession session) throws Exception {
        String token = queryParam(session, "token");
        User user = auth.authenticate(token).orElse(null);
        if (user == null) {
            session.close(CloseStatus.NOT_ACCEPTABLE.withReason("Invalid or missing token"));
            return;
        }
        String uid = String.valueOf(user.getId());
        presence.register(uid, session);
        Map<String, Object> welcome = new LinkedHashMap<>();
        welcome.put("type", "WELCOME");
        welcome.put("user", Dtos.user(user));
        welcome.put("online", presence.onlineUserIds());
        welcome.put("dmUnread", dm.unreadCounts(user));
        presence.send(session, welcome);
        presence.send(session, Map.of("type", "LOBBY", "rooms", rooms.openRooms()));
        broadcastPresence();
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) {
        String uid = presence.userOf(session);
        if (uid == null) return;
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> msg = json.readValue(message.getPayload(), Map.class);
            String type = String.valueOf(msg.getOrDefault("type", ""));
            User user = users.findById(Long.parseLong(uid))
                    .orElseThrow(() -> new IllegalArgumentException("User not found"));
            switch (type) {
                case "PING" -> presence.send(session, Map.of("type", "PONG"));
                case "CREATE_ROOM" -> {
                    Map<String, Object> options = new LinkedHashMap<>();
                    if (msg.get("rounds") instanceof Number r) {
                        options.put("rounds", r.intValue());
                    }
                    var room = rooms.createRoom(user,
                            String.valueOf(msg.get("gameId")),
                            Boolean.TRUE.equals(msg.get("vsBot")),
                            msg.get("roomSize") instanceof Number n ? n.intValue() : 0,
                            options);
                    presence.send(session, Map.of("type", "ROOM_UPDATE",
                            "room", rooms.roomView(room, uid)));
                }
                case "JOIN_ROOM" -> {
                    var room = rooms.joinRoom(user, String.valueOf(msg.get("code")));
                    presence.send(session, Map.of("type", "ROOM_UPDATE",
                            "room", rooms.roomView(room, uid)));
                }
                case "START_GAME" -> rooms.startRoom(user, String.valueOf(msg.get("code")));
                case "MOVE" -> {
                    @SuppressWarnings("unchecked")
                    Map<String, Object> move = (Map<String, Object>) msg.getOrDefault("move", Map.of());
                    rooms.makeMove(user, String.valueOf(msg.get("code")), move);
                }
                case "CHAT" -> {
                    String code = String.valueOf(msg.get("code"));
                    String text = String.valueOf(msg.getOrDefault("text", "")).trim();
                    if (!text.isEmpty()) {
                        var room = rooms.requireRoom(code);
                        Map<String, Object> chat = new LinkedHashMap<>();
                        chat.put("type", "CHAT");
                        chat.put("code", roomViewCode(room));
                        chat.put("from", Dtos.user(user));
                        chat.put("text", text.length() > 500 ? text.substring(0, 500) : text);
                        chat.put("at", System.currentTimeMillis());
                        // send to every human seat in the room
                        @SuppressWarnings("unchecked")
                        var seats = (java.util.List<Map<String, Object>>) rooms.roomView(room).get("seats");
                        for (Map<String, Object> seat : seats) {
                            if (!Boolean.TRUE.equals(seat.get("bot"))) {
                                presence.sendToUser(String.valueOf(seat.get("id")), chat);
                            }
                        }
                    }
                }
                case "LEAVE_ROOM" -> rooms.leaveRoom(user, String.valueOf(msg.get("code")));
                case "REMATCH" -> rooms.rematch(user,
                        String.valueOf(msg.get("code")),
                        String.valueOf(msg.getOrDefault("action", "request")));
                case "DM_SEND" -> {
                    // Persist first (offline recipient reads on open), then
                    // push to recipient + echo to sender's sessions so the
                    // optimistic bubble can dedupe by clientTag.
                    Long toId = msg.get("toUserId") instanceof Number n
                            ? n.longValue()
                            : Long.parseLong(String.valueOf(msg.get("toUserId")));
                    Map<String, Object> saved = dm.send(user, toId,
                            String.valueOf(msg.getOrDefault("text", "")));
                    Map<String, Object> push = new LinkedHashMap<>();
                    push.put("type", "DM_MESSAGE");
                    push.put("message", saved);
                    if (msg.get("clientTag") != null) {
                        push.put("clientTag", String.valueOf(msg.get("clientTag")));
                    }
                    presence.sendToUser(String.valueOf(toId), push);
                    presence.sendToUser(uid, push);
                }
                case "DM_READ" -> {
                    Long otherId = msg.get("userId") instanceof Number n
                            ? n.longValue()
                            : Long.parseLong(String.valueOf(msg.get("userId")));
                    dm.markRead(user, otherId);
                }
                default -> presence.send(session,
                        Map.of("type", "ERROR", "message", "Unknown message type: " + type));
            }
        } catch (Exception e) {
            presence.send(session, Map.of("type", "ERROR",
                    "message", e.getMessage() == null ? "Something went wrong" : e.getMessage()));
        }
    }

    private String roomViewCode(RoomService.Room room) {
        return String.valueOf(rooms.roomView(room).get("code"));
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        if (presence.unregister(session) != null) {
            broadcastPresence();
        }
    }

    private void broadcastPresence() {
        presence.broadcast(Map.of("type", "PRESENCE", "online", presence.onlineUserIds()));
    }

    private String queryParam(WebSocketSession session, String name) {
        if (session.getUri() == null || session.getUri().getQuery() == null) return null;
        for (String pair : session.getUri().getQuery().split("&")) {
            String[] kv = pair.split("=", 2);
            if (kv.length == 2 && kv[0].equals(name)) {
                return URLDecoder.decode(kv[1], StandardCharsets.UTF_8);
            }
        }
        return null;
    }
}
