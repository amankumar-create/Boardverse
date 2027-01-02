package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;

/**
 * Battleship — 2 players, 10x10 grids, fleet 5/4/3/3/2.
 *
 * <p>Phases: {@code PLACEMENT} (both players place secretly and
 * simultaneously; each starts with a random draft fleet they can shuffle
 * server-side or replace wholesale) then {@code BATTLE} (alternating
 * shots; a hit does <em>not</em> grant an extra turn — classic rules),
 * then {@code FINISHED} when one fleet is fully sunk. Ships may touch
 * (adjacency is allowed, standard rules); they may not overlap or leave
 * the grid.
 *
 * <p>Privacy (critical): both fleets and both shot logs live in
 * underscore-prefixed state keys. {@link #publicState} builds a
 * per-viewer view exposing only the viewer's own fleet (with its
 * damage), the viewer's shots on the opponent (hit/miss, plus the full
 * cell list of opponent ships only once they are sunk — every one of
 * those cells was already hit), the opponent's shots on the viewer,
 * ship-afloat counts and sunk flags, phase/turn and {@code lastShot}.
 * An unhit opponent ship cell never appears in any view; a test
 * serializes the view and asserts exactly that. A null/spectator viewer
 * gets counts and the last shot only — no fleet, no shot log.
 *
 * <p>Move payloads: {@code {"action":"shuffle"}} (new random draft),
 * {@code {"action":"ready"}} (confirm the current draft),
 * {@code {"action":"place","placements":[{"row":0,"col":0,
 * "horizontal":true,"length":5}, …]}} (confirm a full fleet — the
 * client edits locally, shuffling/rotating instantly, and sends the
 * final list), and {@code {"action":"fire","cell":42}} (row-major
 * 0..99). {@code moveSeq} bumps once per shot so the client animates
 * each shot exactly once; placement moves do not bump it.
 *
 * <p>Bot: random valid placement, then hunt/target shooting — checkerboard
 * parity while hunting, orthogonal neighbours of unresolved hits while
 * targeting, extending the line when two hits line up. It decides from
 * its own shot results and revealed sunk ships only, never from the
 * hidden fleet.
 */
@Component
public class BattleshipPlugin implements GamePlugin {

    static final int SIZE = 10;
    static final List<Integer> FLEET_LENGTHS = List.of(5, 4, 3, 3, 2);
    static final List<String> SHIP_NAMES =
            List.of("Carrier", "Battleship", "Cruiser", "Submarine", "Destroyer");

    private final Random random;

    public BattleshipPlugin() {
        this(new Random());
    }

    /** Test constructor: seeded placement / bot choices. */
    public BattleshipPlugin(Random random) {
        this.random = random;
    }

    @Override public String id() { return "battleship"; }
    @Override public String name() { return "Battleship"; }
    @Override public String description() {
        return "Hide your fleet, hunt theirs — sink all five ships first. 2 players.";
    }
    @Override public String icon() { return "🚢"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 2; }

