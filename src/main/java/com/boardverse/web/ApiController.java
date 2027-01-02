package com.boardverse.web;

import com.boardverse.domain.User;
import com.boardverse.game.GamePlugin;
import com.boardverse.game.GameRegistry;
import com.boardverse.service.AuthService;
import com.boardverse.service.DmService;
import com.boardverse.service.Dtos;
import com.boardverse.service.RoomService;
import com.boardverse.service.SocialService;
import com.boardverse.service.WardrobeService;
import com.boardverse.ws.PresenceService;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * REST API: auth, games catalogue, feed, friends, leaderboard, profile.
 * Realtime (rooms, moves, chat, presence) goes over WebSocket — see
 * GameWebSocketHandler for the protocol.
 */
@RestController
@RequestMapping("/api")
public class ApiController {

    private final AuthService auth;
    private final SocialService social;
    private final DmService dm;
    private final WardrobeService wardrobe;
    private final GameRegistry registry;
    private final RoomService rooms;
    private final PresenceService presence;

    public ApiController(AuthService auth, SocialService social, DmService dm,
                         WardrobeService wardrobe,
                         GameRegistry registry, RoomService rooms, PresenceService presence) {
        this.auth = auth;
        this.social = social;
        this.dm = dm;
        this.wardrobe = wardrobe;
        this.registry = registry;
        this.rooms = rooms;
        this.presence = presence;
    }

    // ---------- auth ----------
    @PostMapping("/auth/register")
    public Map<String, Object> register(@RequestBody Map<String, String> body) {
        User user = auth.register(body.get("username"), body.get("password"), body.get("displayName"));
        return authResponse(user);
    }

    @PostMapping("/auth/login")
    public Map<String, Object> login(@RequestBody Map<String, String> body) {
        return authResponse(auth.login(body.get("username"), body.get("password")));
    }

    @GetMapping("/me")
    public Map<String, Object> me(@RequestHeader(value = "Authorization", required = false) String header) {
        // First profile access claims the one-time starter coin grant.
        return Dtos.userWithCoins(wardrobe.ensureStarterGrant(auth.requireUser(header)));
    }

    // ---------- avatar builder / wardrobe shop ----------
    @GetMapping("/wardrobe")
    public Map<String, Object> wardrobe(@RequestHeader(value = "Authorization", required = false) String header) {
        return wardrobe.wardrobe(auth.requireUser(header));
    }

    @PostMapping("/wardrobe/buy")
    public Map<String, Object> buy(@RequestHeader(value = "Authorization", required = false) String header,
                                   @RequestBody Map<String, String> body) {
        return wardrobe.buy(auth.requireUser(header), body.get("itemId"));
    }

    @PutMapping("/me/avatar")
    public Map<String, Object> saveAvatar(@RequestHeader(value = "Authorization", required = false) String header,
                                          @RequestBody Map<String, Object> body) {
        Object avatar = body.get("avatar");
        @SuppressWarnings("unchecked")
        Map<String, ?> config = avatar instanceof Map ? (Map<String, ?>) avatar : body;
        return wardrobe.saveAvatar(auth.requireUser(header), config);
    }

    @PutMapping("/me")
    public Map<String, Object> updateMe(@RequestHeader(value = "Authorization", required = false) String header,
                                        @RequestBody Map<String, String> body) {
        User me = auth.requireUser(header);
        return social.updateProfile(me, body.get("displayName"), body.get("bio"), body.get("avatarColor"));
    }

    private Map<String, Object> authResponse(User user) {
        User fresh = wardrobe.ensureStarterGrant(user);
        return Map.of("token", auth.issueToken(fresh), "user", Dtos.userWithCoins(fresh));
    }

    // ---------- games catalogue (auto-discovered plugins) ----------
    @GetMapping("/games")
    public List<Map<String, Object>> games() {
        return registry.all().stream().map(ApiController::gameView).toList();
    }

