package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.impl.BattleshipPlugin;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;

class BattleshipPluginTest {

    private final BattleshipPlugin game = new BattleshipPlugin(new Random(42));

    // ---------- helpers ----------

    private static Map<String, Object> p(int row, int col, boolean horizontal, int length) {
        Map<String, Object> placement = new LinkedHashMap<>();
        placement.put("row", row);
        placement.put("col", col);
        placement.put("horizontal", horizontal);
        placement.put("length", length);
        return placement;
    }

    /** Alice: rows 0-4 from col 0 (ships touching — adjacency is legal). */
    private static List<Map<String, Object>> fleetA() {
        return List.of(
                p(0, 0, true, 5), p(1, 0, true, 4), p(2, 0, true, 3),
                p(3, 0, true, 3), p(4, 0, true, 2));
    }

    /** Bob: distinctive cells for the privacy assertions. */
    private static List<Map<String, Object>> fleetB() {
        return List.of(
                p(9, 5, true, 5),   // 95 96 97 98 99
                p(7, 6, true, 4),   // 76 77 78 79
                p(5, 7, true, 3),   // 57 58 59
                p(2, 8, false, 3),  // 28 38 48
                p(8, 0, true, 2));  // 80 81
    }

    private Map<String, Object> placementState() {
        return game.initialState(List.of("alice", "bob"));
    }

    private Map<String, Object> battleState() {
        Map<String, Object> state = placementState();
        game.applyMove(state, "alice", Map.of("action", "place", "placements", fleetA()));
        game.applyMove(state, "bob", Map.of("action", "place", "placements", fleetB()));
        return state;
    }

    private void fire(Map<String, Object> state, String pid, int cell) {
        game.applyMove(state, pid, Map.of("action", "fire", "cell", cell));
    }

    @SuppressWarnings("unchecked")
    private List<Map<String, Object>> viewList(Map<String, Object> view, String key) {
        return (List<Map<String, Object>>) view.get(key);
    }

    @SuppressWarnings("unchecked")
    private List<Integer> cellsOf(Map<String, Object> ship) {
        return (List<Integer>) ship.get("cells");
    }

    private Set<Integer> allCells(List<Map<String, Object>> fleet) {
        Set<Integer> cells = new HashSet<>();
        for (Map<String, Object> ship : fleet) cells.addAll(cellsOf(ship));
        return cells;
    }

    // ---------- setup / placement ----------

    @Test
    void initialStateIsPlacementWithRandomDraftFleets() {
        Map<String, Object> state = placementState();
        assertEquals("PLACEMENT", state.get("phase"));
        assertEquals(List.of("alice", "bob"), game.pendingActors(state));
        assertEquals(List.of(5, 5), state.get("shipsAfloat"));
        assertEquals(0, ((Number) state.get("moveSeq")).intValue());
        assertNull(state.get("lastShot"));

        Map<String, Object> view = game.publicState(state, "alice");
        assertEquals(0, view.get("mySeat"));
        assertEquals(Boolean.FALSE, view.get("myReady"));
        assertEquals(Boolean.FALSE, view.get("opponentReady"));
        List<Map<String, Object>> fleet = viewList(view, "myFleet");
        assertEquals(5, fleet.size());
        assertEquals(List.of(5, 4, 3, 3, 2),
                fleet.stream().map(s -> ((Number) s.get("length")).intValue()).toList());
        Set<Integer> cells = allCells(fleet);
        assertEquals(17, cells.size(), "draft fleet: 17 cells, no overlap");
        assertTrue(cells.stream().allMatch(c -> c >= 0 && c < 100));
    }

