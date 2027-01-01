package com.boardverse;

import com.boardverse.domain.User;
import com.boardverse.game.GameRegistry;
import com.boardverse.game.impl.ChessPlugin;
import com.boardverse.game.impl.ConnectFourPlugin;
import com.boardverse.game.impl.LudoPlugin;
import com.boardverse.game.impl.PunchlinePlugin;
import com.boardverse.game.impl.SnakesAndLaddersPlugin;
import com.boardverse.game.impl.TicTacToePlugin;
import com.boardverse.service.RoomService;
import com.boardverse.ws.PresenceService;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class RoomServiceTest {

    private RoomService rooms() {
        GameRegistry registry = new GameRegistry(List.of(
                new ConnectFourPlugin(), new SnakesAndLaddersPlugin(),
                new LudoPlugin(), new TicTacToePlugin(), new ChessPlugin(),
                new PunchlinePlugin()));
        // SocialService only touched on match finish; PresenceService is
        // session-free here (broadcasts go nowhere).
        return new RoomService(registry, null, new PresenceService());
    }

    private User user(long id, String name) throws Exception {
        User u = new User(name.toLowerCase(), "hash", name);
        Field f = User.class.getDeclaredField("id");
        f.setAccessible(true);
        f.set(u, id);
        return u;
    }

    @SuppressWarnings("unchecked")
    private List<Map<String, Object>> seats(RoomService svc, RoomService.Room room) {
        return (List<Map<String, Object>>) svc.roomView(room).get("seats");
    }

    @Test
    void aiRoomFillsChosenSizeWithBotsAndStarts() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "ludo", true, 4);
        assertEquals("PLAYING", roomViewStatus(svc, room));
        assertEquals(4, seats(svc, room).size());
        assertEquals(3, seats(svc, room).stream().filter(s -> (Boolean) s.get("bot")).count());
        assertEquals(4, svc.roomView(room).get("maxPlayers"));
    }

    @Test
    void roomSizeIsClampedToGameLimits() throws Exception {
        RoomService svc = rooms();
        var chess = svc.createRoom(user(1, "Aman"), "chess", true, 4);
        assertEquals(2, seats(svc, chess).size(), "chess stays 1v1");
        var ludo = svc.createRoom(user(1, "Aman"), "ludo", true, 99);
        assertEquals(4, seats(svc, ludo).size());
        var snakes = svc.createRoom(user(1, "Aman"), "snakes-and-ladders", true, 3);
        assertEquals(3, seats(svc, snakes).size());
        var legacy = svc.createRoom(user(1, "Aman"), "ludo", true);
        assertEquals(2, seats(svc, legacy).size(), "no roomSize = minimum");
    }

    @Test
    void humanRoomWaitsAndCapsJoinsAtChosenSize() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "ludo", false, 3);
        assertEquals("WAITING", roomViewStatus(svc, room));
        assertEquals(3, svc.roomView(room).get("maxPlayers"));
        String code = (String) svc.roomView(room).get("code");
        svc.joinRoom(user(2, "Priya"), code);
        svc.joinRoom(user(3, "Rohan"), code);
        assertThrows(IllegalArgumentException.class,
                () -> svc.joinRoom(user(4, "Extra"), code), "4th join exceeds room size 3");
    }

    @Test
    void punchlineAiRoomStartsWithRoundsOptionAndSafeView() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "punchline", true, 3,
                Map.of("rounds", 3));
        assertEquals("PLAYING", roomViewStatus(svc, room));
        assertEquals(3, seats(svc, room).size(), "host + 2 bots");
        @SuppressWarnings("unchecked")
        var state = (Map<String, Object>) svc.roomView(room, "1").get("state");
        assertEquals("ANSWER", state.get("phase"));
        assertEquals(3, state.get("totalRounds"));
        assertTrue(state.keySet().stream().noneMatch(k -> k.startsWith("_")),
                "author mapping never in client state");
    }

    @Test
    void openRoomsListsWaitingAndLiveHumanGamesButNotBotGames() throws Exception {
        RoomService svc = rooms();
        var waiting = svc.createRoom(user(1, "Aman"), "ludo", false, 4);
        var live = svc.createRoom(user(2, "Priya"), "chess", false, 2);
        svc.joinRoom(user(3, "Rohan"), (String) svc.roomView(live).get("code"));
        svc.startRoom(user(2, "Priya"), (String) svc.roomView(live).get("code"));
        svc.createRoom(user(4, "Solo"), "chess", true, 2); // bot game: hidden

        var listed = svc.openRooms();
        assertEquals(2, listed.size());
        // Joinable (WAITING) first, live human game second with LIVE status.
        assertEquals(svc.roomView(waiting).get("code"), listed.get(0).get("code"));
        assertEquals("WAITING", listed.get(0).get("status"));
        assertEquals(svc.roomView(live).get("code"), listed.get(1).get("code"));
        assertEquals("PLAYING", listed.get(1).get("status"));
        assertEquals("2", listed.get(1).get("hostId"));
        assertFalse(listed.get(0).containsKey("state"), "no game state in lobby list");
    }

    private String roomViewStatus(RoomService svc, RoomService.Room room) {
        return (String) svc.roomView(room).get("status");
    }
}
