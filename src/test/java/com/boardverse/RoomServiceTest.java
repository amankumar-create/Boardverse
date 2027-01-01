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
import com.boardverse.service.SocialService;
import com.boardverse.ws.PresenceService;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

class RoomServiceTest {

    /** Counts recorded results instead of touching a database. */
    private static class CountingSocial extends SocialService {
        int recorded;
        CountingSocial() { super(null, null, null, null, null); }
        @Override
        public int winsOf(String playerId) { return 5; }
        @Override
        public Map<String, Object> recordMatchResult(
                String gameName, List<String> humanPlayerIds, List<String> winnerIds) {
            recorded++;
            return null;
        }
    }

    private final CountingSocial social = new CountingSocial();

    private RoomService rooms() {
        GameRegistry registry = new GameRegistry(List.of(
                new ConnectFourPlugin(), new SnakesAndLaddersPlugin(),
                new LudoPlugin(), new TicTacToePlugin(), new ChessPlugin(),
                new PunchlinePlugin()));
        // PresenceService is session-free here (broadcasts go nowhere).
        return new RoomService(registry, social, new PresenceService());
    }

    /** Finished 2P tic-tac-toe: seat 0 (user 1) wins the top row. */
    private RoomService.Room finishedTtt(RoomService svc) throws Exception {
        var room = svc.createRoom(user(1, "Aman"), "tic-tac-toe", false, 2);
        String code = (String) svc.roomView(room).get("code");
        svc.joinRoom(user(2, "Priya"), code);
        svc.startRoom(user(1, "Aman"), code);
        svc.makeMove(user(1, "Aman"), code, Map.of("cell", 0));
        svc.makeMove(user(2, "Priya"), code, Map.of("cell", 3));
        svc.makeMove(user(1, "Aman"), code, Map.of("cell", 1));
        svc.makeMove(user(2, "Priya"), code, Map.of("cell", 4));
        svc.makeMove(user(1, "Aman"), code, Map.of("cell", 2));
        assertEquals("FINISHED", roomViewStatus(svc, room));
        return room;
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
    void joinWithUnknownCodeThrowsRoomNotFound() throws Exception {
        RoomService svc = rooms();
        var e = assertThrows(IllegalArgumentException.class,
                () -> svc.joinRoom(user(1, "Aman"), "NOPE42"));
        assertTrue(e.getMessage().startsWith("Room not found"));
    }

    @Test
    void aiRoomFillsChosenSizeWithBotsAndStarts() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "ludo", true, 4);
        assertEquals("PLAYING", roomViewStatus(svc, room));
        assertEquals(4, seats(svc, room).size());
        assertEquals(3, seats(svc, room).stream().filter(s -> (Boolean) s.get("bot")).count());
        // Game-end overlay: career wins on human seats, 0 on bots.
        assertEquals(5, seats(svc, room).get(0).get("wins"));
        assertEquals(0, seats(svc, room).get(1).get("wins"));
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

    @Test
    void rematchRequestThenAcceptRestartsWithSeatsSwapped() throws Exception {
        RoomService svc = rooms();
        var room = finishedTtt(svc);
        String code = (String) svc.roomView(room).get("code");
        assertEquals(1, social.recorded);

        svc.rematch(user(2, "Priya"), code, "request");
        assertEquals("FINISHED", roomViewStatus(svc, room));
        assertEquals("2", svc.roomView(room).get("rematchRequestedBy"));

        svc.rematch(user(1, "Aman"), code, "accept");
        assertEquals("PLAYING", roomViewStatus(svc, room));
        assertNull(svc.roomView(room).get("rematchRequestedBy"));
        // Seats swapped: Priya is X (seat 0) this time, fresh board.
        assertEquals("2", seats(svc, room).get(0).get("id"));
        assertEquals("1", seats(svc, room).get(1).get("id"));
        @SuppressWarnings("unchecked")
        var state = (Map<String, Object>) svc.roomView(room).get("state");
        assertEquals(List.of(0, 0, 0, 0, 0, 0, 0, 0, 0), state.get("board"));
        assertEquals(1, social.recorded, "no double-record on restart");

        // Second match records separately when it finishes.
        svc.makeMove(user(2, "Priya"), code, Map.of("cell", 0));
        svc.makeMove(user(1, "Aman"), code, Map.of("cell", 3));
        svc.makeMove(user(2, "Priya"), code, Map.of("cell", 1));
        svc.makeMove(user(1, "Aman"), code, Map.of("cell", 4));
        svc.makeMove(user(2, "Priya"), code, Map.of("cell", 2));
        assertEquals("FINISHED", roomViewStatus(svc, room));
        assertEquals(2, social.recorded);
    }