    // ---------- setup ----------

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        Map<String, List<Map<String, Object>>> fleets = new LinkedHashMap<>();
        Map<String, List<Map<String, Object>>> shots = new LinkedHashMap<>();
        Map<String, Boolean> ready = new LinkedHashMap<>();
        for (String pid : playerIds) {
            // A random draft each: the placement screen opens with a full
            // fleet already afloat — shuffle/rotate, then Ready.
            fleets.put(pid, randomFleet());
            shots.put(pid, new ArrayList<>());
            ready.put(pid, false);
        }
        state.put("_fleets", fleets);
        state.put("_shots", shots);
        state.put("_ready", ready);
        state.put("phase", "PLACEMENT");
        state.put("gridSize", SIZE);
        state.put("fleetLengths", FLEET_LENGTHS);
        state.put("ready", List.of(false, false));
        state.put("shipsAfloat", List.of(FLEET_LENGTHS.size(), FLEET_LENGTHS.size()));
        state.put("lastShot", null);
        state.put("moveSeq", 0);
        state.put("lastEvent", "Place your fleet 🚢");
        return state;
    }

    // ---------- moves ----------

    @Override
    public void applyMove(Map<String, Object> state, String playerId,
                          Map<String, Object> move) {
        if (StateUtil.finished(state)) {
            throw new IllegalMoveException("Game is already finished");
        }
        if (!StateUtil.players(state).contains(playerId)) {
            throw new IllegalMoveException("You are not in this game");
        }
        String action = String.valueOf(move.getOrDefault("action", ""));
        switch (phase(state)) {
            case "PLACEMENT" -> placementMove(state, playerId, action, move);
            case "BATTLE" -> {
                if (!"fire".equals(action)) {
                    throw new IllegalMoveException("Fire at a cell");
                }
                fire(state, playerId, move);
            }
            default -> throw new IllegalMoveException("Nothing to do in this phase");
        }
    }

    private void placementMove(Map<String, Object> state, String playerId,
                               String action, Map<String, Object> move) {
        if (Boolean.TRUE.equals(readyMap(state).get(playerId))) {
            throw new IllegalMoveException("Your fleet is already locked in");
        }
        switch (action) {
            case "shuffle" -> {
                fleets(state).put(playerId, randomFleet());
                state.put("lastEvent", "Place your fleet 🚢");
            }
            case "ready" -> lockIn(state, playerId);
            case "place" -> {
                // Validate fully before mutating: a rejected fleet leaves
                // the draft and ready flag untouched.
                List<Map<String, Object>> fleet = parsePlacements(move);
                fleets(state).put(playerId, fleet);
                lockIn(state, playerId);
            }
            default -> throw new IllegalMoveException("Place your fleet first");
        }
    }

    private void lockIn(Map<String, Object> state, String playerId) {
        readyMap(state).put(playerId, true);
        List<String> players = StateUtil.players(state);
        state.put("ready", players.stream()
                .map(p -> Boolean.TRUE.equals(readyMap(state).get(p))).toList());
        if (players.stream().allMatch(p -> Boolean.TRUE.equals(readyMap(state).get(p)))) {
            state.put("phase", "BATTLE");
            state.put("turn", 0); // seat 0 fires first
            state.put("lastEvent", "⚔️ Battle stations!");
        } else {
            state.put("lastEvent", "Fleet ready — waiting for opponent…");
        }
    }

    private void fire(Map<String, Object> state, String playerId,
                      Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        int cell = StateUtil.intMove(move, "cell");
        if (cell < 0 || cell >= SIZE * SIZE) {
            throw new IllegalMoveException("Cell out of range");
        }
        List<Map<String, Object>> myShots = shots(state).get(playerId);
        for (Map<String, Object> s : myShots) {
            if (((Number) s.get("cell")).intValue() == cell) {
                throw new IllegalMoveException("You already fired there");
            }
        }
        List<String> players = StateUtil.players(state);
        int seat = players.indexOf(playerId);
        String opponentId = players.get(1 - seat);
        List<Map<String, Object>> enemyFleet = fleets(state).get(opponentId);

        Map<String, Object> hitShip = null;
        for (Map<String, Object> ship : enemyFleet) {
            if (cells(ship).contains(cell)) {
                hitShip = ship;
                break;
            }
        }
        Set<Integer> shotCells = new HashSet<>();
        for (Map<String, Object> s : myShots) {
            shotCells.add(((Number) s.get("cell")).intValue());
        }
        shotCells.add(cell);

        String result;
        List<Integer> sunkCells = List.of();
        if (hitShip == null) {
            result = "miss";
        } else if (shotCells.containsAll(cells(hitShip))) {
            result = "sunk";
            sunkCells = List.copyOf(cells(hitShip));
        } else {
            result = "hit";
        }

        Map<String, Object> shot = new LinkedHashMap<>();
        shot.put("cell", cell);
        shot.put("result", result);
        myShots.add(shot);

        int seq = ((Number) state.getOrDefault("moveSeq", 0)).intValue() + 1;
        state.put("moveSeq", seq);
        Map<String, Object> lastShot = new LinkedHashMap<>();
        lastShot.put("seat", seat);
        lastShot.put("cell", cell);
        lastShot.put("result", result);
        // Sunk cells are safe to reveal: every one was already hit.
        lastShot.put("sunkCells", sunkCells);
        lastShot.put("sunkName", "sunk".equals(result) ? hitShip.get("name") : null);
        lastShot.put("seq", seq);
        state.put("lastShot", lastShot);
        state.put("shipsAfloat", List.of(
                afloat(state, players.get(0)), afloat(state, players.get(1))));

        boolean fleetDestroyed = enemyFleet.stream()
                .allMatch(ship -> shotCells.containsAll(cells(ship)));
        if (fleetDestroyed) {
            state.put("phase", "FINISHED");
            StateUtil.finish(state, playerId, "🏆 Enemy fleet destroyed!");
            return;
        }
        // Classic rules: a hit does NOT grant an extra turn.
        state.put("turn", 1 - seat);
        state.put("lastEvent", switch (result) {
            case "hit" -> "💥 Hit!";
            case "sunk" -> "☠️ Sunk the " + hitShip.get("name") + "!";
            default -> "🌊 Miss";
        });
    }

    // ---------- bot ----------

    @Override
    public List<String> pendingActors(Map<String, Object> state) {
        if (StateUtil.finished(state)) return List.of();
        return switch (phase(state)) {
            // Simultaneous placement: everyone not yet locked in.
            case "PLACEMENT" -> StateUtil.players(state).stream()
                    .filter(p -> !Boolean.TRUE.equals(readyMap(state).get(p)))
                    .toList();
            case "BATTLE" -> List.of(StateUtil.currentPlayer(state));
            default -> List.of();
        };
    }

    @Override
    public long botDelayMillis(Map<String, Object> state, String playerId) {
        // >= 1s so shots don't feel instant; placement a touch quicker
        // than a battle shot but still paced.
        return "PLACEMENT".equals(phase(state))
                ? 1_000 + random.nextInt(401)
                : 1_100 + random.nextInt(601);
    }

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        if ("PLACEMENT".equals(phase(state))) {
            // Draft fleet is already a random valid placement.
            return Map.of("action", "ready");
        }
        return Map.of("action", "fire", "cell", botTargetCell(state, playerId));
    }

    /**
     * Hunt/target from shot history only: unresolved hits (hit cells not
     * part of a revealed sunk ship) draw fire to their orthogonal
     * neighbours, extending the line when two hits line up; otherwise
     * hunt on checkerboard parity, which no ship of length >= 2 can hide
     * from. Adjacency is legal placement, so cells around a sunk ship
     * are NOT excluded — another ship may be touching it.
     */
    int botTargetCell(Map<String, Object> state, String playerId) {
        List<String> players = StateUtil.players(state);
        String opponentId = players.get(1 - players.indexOf(playerId));
        Set<Integer> shot = new HashSet<>();
        Set<Integer> hits = new HashSet<>();
        for (Map<String, Object> s : shots(state).get(playerId)) {
            int cell = ((Number) s.get("cell")).intValue();
            shot.add(cell);
            if (!"miss".equals(s.get("result"))) hits.add(cell);
        }
        // Sunk ships are revealed to the shooter; their cells are resolved.
        Set<Integer> unresolved = new HashSet<>(hits);
        for (Map<String, Object> ship : fleets(state).get(opponentId)) {
            if (shot.containsAll(cells(ship))) unresolved.removeAll(cells(ship));
        }

        if (!unresolved.isEmpty()) {
            List<Integer> lineEnds = lineExtensions(unresolved, shot);
            if (!lineEnds.isEmpty()) {
                return lineEnds.get(random.nextInt(lineEnds.size()));
            }
            List<Integer> neighbours = new ArrayList<>();
            for (int cell : unresolved) {
                for (int n : orthogonalNeighbours(cell)) {
                    if (!shot.contains(n) && !neighbours.contains(n)) {
                        neighbours.add(n);
                    }
                }
            }
            if (!neighbours.isEmpty()) {
                return neighbours.get(random.nextInt(neighbours.size()));
            }
            // Hits boxed in by misses (touching ships): fall back to hunt.
        }
        List<Integer> hunt = new ArrayList<>();
        List<Integer> rest = new ArrayList<>();
        for (int cell = 0; cell < SIZE * SIZE; cell++) {
            if (shot.contains(cell)) continue;
            if (((cell / SIZE) + (cell % SIZE)) % 2 == 0) hunt.add(cell);
            else rest.add(cell);
        }
        List<Integer> pool = hunt.isEmpty() ? rest : hunt;
        if (pool.isEmpty()) throw new IllegalStateException("Bot has no cell to fire at");
        return pool.get(random.nextInt(pool.size()));
    }

    /** Open ends of contiguous unresolved-hit runs of length >= 2. */
    private List<Integer> lineExtensions(Set<Integer> unresolved, Set<Integer> shot) {
        List<Integer> ends = new ArrayList<>();
        for (int cell : unresolved) {
            int row = cell / SIZE, col = cell % SIZE;
            // Horizontal run starting here?
            if (col == 0 || !unresolved.contains(cell - 1)) {
                int end = cell;
                while (end % SIZE < SIZE - 1 && unresolved.contains(end + 1)) end++;
                if (end > cell) {
                    if (col > 0 && !shot.contains(cell - 1)) ends.add(cell - 1);
                    if (end % SIZE < SIZE - 1 && !shot.contains(end + 1)) ends.add(end + 1);
                }
            }
            // Vertical run starting here?
            if (row == 0 || !unresolved.contains(cell - SIZE)) {
                int end = cell;
                while (end / SIZE < SIZE - 1 && unresolved.contains(end + SIZE)) end += SIZE;
                if (end > cell) {
                    if (row > 0 && !shot.contains(cell - SIZE)) ends.add(cell - SIZE);
                    if (end / SIZE < SIZE - 1 && !shot.contains(end + SIZE)) ends.add(end + SIZE);
                }
            }
        }
        return ends;
    }

    private static List<Integer> orthogonalNeighbours(int cell) {
        int row = cell / SIZE, col = cell % SIZE;
        List<Integer> out = new ArrayList<>(4);
        if (row > 0) out.add(cell - SIZE);
        if (row < SIZE - 1) out.add(cell + SIZE);
        if (col > 0) out.add(cell - 1);
        if (col < SIZE - 1) out.add(cell + 1);
        return out;
    }

    // ---------- per-viewer public state ----------

    @Override
    public Map<String, Object> publicState(Map<String, Object> state, String viewerId) {
        if (state == null) return null;
        Map<String, Object> view = new LinkedHashMap<>();
        for (var e : state.entrySet()) {
            if (!e.getKey().startsWith("_")) view.put(e.getKey(), e.getValue());
        }
        List<String> players = StateUtil.players(state);
        int mySeat = viewerId == null ? -1 : players.indexOf(viewerId);
        view.put("mySeat", mySeat);

        // Sunk flags / afloat counts are announced information, safe for all.
        view.put("myShipStatus", shipStatus(state, mySeat >= 0 ? mySeat : 0));
        view.put("enemyShipStatus", shipStatus(state, mySeat >= 0 ? 1 - mySeat : 1));

        if (mySeat < 0) {
            // Spectator / unknown viewer: no fleet, no shot logs.
            view.put("myFleet", List.of());
            view.put("myShots", List.of());
            view.put("incomingShots", List.of());
            view.put("enemySunkShips", List.of());
            view.put("myReady", false);
            view.put("opponentReady", false);
            return view;
        }

        String me = players.get(mySeat);
        String opponent = players.get(1 - mySeat);
        Set<Integer> incomingCells = shotCells(state, opponent);
        Set<Integer> myShotCells = shotCells(state, me);

        List<Map<String, Object>> myFleet = new ArrayList<>();
        for (Map<String, Object> ship : fleets(state).get(me)) {
            List<Integer> shipCells = cells(ship);
            List<Integer> hits = shipCells.stream()
                    .filter(incomingCells::contains).toList();
            Map<String, Object> out = new LinkedHashMap<>();
            out.put("name", ship.get("name"));
            out.put("length", ship.get("length"));
            out.put("cells", List.copyOf(shipCells));
            out.put("hits", hits);
            out.put("sunk", hits.size() == shipCells.size());
            myFleet.add(out);
        }
        view.put("myFleet", myFleet);
        view.put("myShots", copyShots(state, me));
        view.put("incomingShots", copyShots(state, opponent));

        // Opponent ships revealed only once sunk (all their cells hit).
        List<Map<String, Object>> enemySunk = new ArrayList<>();
        for (Map<String, Object> ship : fleets(state).get(opponent)) {
            if (myShotCells.containsAll(cells(ship))) {
                Map<String, Object> out = new LinkedHashMap<>();
                out.put("name", ship.get("name"));
                out.put("length", ship.get("length"));
                out.put("cells", List.copyOf(cells(ship)));
                enemySunk.add(out);
            }
        }
        view.put("enemySunkShips", enemySunk);
        view.put("myReady", Boolean.TRUE.equals(readyMap(state).get(me)));
        view.put("opponentReady", Boolean.TRUE.equals(readyMap(state).get(opponent)));
        return view;
    }

    /** [{name, length, sunk}] for a seat — no cells, ever. */
    private List<Map<String, Object>> shipStatus(Map<String, Object> state, int seat) {
        List<String> players = StateUtil.players(state);
        String owner = players.get(seat);
        String shooter = players.get(1 - seat);
        Set<Integer> shotCells = shotCells(state, shooter);
        List<Map<String, Object>> out = new ArrayList<>();
        for (Map<String, Object> ship : fleets(state).get(owner)) {
            Map<String, Object> s = new LinkedHashMap<>();
            s.put("name", ship.get("name"));
            s.put("length", ship.get("length"));
            s.put("sunk", shotCells.containsAll(cells(ship)));
            out.add(s);
        }
        return out;
    }

    private int afloat(Map<String, Object> state, String ownerId) {
        List<String> players = StateUtil.players(state);
        String shooter = players.get(1 - players.indexOf(ownerId));
        Set<Integer> shotCells = shotCells(state, shooter);
        int n = 0;
        for (Map<String, Object> ship : fleets(state).get(ownerId)) {
            if (!shotCells.containsAll(cells(ship))) n++;
        }
        return n;
    }

    // ---------- placement parsing / generation ----------

    /**
     * Validate a submitted fleet: exactly the 5/4/3/3/2 lengths, every
     * ship straight, in bounds, non-overlapping (touching is fine).
     * Throws without touching state on any problem.
     */
    static List<Map<String, Object>> parsePlacements(Map<String, Object> move) {
        Object raw = move.get("placements");
        if (!(raw instanceof List<?> list) || list.size() != FLEET_LENGTHS.size()) {
            throw new IllegalMoveException("Place all " + FLEET_LENGTHS.size() + " ships");
        }
        List<Integer> lengths = new ArrayList<>();
        List<List<Integer>> allCells = new ArrayList<>();
        Set<Integer> occupied = new HashSet<>();
        for (Object entry : list) {
            if (!(entry instanceof Map<?, ?> p)) {
                throw new IllegalMoveException("Bad placement");
            }
            int row = numberField(p, "row");
            int col = numberField(p, "col");
            int length = numberField(p, "length");
            boolean horizontal = Boolean.TRUE.equals(p.get("horizontal"));
            if (length < 2 || length > 5) {
                throw new IllegalMoveException("Bad ship length");
            }
            List<Integer> shipCells = new ArrayList<>();
            for (int i = 0; i < length; i++) {
                int r = horizontal ? row : row + i;
                int c = horizontal ? col + i : col;
                if (r < 0 || r >= SIZE || c < 0 || c >= SIZE) {
                    throw new IllegalMoveException("Ship does not fit there");
                }
                int cell = r * SIZE + c;
                if (!occupied.add(cell)) {
                    throw new IllegalMoveException("Ships overlap");
                }
                shipCells.add(cell);
            }
            lengths.add(length);
            allCells.add(shipCells);
        }
        List<Integer> sorted = new ArrayList<>(lengths);
        sorted.sort(Comparator.reverseOrder());
        if (!sorted.equals(FLEET_LENGTHS)) {
            throw new IllegalMoveException("Fleet must be 5/4/3/3/2");
        }
        // Name ships in fleet order (the two 3s: Cruiser then Submarine),
        // keeping the client's submission order within each length.
        List<Map<String, Object>> fleet = new ArrayList<>();
        boolean[] used = new boolean[list.size()];
        for (int i = 0; i < FLEET_LENGTHS.size(); i++) {
            for (int j = 0; j < list.size(); j++) {
                if (!used[j] && lengths.get(j).equals(FLEET_LENGTHS.get(i))) {
                    used[j] = true;
                    fleet.add(ship(SHIP_NAMES.get(i), FLEET_LENGTHS.get(i), allCells.get(j)));
                    break;
                }
            }
        }
        return fleet;
    }

    private static int numberField(Map<?, ?> map, String key) {
        if (!(map.get(key) instanceof Number n)) {
            throw new IllegalMoveException("Placement is missing '" + key + "'");
        }
        return n.intValue();
    }

    /** Random valid fleet (touching allowed), largest ship first. */
    List<Map<String, Object>> randomFleet() {
        Set<Integer> occupied = new HashSet<>();
        List<Map<String, Object>> fleet = new ArrayList<>();
        for (int i = 0; i < FLEET_LENGTHS.size(); i++) {
            int length = FLEET_LENGTHS.get(i);
            while (true) {
                boolean horizontal = random.nextBoolean();
                int row = random.nextInt(horizontal ? SIZE : SIZE - length + 1);
                int col = random.nextInt(horizontal ? SIZE - length + 1 : SIZE);
                List<Integer> shipCells = new ArrayList<>();
                for (int k = 0; k < length; k++) {
                    shipCells.add((horizontal ? row : row + k) * SIZE
                            + (horizontal ? col + k : col));
                }
                if (shipCells.stream().anyMatch(occupied::contains)) continue;
                occupied.addAll(shipCells);
                fleet.add(ship(SHIP_NAMES.get(i), length, shipCells));
                break;
            }
        }
        return fleet;
    }

    private static Map<String, Object> ship(String name, int length, List<Integer> cells) {
        Map<String, Object> ship = new LinkedHashMap<>();
        ship.put("name", name);
        ship.put("length", length);
        ship.put("cells", new ArrayList<>(cells));
        return ship;
    }

    // ---------- state accessors ----------

    private static String phase(Map<String, Object> state) {
        return (String) state.get("phase");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, List<Map<String, Object>>> fleets(Map<String, Object> s) {
        return (Map<String, List<Map<String, Object>>>) s.get("_fleets");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, List<Map<String, Object>>> shots(Map<String, Object> s) {
        return (Map<String, List<Map<String, Object>>>) s.get("_shots");
    }

    @SuppressWarnings("unchecked")
    private static Map<String, Boolean> readyMap(Map<String, Object> s) {
        return (Map<String, Boolean>) s.get("_ready");
    }

    @SuppressWarnings("unchecked")
    private static List<Integer> cells(Map<String, Object> ship) {
        return (List<Integer>) ship.get("cells");
    }

    private static Set<Integer> shotCells(Map<String, Object> state, String playerId) {
        Set<Integer> out = new HashSet<>();
        for (Map<String, Object> s : shots(state).get(playerId)) {
            out.add(((Number) s.get("cell")).intValue());
        }
        return out;
    }

    private static List<Map<String, Object>> copyShots(
            Map<String, Object> state, String playerId) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (Map<String, Object> s : shots(state).get(playerId)) {
            out.add(new LinkedHashMap<>(s));
        }
        return out;
    }
}
