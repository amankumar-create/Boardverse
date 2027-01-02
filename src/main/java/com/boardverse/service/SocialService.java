package com.boardverse.service;

import com.boardverse.domain.*;
import com.boardverse.repo.*;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Feed, likes, comments, friends, leaderboard, profiles, match rewards. */
@Service
public class SocialService {

    private final UserRepository users;
    private final FriendshipRepository friendships;
    private final PostRepository posts;
    private final PostLikeRepository likes;
    private final CommentRepository comments;

    public SocialService(UserRepository users, FriendshipRepository friendships,
                         PostRepository posts, PostLikeRepository likes,
                         CommentRepository comments) {
        this.users = users;
        this.friendships = friendships;
        this.posts = posts;
        this.likes = likes;
        this.comments = comments;
    }

    // ---------- feed ----------
    @Transactional(readOnly = true)
    public List<Map<String, Object>> feed(User me) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (Post p : posts.findTop50ByOrderByCreatedAtDesc()) {
            out.add(Dtos.post(p, likes.countByPost(p), comments.countByPost(p),
                    likes.existsByPostAndUser(p, me)));
        }
        return out;
    }

    @Transactional
    public Map<String, Object> createPost(User me, String text) {
        return createPost(me, text, null);
    }

    @Transactional
    public Map<String, Object> createPost(User me, String text, String kind) {
        if (text == null || text.isBlank()) throw new IllegalArgumentException("Post text is empty");
        Post p = posts.save(new Post(me, text.trim(), kind));
        return Dtos.post(p, 0, 0, false);
    }

    @Transactional
    public Map<String, Object> toggleLike(User me, Long postId) {
        Post p = posts.findById(postId)
                .orElseThrow(() -> new IllegalArgumentException("Post not found"));
        boolean liked;
        if (likes.existsByPostAndUser(p, me)) {
            likes.deleteByPostAndUser(p, me);
            liked = false;
        } else {
            likes.save(new PostLike(p, me));
            liked = true;
        }
        return Map.of("postId", postId, "liked", liked, "likes", likes.countByPost(p));
    }

    @Transactional(readOnly = true)
    public List<Map<String, Object>> commentsOf(Long postId) {
        Post p = posts.findById(postId)
                .orElseThrow(() -> new IllegalArgumentException("Post not found"));
        return comments.findByPostOrderByCreatedAtAsc(p).stream().map(Dtos::comment).toList();
    }

    @Transactional
    public Map<String, Object> addComment(User me, Long postId, String text) {
        if (text == null || text.isBlank()) throw new IllegalArgumentException("Comment is empty");
        Post p = posts.findById(postId)
                .orElseThrow(() -> new IllegalArgumentException("Post not found"));
        return Dtos.comment(comments.save(new Comment(p, me, text.trim())));
    }

    // ---------- friends ----------
    @Transactional
    public Map<String, Object> requestFriend(User me, String username) {
        User other = users.findByUsername(username == null ? "" : username.trim().toLowerCase())
                .orElseThrow(() -> new IllegalArgumentException("No user with that username"));
        if (other.getId().equals(me.getId())) {
            throw new IllegalArgumentException("You can't friend yourself");
        }
        var existing = friendships.findByRequesterAndAddressee(me, other)
                .or(() -> friendships.findByRequesterAndAddressee(other, me));
        if (existing.isPresent()) {
            Friendship f = existing.get();
            if (f.getStatus() == Friendship.Status.ACCEPTED) {
                throw new IllegalArgumentException("Already friends");
            }
            if (f.getAddressee().getId().equals(me.getId())) {
                f.setStatus(Friendship.Status.ACCEPTED); // they asked first -> accept
                friendships.save(f);
                return Map.of("status", "ACCEPTED", "user", Dtos.user(other));
            }
            throw new IllegalArgumentException("Request already sent");
        }
        friendships.save(new Friendship(me, other));
        return Map.of("status", "PENDING", "user", Dtos.user(other));
    }

    @Transactional
    public Map<String, Object> acceptFriend(User me, Long friendshipId) {
        Friendship f = friendships.findById(friendshipId)
                .orElseThrow(() -> new IllegalArgumentException("Request not found"));
        if (!f.getAddressee().getId().equals(me.getId())) {
            throw new IllegalArgumentException("Only the recipient can accept");
        }
        f.setStatus(Friendship.Status.ACCEPTED);
        friendships.save(f);
        return Map.of("status", "ACCEPTED", "user", Dtos.user(f.getRequester()));
    }

    @Transactional(readOnly = true)
    public Map<String, Object> friendsOf(User me) {
        List<Map<String, Object>> friends = new ArrayList<>();
        List<Map<String, Object>> incoming = new ArrayList<>();
        List<Map<String, Object>> outgoing = new ArrayList<>();
        for (Friendship f : friendships.findByRequesterOrAddressee(me, me)) {
            boolean iAmRequester = f.getRequester().getId().equals(me.getId());
            User other = iAmRequester ? f.getAddressee() : f.getRequester();
            Map<String, Object> entry = new LinkedHashMap<>();
            entry.put("friendshipId", f.getId());
            entry.put("user", Dtos.user(other));
            if (f.getStatus() == Friendship.Status.ACCEPTED) friends.add(entry);
            else if (iAmRequester) outgoing.add(entry);
            else incoming.add(entry);
        }
        return Map.of("friends", friends, "incoming", incoming, "outgoing", outgoing);
    }

    @Transactional(readOnly = true)
    public List<Map<String, Object>> searchUsers(User me, String query) {
        if (query == null || query.isBlank()) return List.of();
        return users.findByUsernameContainingIgnoreCaseOrDisplayNameContainingIgnoreCase(query, query)
                .stream()
                .filter(u -> !u.getId().equals(me.getId()))
                .limit(20)
                .map(Dtos::user)
                .toList();
    }

    // ---------- leaderboard / profile / rewards ----------
    @Transactional(readOnly = true)
    public List<Map<String, Object>> leaderboard() {
        List<Map<String, Object>> out = new ArrayList<>();
        int rank = 1;
        for (User u : users.findTop50ByOrderByPointsDescWinsDesc()) {
            Map<String, Object> entry = Dtos.user(u);
            entry.put("rank", rank++);
            out.add(entry);
        }
        return out;
    }

    public static final int MAX_BIO = 160;

    @Transactional
    public Map<String, Object> updateProfile(User me, String displayName, String bio, String avatarColor) {
        if (displayName != null && !displayName.isBlank()) me.setDisplayName(displayName.trim());
        if (bio != null) {
            String clean = bio.trim();
            me.setBio(clean.length() > MAX_BIO ? clean.substring(0, MAX_BIO) : clean);
        }
        if (avatarColor != null && avatarColor.matches("#[0-9a-fA-F]{6}")) {
            me.setAvatarColor(avatarColor);
        }
        return Dtos.userWithCoins(users.save(me));
    }

    /**
     * Public profile of any user, plus my relationship to them:
     * friendStatus = SELF | FRIENDS | INCOMING | OUTGOING | NONE,
     * friendshipId set when a request exists (for Accept).
     */
    @Transactional(readOnly = true)
    public Map<String, Object> profileOf(User me, Long userId) {
        User other = users.findById(userId == null ? -1 : userId)
                .orElseThrow(() -> new IllegalArgumentException("User not found"));
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("user", Dtos.user(other));
        if (other.getId().equals(me.getId())) {
            out.put("friendStatus", "SELF");
            return out;
        }
        var rel = friendships.findByRequesterAndAddressee(me, other)
                .or(() -> friendships.findByRequesterAndAddressee(other, me));
        if (rel.isEmpty()) {
            out.put("friendStatus", "NONE");
        } else {
            Friendship f = rel.get();
            out.put("friendshipId", f.getId());
            out.put("friendStatus", f.getStatus() == Friendship.Status.ACCEPTED
                    ? "FRIENDS"
                    : f.getAddressee().getId().equals(me.getId()) ? "INCOMING" : "OUTGOING");
        }
        return out;
    }

    /** Career wins for a seat id (game-end overlay); 0 for bots/unknown. */
    @Transactional(readOnly = true)
    public int winsOf(String playerId) {
        try {
            return users.findById(Long.parseLong(playerId))
                    .map(User::getWins).orElse(0);
        } catch (NumberFormatException e) {
            return 0; // bot seat
        }
    }

    /**
     * Called once when a match finishes: updates stats for every human player
     * and auto-posts the result to the feed from the winner (or first human on a draw).
     * Returns the feed post DTO, or null if no humans played.
     *
     * Coins (see Coins): each winner +50, a draw pays every human +25,
     * any other human who played +10. A bot winner is not a draw: humans
     * still get the +10 play reward. Points keep +100/+10 as before.
     */
    @Transactional
    public Map<String, Object> recordMatchResult(String gameName, List<String> humanPlayerIds,
                                                 String winnerId) {
        return recordMatchResult(gameName, humanPlayerIds,
                winnerId == null ? List.of() : List.of(winnerId));
    }

    /** Joint-winner variant: every winner gets the win + 100 pts. */
    @Transactional
    public Map<String, Object> recordMatchResult(String gameName, List<String> humanPlayerIds,
                                                 List<String> winnerIds) {
        User poster = null;
        List<String> winnerNames = new ArrayList<>();
        for (String pid : humanPlayerIds) {
            User u = users.findById(Long.parseLong(pid)).orElse(null);
            if (u == null) continue;
            boolean won = winnerIds.contains(pid);
            u.recordMatch(won, won ? 100 : 10);
            u.claimStarterGrant(Coins.STARTER_GRANT); // lazy, idempotent
            u.addCoins(won ? Coins.WIN
                    : winnerIds.isEmpty() ? Coins.DRAW : Coins.PLAY);
            users.save(u);
            if (won) {
                if (poster == null) poster = u;
                winnerNames.add(u.getDisplayName());
            } else if (poster == null) {
                poster = u;
            }
        }
        if (poster == null) return null;
        String text = winnerIds.isEmpty()
                ? "🤝 Drew a game of " + gameName + " on BoardVerse!"
                : winnerNames.isEmpty()
                        ? "🤖 The Bot won a game of " + gameName + " on BoardVerse. Rematch?"
                        : "🏆 " + String.join(" & ", winnerNames)
                                + (winnerNames.size() > 1 ? " jointly won" : " won")
                                + " a game of " + gameName + " on BoardVerse! (+100 pts)";
        return createPost(poster, text, "match-result");
    }
}
