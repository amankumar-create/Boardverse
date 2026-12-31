package com.boardverse.ws;

import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;

import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/** Tracks live WebSocket sessions per user; sends JSON messages. */
@Service
public class PresenceService {

    private final ObjectMapper json = new ObjectMapper();
    private final Map<String, Set<WebSocketSession>> sessionsByUser = new ConcurrentHashMap<>();
    private final Map<String, String> userBySession = new ConcurrentHashMap<>();

    public void register(String userId, WebSocketSession session) {
        sessionsByUser.computeIfAbsent(userId, k -> ConcurrentHashMap.newKeySet()).add(session);
        userBySession.put(session.getId(), userId);
    }

    public String unregister(WebSocketSession session) {
        String userId = userBySession.remove(session.getId());
        if (userId != null) {
            Set<WebSocketSession> set = sessionsByUser.get(userId);
            if (set != null) {
                set.remove(session);
                if (set.isEmpty()) sessionsByUser.remove(userId);
            }
        }
        return userId;
    }

    public String userOf(WebSocketSession session) {
        return userBySession.get(session.getId());
    }

    public boolean isOnline(String userId) {
        return sessionsByUser.containsKey(userId);
    }

    public Set<String> onlineUserIds() {
        return Set.copyOf(sessionsByUser.keySet());
    }

    public void send(WebSocketSession session, Map<String, Object> message) {
        try {
            if (session.isOpen()) {
                synchronized (session) {
                    session.sendMessage(new TextMessage(json.writeValueAsString(message)));
                }
            }
        } catch (Exception ignored) {
            // dead socket; cleanup happens in afterConnectionClosed
        }
    }

    public void sendToUser(String userId, Map<String, Object> message) {
        Set<WebSocketSession> set = sessionsByUser.getOrDefault(userId, Set.of());
        for (WebSocketSession session : set) send(session, message);
    }

    public void broadcast(Map<String, Object> message) {
        for (String userId : sessionsByUser.keySet()) sendToUser(userId, message);
    }
}
