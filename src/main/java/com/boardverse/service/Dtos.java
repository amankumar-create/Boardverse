package com.boardverse.service;

import com.boardverse.domain.Comment;
import com.boardverse.domain.DirectMessage;
import com.boardverse.domain.Post;
import com.boardverse.domain.User;

import java.util.LinkedHashMap;
import java.util.Map;

/** JSON shapes returned by REST + embedded in WebSocket payloads. */
public final class Dtos {

    private Dtos() {}

    public static Map<String, Object> user(User u) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", String.valueOf(u.getId()));
        m.put("username", u.getUsername());
        m.put("displayName", u.getDisplayName());
        m.put("bio", u.getBio());
        m.put("avatarColor", u.getAvatarColor());
        // Avatar config rides along wherever avatarColor used to: friends,
        // leaderboard, feed, DM, profile. It is a column on the user row,
        // so this adds no queries (no N+1).
        m.put("avatar", AvatarCatalogue.parse(u.getAvatarConfig(), u.getAvatarColor()));
        m.put("points", u.getPoints());
        m.put("wins", u.getWins());
        m.put("gamesPlayed", u.getGamesPlayed());
        return m;
    }

    /** Own-profile shape: public fields + coin balance (never shown for others). */
    public static Map<String, Object> userWithCoins(User u) {
        Map<String, Object> m = user(u);
        m.put("coins", u.getCoins());
        return m;
    }

    public static Map<String, Object> post(Post p, long likes, long comments, boolean likedByMe) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", p.getId());
        m.put("author", user(p.getAuthor()));
        m.put("text", p.getText());
        m.put("kind", p.getKind());
        m.put("createdAt", p.getCreatedAt().toString());
        m.put("likes", likes);
        m.put("comments", comments);
        m.put("likedByMe", likedByMe);
        return m;
    }

    public static Map<String, Object> directMessage(DirectMessage m) {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("id", m.getId());
        out.put("from", user(m.getSender()));
        out.put("toId", String.valueOf(m.getRecipient().getId()));
        out.put("text", m.getText());
        out.put("at", m.getCreatedAt().toEpochMilli());
        out.put("read", m.getReadAt() != null);
        return out;
    }

    public static Map<String, Object> comment(Comment c) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", c.getId());
        m.put("author", user(c.getAuthor()));
        m.put("text", c.getText());
        m.put("createdAt", c.getCreatedAt().toString());
        return m;
    }
}