    static Map<String, Object> gameView(GamePlugin p) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("id", p.id());
        m.put("name", p.name());
        m.put("description", p.description());
        m.put("icon", p.icon());
        m.put("minPlayers", p.minPlayers());
        m.put("maxPlayers", p.maxPlayers());
        return m;
    }

    @GetMapping("/rooms")
    public List<Map<String, Object>> openRooms() {
        return rooms.openRooms();
    }

    // ---------- feed ----------
    @GetMapping("/feed")
    public List<Map<String, Object>> feed(@RequestHeader(value = "Authorization", required = false) String header) {
        return social.feed(auth.requireUser(header));
    }

    @PostMapping("/feed")
    public Map<String, Object> post(@RequestHeader(value = "Authorization", required = false) String header,
                                    @RequestBody Map<String, String> body) {
        Map<String, Object> post = social.createPost(auth.requireUser(header), body.get("text"));
        presence.broadcast(Map.of("type", "FEED_POST", "post", post));
        return post;
    }

    @PostMapping("/feed/{postId}/like")
    public Map<String, Object> like(@RequestHeader(value = "Authorization", required = false) String header,
                                    @PathVariable Long postId) {
        return social.toggleLike(auth.requireUser(header), postId);
    }

    @GetMapping("/feed/{postId}/comments")
    public List<Map<String, Object>> comments(@RequestHeader(value = "Authorization", required = false) String header,
                                              @PathVariable Long postId) {
        auth.requireUser(header);
        return social.commentsOf(postId);
    }

    @PostMapping("/feed/{postId}/comments")
    public Map<String, Object> comment(@RequestHeader(value = "Authorization", required = false) String header,
                                       @PathVariable Long postId,
                                       @RequestBody Map<String, String> body) {
        return social.addComment(auth.requireUser(header), postId, body.get("text"));
    }

    // ---------- friends ----------
    @GetMapping("/friends")
    public Map<String, Object> friends(@RequestHeader(value = "Authorization", required = false) String header) {
        User me = auth.requireUser(header);
        Map<String, Object> result = new LinkedHashMap<>(social.friendsOf(me));
        result.put("online", presence.onlineUserIds());
        result.put("dmUnread", dm.unreadCounts(me));
        return result;
    }

    // ---------- profiles / personal chat ----------
    @GetMapping("/users/{userId}")
    public Map<String, Object> profile(@RequestHeader(value = "Authorization", required = false) String header,
                                       @PathVariable Long userId) {
        Map<String, Object> result =
                new LinkedHashMap<>(social.profileOf(auth.requireUser(header), userId));
        result.put("online", presence.isOnline(String.valueOf(userId)));
        return result;
    }

    /** Conversation history (last 100, chronological); opening marks read. */
    @GetMapping("/dm/{userId}")
    public List<Map<String, Object>> dmHistory(
            @RequestHeader(value = "Authorization", required = false) String header,
            @PathVariable Long userId) {
        return dm.history(auth.requireUser(header), userId);
    }

    @GetMapping("/dm/unread")
    public Map<String, Long> dmUnread(
            @RequestHeader(value = "Authorization", required = false) String header) {
        return dm.unreadCounts(auth.requireUser(header));
    }

    @PostMapping("/dm/{userId}/read")
    public Map<String, Object> dmRead(
            @RequestHeader(value = "Authorization", required = false) String header,
            @PathVariable Long userId) {
        dm.markRead(auth.requireUser(header), userId);
        return Map.of("ok", true);
    }

    @PostMapping("/friends/request")
    public Map<String, Object> requestFriend(@RequestHeader(value = "Authorization", required = false) String header,
                                             @RequestBody Map<String, String> body) {
        return social.requestFriend(auth.requireUser(header), body.get("username"));
    }

    @PostMapping("/friends/{friendshipId}/accept")
    public Map<String, Object> acceptFriend(@RequestHeader(value = "Authorization", required = false) String header,
                                            @PathVariable Long friendshipId) {
        return social.acceptFriend(auth.requireUser(header), friendshipId);
    }

    @GetMapping("/users/search")
    public List<Map<String, Object>> search(@RequestHeader(value = "Authorization", required = false) String header,
                                            @RequestParam String q) {
        return social.searchUsers(auth.requireUser(header), q);
    }

    // ---------- leaderboard ----------
    @GetMapping("/leaderboard")
    public List<Map<String, Object>> leaderboard() {
        return social.leaderboard();
    }

    // ---------- errors ----------
    @ExceptionHandler(AuthService.UnauthorizedException.class)
    public ResponseEntity<Map<String, String>> unauthorized(AuthService.UnauthorizedException e) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", e.getMessage()));
    }

    @ExceptionHandler(IllegalArgumentException.class)
    public ResponseEntity<Map<String, String>> badRequest(IllegalArgumentException e) {
        return ResponseEntity.status(HttpStatus.BAD_REQUEST).body(Map.of("error", e.getMessage()));
    }
}