    @Test
    void placementValidationRejectsWithoutMutating() {
        Map<String, Object> state = placementState();
        Set<Integer> draftBefore = allCells(viewList(game.publicState(state, "alice"), "myFleet"));

        // Overlap: carrier and battleship share row 0.
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", List.of(
                        p(0, 0, true, 5), p(0, 3, true, 4), p(2, 0, true, 3),
                        p(3, 0, true, 3), p(4, 0, true, 2)))));
        // Out of bounds: carrier runs off the right edge / bottom edge.
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", List.of(
                        p(0, 6, true, 5), p(1, 0, true, 4), p(2, 0, true, 3),
                        p(3, 0, true, 3), p(4, 0, true, 2)))));
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", List.of(
                        p(6, 0, false, 5), p(1, 0, true, 4), p(2, 0, true, 3),
                        p(3, 0, true, 3), p(4, 0, true, 2)))));
        // Wrong fleet: two 5s, no 2. And too few ships.
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", List.of(
                        p(0, 0, true, 5), p(1, 0, true, 5), p(2, 0, true, 3),
                        p(3, 0, true, 3), p(4, 0, true, 4)))));
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", List.of(p(0, 0, true, 5)))));
        // Firing during placement, and a stranger placing.
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "alice", Map.of("action", "fire", "cell", 0)));
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "mallory", Map.of("action", "ready")));

        assertEquals("PLACEMENT", state.get("phase"));
        assertEquals(Boolean.FALSE, game.publicState(state, "alice").get("myReady"));
        assertEquals(draftBefore,
                allCells(viewList(game.publicState(state, "alice"), "myFleet")),
                "rejected placements leave the draft untouched");
    }

    @Test
    void shuffleGivesNewValidDraftAndReadyLocksIt() {
        Map<String, Object> state = placementState();
        game.applyMove(state, "alice", Map.of("action", "shuffle"));
        List<Map<String, Object>> fleet = viewList(game.publicState(state, "alice"), "myFleet");
        assertEquals(17, allCells(fleet).size());
        assertEquals(Boolean.FALSE, game.publicState(state, "alice").get("myReady"));

        game.applyMove(state, "alice", Map.of("action", "ready"));
        assertEquals(Boolean.TRUE, game.publicState(state, "alice").get("myReady"));
        assertEquals(Boolean.TRUE, game.publicState(state, "bob").get("opponentReady"));
        // Locked in: no more shuffling or re-placing.
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "alice", Map.of("action", "shuffle")));
        assertThrows(IllegalMoveException.class, () -> game.applyMove(state, "alice",
                Map.of("action", "place", "placements", fleetA())));
        assertEquals("PLACEMENT", state.get("phase"), "still waiting on bob");
        assertEquals(List.of("bob"), game.pendingActors(state));
    }

    @Test
    void battleStartsWhenBothReadySeatZeroFirst() {
        Map<String, Object> state = placementState();
        // Touching ships (fleetA rows are adjacent) are legal.
        game.applyMove(state, "alice", Map.of("action", "place", "placements", fleetA()));
        assertEquals("PLACEMENT", state.get("phase"));
        game.applyMove(state, "bob", Map.of("action", "place", "placements", fleetB()));
        assertEquals("BATTLE", state.get("phase"));
        assertEquals(0, ((Number) state.get("turn")).intValue());
        assertEquals(List.of("alice"), game.pendingActors(state));
        assertEquals(List.of(true, true), state.get("ready"));
        // Placement moves are closed now.
        assertThrows(IllegalMoveException.class,
                () -> game.applyMove(state, "alice", Map.of("action", "ready")));
    }

    // ---------- battle ----------

    @Test
    void hitMissSunkAndHitGrantsNoExtraTurn() {
        Map<String, Object> state = battleState();

        fire(state, "alice", 80); // bob's destroyer
        Map<String, Object> view = game.publicState(state, "alice");
        @SuppressWarnings("unchecked")
        Map<String, Object> lastShot = (Map<String, Object>) view.get("lastShot");
        assertEquals("hit", lastShot.get("result"));
        assertEquals(80, lastShot.get("cell"));
        assertEquals(0, lastShot.get("seat"));
        assertEquals(1, ((Number) state.get("moveSeq")).intValue());
        assertEquals(1, ((Number) state.get("turn")).intValue(),
                "classic rules: a hit does not grant an extra turn");

        fire(state, "bob", 55); // open water on alice's grid
        assertEquals("miss",
                ((Map<?, ?>) game.publicState(state, "bob").get("lastShot")).get("result"));
        assertEquals(0, ((Number) state.get("turn")).intValue());

        fire(state, "alice", 81); // second destroyer cell: sunk
        view = game.publicState(state, "alice");
        lastShot = (Map<String, Object>) view.get("lastShot");
        assertEquals("sunk", lastShot.get("result"));
        assertEquals("Destroyer", lastShot.get("sunkName"));
        assertEquals(List.of(80, 81), lastShot.get("sunkCells"));
        assertEquals(List.of(5, 4), state.get("shipsAfloat"));
        List<Map<String, Object>> sunk = viewList(view, "enemySunkShips");
        assertEquals(1, sunk.size());
        assertEquals(List.of(80, 81), cellsOf(sunk.get(0)));
        // Bob sees the damage on his own fleet.
        List<Map<String, Object>> bobFleet = viewList(game.publicState(state, "bob"), "myFleet");
        Map<String, Object> destroyer = bobFleet.get(4);
        assertEquals(Boolean.TRUE, destroyer.get("sunk"));
        assertEquals(List.of(80, 81), destroyer.get("hits"));
    }

    @Test
    void illegalShotsRejectedWithoutMutating() {
        Map<String, Object> state = battleState();
        assertThrows(IllegalMoveException.class, () -> fire(state, "bob", 0)); // wrong turn
        assertThrows(IllegalMoveException.class, () -> fire(state, "alice", 100));
        assertThrows(IllegalMoveException.class, () -> fire(state, "alice", -1));
        fire(state, "alice", 80);
        fire(state, "bob", 55);
        int seq = ((Number) state.get("moveSeq")).intValue();
        assertThrows(IllegalMoveException.class, () -> fire(state, "alice", 80)); // repeat
        assertEquals(seq, ((Number) state.get("moveSeq")).intValue());
        assertEquals(1, viewList(game.publicState(state, "alice"), "myShots").size());
        assertEquals(0, ((Number) state.get("turn")).intValue(), "still alice to move");
    }

    @Test
    void sinkingWholeFleetWins() {
        Map<String, Object> state = battleState();
        List<Integer> bobCells = List.of(
                95, 96, 97, 98, 99, 76, 77, 78, 79, 57, 58, 59, 28, 38, 48, 80, 81);
        List<Integer> bobMisses = new ArrayList<>();
        for (int cell = 50; bobMisses.size() < 16; cell++) bobMisses.add(cell);
        for (int i = 0; i < bobCells.size(); i++) {
            fire(state, "alice", bobCells.get(i));
            if (i < bobMisses.size()) fire(state, "bob", bobMisses.get(i));
        }
        assertEquals(Boolean.TRUE, state.get("finished"));
        assertEquals("alice", state.get("winner"));
        assertEquals("FINISHED", state.get("phase"));
        assertEquals(List.of(5, 0), state.get("shipsAfloat"));
        assertTrue(game.pendingActors(state).isEmpty());
        assertThrows(IllegalMoveException.class, () -> fire(state, "bob", 0));
    }

    // ---------- privacy ----------

    @Test
    void publicStateNeverLeaksUnhitOpponentCells() throws Exception {
        Map<String, Object> state = battleState();
        ObjectMapper mapper = new ObjectMapper();

        // Before any shot: none of bob's cells in alice's serialized view.
        String json = mapper.writeValueAsString(game.publicState(state, "alice"));
        for (int cell : List.of(95, 96, 97, 98, 99, 76, 77, 78, 79,
                57, 58, 59, 28, 38, 48, 80, 81)) {
            assertFalse(json.contains(String.valueOf(cell)),
                    "unhit opponent cell " + cell + " leaked: " + json);
        }

        fire(state, "alice", 80);  // hit destroyer
        fire(state, "bob", 0);     // hit alice's carrier
        fire(state, "alice", 81);  // sunk destroyer (80/81 now revealed)
        fire(state, "bob", 55);    // miss
        fire(state, "alice", 95);  // hit carrier; 96-99 still hidden

        Map<String, Object> view = game.publicState(state, "alice");
        json = mapper.writeValueAsString(view);
        // Every still-unhit bob cell must be absent from the wire form.
        for (int cell : List.of(96, 97, 98, 99, 76, 77, 78, 79,
                57, 58, 59, 28, 38, 48)) {
            assertFalse(json.contains(String.valueOf(cell)),
                    "unhit opponent cell " + cell + " leaked: " + json);
        }
        // No server-only keys, and enemy status carries no cells.
        assertTrue(view.keySet().stream().noneMatch(k -> k.startsWith("_")));
        for (Map<String, Object> status : viewList(view, "enemyShipStatus")) {
            assertFalse(status.containsKey("cells"));
        }
        // What alice may see: her fleet + damage, her shots, incoming, sunk.
        assertEquals(17, allCells(viewList(view, "myFleet")).size());
        assertEquals(List.of(0),
                viewList(view, "myFleet").get(0).get("hits"));
        assertEquals(3, viewList(view, "myShots").size());
        assertEquals(2, viewList(view, "incomingShots").size());
        assertEquals(List.of(80, 81),
                cellsOf(viewList(view, "enemySunkShips").get(0)));

        // Bob's own view does contain his fleet (sanity: data exists).
        assertTrue(mapper.writeValueAsString(game.publicState(state, "bob"))
                .contains("96"));

        // Spectator / null viewer: counts + last shot only.
        for (String viewer : new String[] {null, "mallory"}) {
            Map<String, Object> spec = game.publicState(state, viewer);
            assertTrue(viewList(spec, "myFleet").isEmpty());
            assertTrue(viewList(spec, "myShots").isEmpty());
            assertTrue(viewList(spec, "incomingShots").isEmpty());
            assertTrue(viewList(spec, "enemySunkShips").isEmpty());
            String specJson = mapper.writeValueAsString(spec);
            for (int cell : List.of(96, 97, 98, 99, 76, 77, 78, 79, 57, 58, 59)) {
                assertFalse(specJson.contains(String.valueOf(cell)),
                        "spectator leak of cell " + cell);
            }
        }
    }

    // ---------- bot ----------

    @Test
    void botPlacesAndDelayIsAtLeastOneSecond() {
        Map<String, Object> state = placementState();
        assertEquals(Map.of("action", "ready"), game.botMove(state, "bob"));
        for (int i = 0; i < 20; i++) {
            assertTrue(game.botDelayMillis(state, "bob") >= 1_000);
        }
        Map<String, Object> battle = battleState();
        for (int i = 0; i < 20; i++) {
            assertTrue(game.botDelayMillis(battle, "alice") >= 1_000);
        }
    }

    @Test
    void botHuntsOnCheckerboardParity() {
        Map<String, Object> state = battleState();
        fire(state, "alice", 55);
        Map<String, Object> move = game.botMove(state, "bob");
        int cell = ((Number) move.get("cell")).intValue();
        assertEquals(0, ((cell / 10) + (cell % 10)) % 2,
                "hunt shots land on parity cells no ship can hide from");
    }

    @Test
    void botTargetsNeighboursAfterAHit() {
        Map<String, Object> state = battleState();
        fire(state, "alice", 55);
        fire(state, "bob", 0); // hits alice's carrier corner
        fire(state, "alice", 56);
        int cell = ((Number) game.botMove(state, "bob").get("cell")).intValue();
        assertTrue(cell == 1 || cell == 10,
                "after a hit the bot fires orthogonally adjacent, got " + cell);
    }

    @Test
    void botExtendsTheLineAfterTwoHits() {
        Map<String, Object> state = battleState();
        fire(state, "alice", 55);
        fire(state, "bob", 0);
        fire(state, "alice", 56);
        fire(state, "bob", 1); // carrier cells 0,1 hit: line runs right
        fire(state, "alice", 65);
        int cell = ((Number) game.botMove(state, "bob").get("cell")).intValue();
        assertEquals(2, cell, "two in a line: extend it, don't wander");
    }

    @Test
    void botVsBotFullGameCompletes() {
        BattleshipPlugin bots = new BattleshipPlugin(new Random(7));
        Map<String, Object> state = bots.initialState(List.of("bot-a", "bot-b"));
        int moves = 0;
        while (!Boolean.TRUE.equals(state.get("finished")) && moves < 300) {
            List<String> pending = bots.pendingActors(state);
            assertFalse(pending.isEmpty(), "someone must always be able to act");
            String actor = pending.get(0);
            bots.applyMove(state, actor, bots.botMove(state, actor));
            moves++;
        }
        assertEquals(Boolean.TRUE, state.get("finished"),
                "bot-vs-bot finished in " + moves + " moves");
        assertTrue(List.of("bot-a", "bot-b").contains(state.get("winner")));
        assertEquals("FINISHED", state.get("phase"));
        // 2 placement moves + at most 100 shots each, alternating.
        assertTrue(moves <= 202, "moves=" + moves);
        @SuppressWarnings("unchecked")
        List<Integer> afloat = (List<Integer>) state.get("shipsAfloat");
        assertTrue(afloat.contains(0), "loser's fleet is fully sunk");
    }
}
