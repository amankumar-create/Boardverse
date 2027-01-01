package com.boardverse;

import com.boardverse.domain.DirectMessage;
import com.boardverse.domain.Friendship;
import com.boardverse.domain.User;
import com.boardverse.repo.DirectMessageRepository;
import com.boardverse.repo.FriendshipRepository;
import com.boardverse.repo.UserRepository;
import com.boardverse.service.DmService;
import com.boardverse.service.SocialService;
import org.junit.jupiter.api.Test;
import org.springframework.data.domain.Pageable;

import java.lang.reflect.Field;
import java.lang.reflect.Proxy;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;

/** DM rules with in-memory fake repositories (no Spring context needed). */
class DmServiceTest {

    private User user(long id, String name) throws Exception {
        User u = new User(name.toLowerCase(), "hash", name);
        Field f = User.class.getDeclaredField("id");
        f.setAccessible(true);
        f.set(u, id);
        return u;
    }

    private void setId(Object entity, long id) throws Exception {
        Field f = entity.getClass().getDeclaredField("id");
        f.setAccessible(true);
        f.set(entity, id);
    }

    /** Minimal fake: only the methods DmService/SocialService call. */
    @SuppressWarnings("unchecked")
    private <T> T fake(Class<T> type, Map<String, java.util.function.Function<Object[], Object>> handlers) {
        return (T) Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{type}, (proxy, method, args) -> {
                    var h = handlers.get(method.getName());
                    if (h == null) throw new UnsupportedOperationException(method.getName());
                    return h.apply(args == null ? new Object[0] : args);
                });
    }

    private static class Fixture {
        User aman, priya, rohan;
        List<DirectMessage> store = new ArrayList<>();
        List<Friendship> friendships = new ArrayList<>();
        DmService dm;
        long nextId = 1;
    }

    private Fixture fixture() throws Exception {
        Fixture fx = new Fixture();
        fx.aman = user(1, "Aman");
        fx.priya = user(2, "Priya");
        fx.rohan = user(3, "Rohan");
        List<User> all = List.of(fx.aman, fx.priya, fx.rohan);
        Friendship f = new Friendship(fx.aman, fx.priya);
        f.setStatus(Friendship.Status.ACCEPTED);
        fx.friendships.add(f);

        UserRepository users = fake(UserRepository.class, Map.of(
                "findById", args -> all.stream()
                        .filter(u -> u.getId().equals(args[0])).findFirst(),
                "save", args -> args[0]));
        FriendshipRepository friends = fake(FriendshipRepository.class, Map.of(
                "findByRequesterAndAddressee", args -> fx.friendships.stream()
                        .filter(x -> x.getRequester() == args[0] && x.getAddressee() == args[1])
                        .findFirst()));
        DirectMessageRepository messages = fake(DirectMessageRepository.class, Map.of(
                "save", args -> {
                    DirectMessage m = (DirectMessage) args[0];
                    try { setId(m, fx.nextId++); } catch (Exception e) { throw new RuntimeException(e); }
                    fx.store.add(m);
                    return m;
                },
                "conversation", args -> {
                    User a = (User) args[0], b = (User) args[1];
                    Pageable page = (Pageable) args[2];
                    return fx.store.stream()
                            .filter(m -> (m.getSender() == a && m.getRecipient() == b)
                                    || (m.getSender() == b && m.getRecipient() == a))
                            .sorted(Comparator.comparing(DirectMessage::getCreatedAt)
                                    .thenComparing(DirectMessage::getId).reversed())
                            .limit(page.getPageSize())
                            .toList();
                },
                "unreadCounts", args -> {
                    User me = (User) args[0];
                    Map<Long, Long> counts = new java.util.LinkedHashMap<>();
                    fx.store.stream()
                            .filter(m -> m.getRecipient() == me && m.getReadAt() == null)
                            .forEach(m -> counts.merge(m.getSender().getId(), 1L, Long::sum));
                    return counts.entrySet().stream()
                            .map(e -> new Object[]{e.getKey(), e.getValue()}).toList();
                },
                "markRead", args -> {
                    User me = (User) args[0], other = (User) args[1];
                    Instant now = (Instant) args[2];
                    int n = 0;
                    for (DirectMessage m : fx.store) {
                        if (m.getRecipient() == me && m.getSender() == other
                                && m.getReadAt() == null) {
                            m.setReadAt(now);
                            n++;
                        }
                    }
                    return n;
                }));
        fx.dm = new DmService(users, friends, messages);
        return fx;
    }

    @Test
    void friendsCanDmAndHistoryIsChronological() throws Exception {
        Fixture fx = fixture();
        fx.dm.send(fx.aman, 2L, "hi priya");
        fx.dm.send(fx.priya, 1L, "hi aman");
        fx.dm.send(fx.aman, 2L, "rematch?");
        var history = fx.dm.history(fx.priya, 1L);
        assertEquals(List.of("hi priya", "hi aman", "rematch?"),
                history.stream().map(m -> m.get("text")).toList());
        assertEquals("1", ((Map<?, ?>) history.get(0).get("from")).get("id"));
        assertEquals("2", history.get(0).get("toId"));
    }

    @Test
    void nonFriendsAndSelfAreRejected() throws Exception {
        Fixture fx = fixture();
        assertThrows(IllegalArgumentException.class, () -> fx.dm.send(fx.aman, 3L, "yo"));
        assertThrows(IllegalArgumentException.class, () -> fx.dm.history(fx.aman, 3L));
        assertThrows(IllegalArgumentException.class, () -> fx.dm.send(fx.aman, 1L, "me"));
        assertThrows(IllegalArgumentException.class, () -> fx.dm.send(fx.aman, 99L, "ghost"));
        assertTrue(fx.store.isEmpty());
    }

    @Test
    void pendingRequestDoesNotAllowDm() throws Exception {
        Fixture fx = fixture();
        fx.friendships.add(new Friendship(fx.rohan, fx.aman)); // PENDING
        assertThrows(IllegalArgumentException.class, () -> fx.dm.send(fx.rohan, 1L, "yo"));
    }

    @Test
    void unreadCountsAndMarkReadOnOpen() throws Exception {
        Fixture fx = fixture();
        fx.dm.send(fx.priya, 1L, "one");
        fx.dm.send(fx.priya, 1L, "two");
        assertEquals(Map.of("2", 2L), fx.dm.unreadCounts(fx.aman));
        assertTrue(fx.dm.unreadCounts(fx.priya).isEmpty());
        fx.dm.history(fx.aman, 2L); // opening marks read
        assertTrue(fx.dm.unreadCounts(fx.aman).isEmpty());
        fx.dm.send(fx.priya, 1L, "three");
        fx.dm.markRead(fx.aman, 2L);
        assertTrue(fx.dm.unreadCounts(fx.aman).isEmpty());
    }

    @Test
    void textIsTrimmedCappedAndEmptyRejected() throws Exception {
        Fixture fx = fixture();
        assertThrows(IllegalArgumentException.class, () -> fx.dm.send(fx.aman, 2L, "   "));
        var saved = fx.dm.send(fx.aman, 2L, "  " + "x".repeat(600) + "  ");
        assertEquals(DmService.MAX_TEXT, ((String) saved.get("text")).length());
    }

    @Test
    void bioIsCappedAt160() throws Exception {
        Fixture fx = fixture();
        UserRepository users = fake(UserRepository.class, Map.of("save", args -> args[0]));
        SocialService social = new SocialService(users, null, null, null, null);
        var out = social.updateProfile(fx.aman, "Aman", "y".repeat(300), "#B4FF39");
        assertEquals(SocialService.MAX_BIO, ((String) out.get("bio")).length());
    }
}