    @Test
    void bothTappingRematchStartsImmediately() throws Exception {
        RoomService svc = rooms();
        var room = finishedTtt(svc);
        String code = (String) svc.roomView(room).get("code");
        svc.rematch(user(1, "Aman"), code, "request");
        svc.rematch(user(2, "Priya"), code, "request");
        assertEquals("PLAYING", roomViewStatus(svc, room));
    }

    @Test
    void rematchDeclineAndCancelClearTheRequest() throws Exception {
        RoomService svc = rooms();
        var room = finishedTtt(svc);
        String code = (String) svc.roomView(room).get("code");
        svc.rematch(user(1, "Aman"), code, "request");
        svc.rematch(user(2, "Priya"), code, "decline");
        assertEquals("FINISHED", roomViewStatus(svc, room));
        assertNull(svc.roomView(room).get("rematchRequestedBy"));
        assertEquals("2", svc.roomView(room).get("rematchDeclinedBy"));
        // Decliner changing their mind re-opens negotiation.
        svc.rematch(user(2, "Priya"), code, "request");
        assertEquals("2", svc.roomView(room).get("rematchRequestedBy"));
        assertNull(svc.roomView(room).get("rematchDeclinedBy"));
        // Requester cancelling their own ask.
        svc.rematch(user(2, "Priya"), code, "decline");
        assertNull(svc.roomView(room).get("rematchRequestedBy"));
        assertNull(svc.roomView(room).get("rematchDeclinedBy"));
    }

    @Test
    void leavingFinishedRoomKillsPendingRematch() throws Exception {
        RoomService svc = rooms();
        var room = finishedTtt(svc);
        String code = (String) svc.roomView(room).get("code");
        svc.rematch(user(1, "Aman"), code, "request");
        svc.leaveRoom(user(2, "Priya"), code);
        assertEquals(List.of("2"), svc.roomView(room).get("rematchLeft"));
        assertThrows(IllegalArgumentException.class,
                () -> svc.rematch(user(1, "Aman"), code, "request"));
        // Requester leaving clears their own pending ask.
        var room2 = finishedTtt(svc);
        String code2 = (String) svc.roomView(room2).get("code");
        svc.rematch(user(1, "Aman"), code2, "request");
        svc.leaveRoom(user(1, "Aman"), code2);
        assertNull(svc.roomView(room2).get("rematchRequestedBy"));
        assertEquals(List.of("1"), svc.roomView(room2).get("rematchLeft"));
    }

    @Test
    void rematchVsBotRestartsInstantly() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "tic-tac-toe", true, 2);
        String code = (String) svc.roomView(room).get("code");
        assertThrows(IllegalArgumentException.class,
                () -> svc.rematch(user(1, "Aman"), code, "request"),
                "no rematch mid-game");
        // Force the finished state (bot replies are async >=1s, so playing
        // a full bot game here would make the test slow and random).
        Field status = RoomService.Room.class.getDeclaredField("status");
        status.setAccessible(true);
        status.set(room, "FINISHED");
        svc.rematch(user(1, "Aman"), code, "request");
        assertEquals("PLAYING", roomViewStatus(svc, room), "bot auto-accepts");
        assertEquals(true, seats(svc, room).get(0).get("bot"),
                "seats swapped: bot is X this time");
    }

    @Test
    void rematchRejectedForMultiplayerAndUnfinished() throws Exception {
        RoomService svc = rooms();
        var room = svc.createRoom(user(1, "Aman"), "ludo", true, 4);
        String code = (String) svc.roomView(room).get("code");
        assertThrows(IllegalArgumentException.class,
                () -> svc.rematch(user(1, "Aman"), code, "request"));
    }

    private String roomViewStatus(RoomService svc, RoomService.Room room) {
        return (String) svc.roomView(room).get("status");
    }
}
