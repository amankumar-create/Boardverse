package com.boardverse.service;

import com.boardverse.domain.DirectMessage;
import com.boardverse.domain.Friendship;
import com.boardverse.domain.User;
import com.boardverse.repo.DirectMessageRepository;
import com.boardverse.repo.FriendshipRepository;
import com.boardverse.repo.UserRepository;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 1:1 personal chat between friends. Messages persist (offline recipients
 * see them on open); realtime delivery is the WebSocket handler's job.
 * Only accepted friends may DM each other.
 */
@Service
public class DmService {

    public static final int MAX_TEXT = 500;
    public static final int HISTORY_LIMIT = 100;

    private final UserRepository users;
    private final FriendshipRepository friendships;
    private final DirectMessageRepository messages;

    public DmService(UserRepository users, FriendshipRepository friendships,
                     DirectMessageRepository messages) {
        this.users = users;
        this.friendships = friendships;
        this.messages = messages;
    }

    public boolean areFriends(User a, User b) {
        return friendships.findByRequesterAndAddressee(a, b)
                .or(() -> friendships.findByRequesterAndAddressee(b, a))
                .map(f -> f.getStatus() == Friendship.Status.ACCEPTED)
                .orElse(false);
    }

    private User requireFriend(User me, Long otherId) {
        User other = users.findById(otherId == null ? -1 : otherId)
                .orElseThrow(() -> new IllegalArgumentException("User not found"));
        if (other.getId().equals(me.getId())) {
            throw new IllegalArgumentException("You can't message yourself");
        }
        if (!areFriends(me, other)) {
            throw new IllegalArgumentException(
                    "You can only message friends — add " + other.getDisplayName() + " first");
        }
        return other;
    }

    @Transactional
    public Map<String, Object> send(User me, Long otherId, String text) {
        String clean = text == null ? "" : text.trim();
        if (clean.isEmpty()) throw new IllegalArgumentException("Message is empty");
        if (clean.length() > MAX_TEXT) clean = clean.substring(0, MAX_TEXT);
        User other = requireFriend(me, otherId);
        return Dtos.directMessage(messages.save(new DirectMessage(me, other, clean)));
    }

    /** Last HISTORY_LIMIT messages, chronological. Opening marks theirs read. */
    @Transactional
    public List<Map<String, Object>> history(User me, Long otherId) {
        User other = requireFriend(me, otherId);
        List<DirectMessage> page = new ArrayList<>(
                messages.conversation(me, other, PageRequest.of(0, HISTORY_LIMIT)));
        Collections.reverse(page);
        messages.markRead(me, other, Instant.now());
        return page.stream().map(Dtos::directMessage).toList();
    }

    @Transactional
    public void markRead(User me, Long otherId) {
        User other = users.findById(otherId == null ? -1 : otherId)
                .orElseThrow(() -> new IllegalArgumentException("User not found"));
        messages.markRead(me, other, Instant.now());
    }

    /** Unread count per sender id (string keys, JSON-friendly). */
    @Transactional(readOnly = true)
    public Map<String, Long> unreadCounts(User me) {
        Map<String, Long> out = new LinkedHashMap<>();
        for (Object[] row : messages.unreadCounts(me)) {
            out.put(String.valueOf(row[0]), ((Number) row[1]).longValue());
        }
        return out;
    }
}
