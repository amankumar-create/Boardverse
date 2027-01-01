package com.boardverse.game.impl;

import com.boardverse.game.GamePlugin;
import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import org.springframework.stereotype.Component;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Uno — the classic colour/number matching card game, 2–4 players.
 *
 * <p>Layout inspiration (Plato's Ocho): opponents around a central table,
 * draw + discard piles in the middle, your hand fanned along the bottom.
 * Artwork and styling are original BoardVerse vector drawing.
 *
 * <p>Privacy: every hand, the draw pile and the discard pile below the top
 * card live in underscore-prefixed state keys. {@link #publicState} builds a
 * per-viewer view exposing only the viewer's own hand, opponent card
 * <em>counts</em>, the discard top card and pile sizes — a client can never
 * see another player's cards or peek at the deck.
 *
 * <p>Rules: standard 108-card deck, 7 cards each. Match colour, number or
 * symbol, or play a wild and choose the colour. Skip / Reverse (2P reverse
 * acts as skip) / Draw Two / Wild Draw Four make the next player draw and
 * lose their turn. Tap draw pile to draw one; if that card is playable you
 * may play it immediately or pass, otherwise the turn moves on. First to
 * empty their hand wins; the score shown is the value of opponents'
 * remaining cards (numbers face value, actions 20, wilds 50).
 *
 * <p>Simplifications (documented): start card is re-flipped until it is a
 * number card (no opening action effects); no Wild Draw Four challenge and
 * no draw stacking; UNO is called automatically (badge + banner, no
 * penalty for forgetting); if the last card played is a Draw Two / Wild
 * Draw Four the next player does not draw before scoring; no turn timer.
 *
 * <p>Move payloads: {@code {"action":"play","cardId":"c42","chosenColor":"red"}}
 * (chosenColor only for wilds), {@code {"action":"draw"}},
 * {@code {"action":"pass"}} (only after drawing a playable card).
 */
@Component
public class UnoPlugin implements GamePlugin {

    static final List<String> COLORS = List.of("red", "yellow", "green", "blue");
    static final int HAND_SIZE = 7;

    private final Random random;

    public UnoPlugin() {
        this(new Random());
    }

    /** Test constructor: seeded shuffle. */
    public UnoPlugin(Random random) {
        this.random = random;
    }

    @Override public String id() { return "uno"; }
    @Override public String name() { return "Uno"; }
    @Override public String description() {
        return "Match colour or number, drop skips and +2s, shout UNO at one "
                + "card. 2–4 players.";
    }
    @Override public String icon() { return "🃏"; }
    @Override public int minPlayers() { return 2; }
    @Override public int maxPlayers() { return 4; }

    // ---------- setup ----------

    @Override
    public Map<String, Object> initialState(List<String> playerIds) {
        Map<String, Object> state = StateUtil.baseState(playerIds);
        List<Map<String, Object>> deck = buildDeck();
        Collections.shuffle(deck, random);

        Map<String, List<Map<String, Object>>> hands = new LinkedHashMap<>();
        for (String pid : playerIds) hands.put(pid, new ArrayList<>());
        for (int i = 0; i < HAND_SIZE; i++) {
            for (String pid : playerIds) hands.get(pid).add(drawTop(deck));
        }
        // Start card: re-flip action/wild cards to the bottom of the deck
        // until a number card shows, so nobody opens skipped or drawing.
        List<Map<String, Object>> discard = new ArrayList<>();
        Map<String, Object> start = drawTop(deck);
        while (!"number".equals(start.get("type"))) {
            deck.add(0, start);
            start = drawTop(deck);
        }
        discard.add(start);

        state.put("_hands", hands);
        state.put("_drawPile", deck);
        state.put("_discardPile", discard);
        state.put("_drawnCardId", null);
        state.put("activeColor", start.get("color"));
        state.put("direction", 1);
        state.put("moveSeq", 0);
        state.put("lastPlayed", null);
        state.put("lastDraw", null);
        state.put("finalScore", null);
        state.put("lastEvent", "Match the " + start.get("color") + " "
                + start.get("value"));
        return state;
    }

    /** The standard 108-card deck, ids c0..c107 in construction order. */
    static List<Map<String, Object>> buildDeck() {
        List<Map<String, Object>> deck = new ArrayList<>(108);
        int id = 0;
        for (String color : COLORS) {
            deck.add(card(id++, color, "number", 0));
            for (int v = 1; v <= 9; v++) {
                deck.add(card(id++, color, "number", v));
                deck.add(card(id++, color, "number", v));
            }
            for (String type : List.of("skip", "reverse", "draw2")) {
                deck.add(card(id++, color, type, -1));
                deck.add(card(id++, color, type, -1));
            }
        }
        for (int i = 0; i < 4; i++) deck.add(card(id++, "wild", "wild", -1));
        for (int i = 0; i < 4; i++) deck.add(card(id++, "wild", "wild4", -1));
        return deck;
    }

    private static Map<String, Object> card(int id, String color, String type, int value) {
        Map<String, Object> c = new LinkedHashMap<>();
        c.put("id", "c" + id);
        c.put("color", color);
        c.put("type", type);
        c.put("value", value);
        return c;
    }

    // ---------- moves ----------

    @Override
    public void applyMove(Map<String, Object> state, String playerId,
                          Map<String, Object> move) {
        StateUtil.requireTurn(state, playerId);
        String action = String.valueOf(move.getOrDefault("action", ""));
        switch (action) {
            case "play" -> play(state, playerId, move);
            case "draw" -> draw(state, playerId);
            case "pass" -> pass(state, playerId);
            default -> throw new IllegalMoveException("Unknown action");
        }
    }

    private void play(Map<String, Object> state, String playerId,
                      Map<String, Object> move) {
        String cardId = String.valueOf(move.getOrDefault("cardId", ""));
        List<Map<String, Object>> hand = hands(state).get(playerId);
        Map<String, Object> card = hand.stream()
                .filter(c -> cardId.equals(c.get("id"))).findFirst()
                .orElseThrow(() -> new IllegalMoveException("That card is not in your hand"));
        String drawnId = (String) state.get("_drawnCardId");
        if (drawnId != null && !drawnId.equals(cardId)) {
            throw new IllegalMoveException("After drawing you may only play the drawn card");
        }
        if (!isPlayable(state, card)) {
            throw new IllegalMoveException("Card does not match the "
                    + state.get("activeColor") + " " + describe(topCard(state)));
        }
        String type = (String) card.get("type");
        boolean wild = type.equals("wild") || type.equals("wild4");
        String chosen = move.get("chosenColor") instanceof String s ? s : null;
        if (wild && (chosen == null || !COLORS.contains(chosen))) {
            throw new IllegalMoveException("Choose a colour for the wild card");
        }

        hand.remove(card);
        discardPile(state).add(card);
        state.put("_drawnCardId", null);
        state.put("activeColor", wild ? chosen : card.get("color"));
        bumpSeq(state);
        state.put("lastPlayed", Map.of(
                "playerId", playerId, "card", card, "seq", state.get("moveSeq")));
        state.put("lastDraw", null);

        if (hand.isEmpty()) {
            int score = 0;
            for (var e : hands(state).entrySet()) {
                if (e.getKey().equals(playerId)) continue;
                for (Map<String, Object> c : e.getValue()) score += cardValue(c);
            }
            state.put("finalScore", score);
            StateUtil.finish(state, playerId,
                    "🏆 Uno out! +" + score + " pts of cards left in hands");
            return;
        }

        String event = "Played " + describe(card)
                + (wild ? " — colour is now " + chosen : "");
        if (hand.size() == 1) event += " · UNO! 🃏";

        int players = StateUtil.players(state).size();
        switch (type) {
            case "skip" -> {
                event += " · next player skipped ⦸";
                advance(state, 2);
            }
            case "reverse" -> {
                state.put("direction", -direction(state));
                event += " · direction reversed ⇄";
                // 2P: reverse acts as skip — same player goes again.
                advance(state, players == 2 ? 2 : 1);
            }
            case "draw2", "wild4" -> {
                int n = type.equals("draw2") ? 2 : 4;
                String victim = playerAt(state, 1);
                int drawn = drawCards(state, victim, n);
                // Client animates each penalty card deck -> victim,
                // sequenced after the played-card flight (same seq).
                state.put("lastDraw", Map.of(
                        "playerId", victim, "count", drawn,
                        "seq", state.get("moveSeq")));
                event += " · next player draws " + drawn + " and loses a turn";
                advance(state, 2);
            }
            default -> advance(state, 1);
        }
        state.put("lastEvent", event);
    }

    private void draw(Map<String, Object> state, String playerId) {
        if (state.get("_drawnCardId") != null) {
            throw new IllegalMoveException("You already drew — play it or pass");
        }
        Map<String, Object> card = drawOne(state);
        bumpSeq(state);
        state.put("lastPlayed", null);
        if (card == null) {
            // Deck and discard exhausted (near-impossible): turn passes.
            state.put("lastDraw", Map.of(
                    "playerId", playerId, "count", 0, "seq", state.get("moveSeq")));
            state.put("lastEvent", "No cards left to draw — turn passes");
            advance(state, 1);
            return;
        }
        hands(state).get(playerId).add(card);
        state.put("lastDraw", Map.of(
                "playerId", playerId, "count", 1, "seq", state.get("moveSeq")));
        if (isPlayable(state, card)) {
            // Keep the turn: play the drawn card or pass.
            state.put("_drawnCardId", card.get("id"));
            state.put("lastEvent", "Drew a card — play it or pass");
        } else {
            state.put("lastEvent", "Drew a card");
            advance(state, 1);
        }
    }

    private void pass(Map<String, Object> state, String playerId) {
        if (state.get("_drawnCardId") == null) {
            throw new IllegalMoveException("Draw a card first");
        }
        state.put("_drawnCardId", null);
        bumpSeq(state);
        state.put("lastEvent", "Kept the drawn card");
        advance(state, 1);
    }

    // ---------- bot ----------

    @Override
    public Map<String, Object> botMove(Map<String, Object> state, String playerId) {
        List<Map<String, Object>> hand = hands(state).get(playerId);
        String drawnId = (String) state.get("_drawnCardId");
        if (drawnId != null) {
            Map<String, Object> drawn = hand.stream()
                    .filter(c -> drawnId.equals(c.get("id"))).findFirst().orElse(null);
            if (drawn != null && isPlayable(state, drawn)) return playMove(state, hand, drawn);
            return Map.of("action", "pass");
        }
        List<Map<String, Object>> playable = hand.stream()
                .filter(c -> isPlayable(state, c)).toList();
        if (playable.isEmpty()) return Map.of("action", "draw");

        boolean nextIsUno = hands(state).get(playerAt(state, 1)).size() == 1;
        Map<String, Object> best = playable.stream()
                .max(Comparator.comparingInt(c -> botScore(state, hand, c, nextIsUno)))
                .orElseThrow();
        return playMove(state, hand, best);
    }

    /** Heuristic: action cards first, wilds held back, punish a UNO next player. */
    private int botScore(Map<String, Object> state, List<Map<String, Object>> hand,
                         Map<String, Object> card, boolean nextIsUno) {
        String type = (String) card.get("type");
        int score = switch (type) {
            case "draw2" -> nextIsUno ? 90 : 50;
            case "skip", "reverse" -> nextIsUno ? 85 : 45;
            case "wild4" -> nextIsUno ? 95 : 8;
            case "wild" -> 12;
            default -> 20 + (Integer) card.get("value");
        };
        // Prefer shedding from the colour we hold most of.
        long sameColor = hand.stream()
                .filter(c -> card.get("color").equals(c.get("color"))).count();
        return score + (int) sameColor;
    }

    private Map<String, Object> playMove(Map<String, Object> state,
                                         List<Map<String, Object>> hand,
                                         Map<String, Object> card) {
        Map<String, Object> move = new LinkedHashMap<>();
        move.put("action", "play");
        move.put("cardId", card.get("id"));
        String type = (String) card.get("type");
        if (type.equals("wild") || type.equals("wild4")) {
            move.put("chosenColor", mostCommonColor(hand, card));
        }
        return move;
    }

    private String mostCommonColor(List<Map<String, Object>> hand,
                                   Map<String, Object> excluding) {
        String best = "red";
        long bestCount = -1;
        for (String color : COLORS) {
            long n = hand.stream()
                    .filter(c -> c != excluding && color.equals(c.get("color"))).count();
            if (n > bestCount) {
                bestCount = n;
                best = color;
            }
        }
        return best;
    }

    // ---------- per-viewer public state ----------

    @Override
    public Map<String, Object> publicState(Map<String, Object> state, String viewerId) {
        if (state == null) return null;
        Map<String, Object> view = new LinkedHashMap<>();
        for (var e : state.entrySet()) {
            if (!e.getKey().startsWith("_")) view.put(e.getKey(), e.getValue());
        }
        Map<String, List<Map<String, Object>>> hands = hands(state);
        Map<String, Integer> counts = new LinkedHashMap<>();
        List<String> uno = new ArrayList<>();
        for (String pid : StateUtil.players(state)) {
            int n = hands.getOrDefault(pid, List.of()).size();
            counts.put(pid, n);
            if (n == 1 && !StateUtil.finished(state)) uno.add(pid);
        }
        view.put("handCounts", counts);
        view.put("unoPlayerIds", uno);
        view.put("discardTop", topCard(state));
        view.put("discardCount", discardPile(state).size());
        view.put("drawCount", drawPile(state).size());
        boolean myTurn = viewerId != null && !StateUtil.finished(state)
                && StateUtil.currentPlayer(state).equals(viewerId);
        view.put("myHand", viewerId == null
                ? List.of()
                : new ArrayList<>(hands.getOrDefault(viewerId, List.of())));
        view.put("awaitingDrawDecision", state.get("_drawnCardId") != null);
        view.put("myDrawnCardId", myTurn ? state.get("_drawnCardId") : null);
        List<String> playable = new ArrayList<>();
        if (myTurn) {
            String drawnId = (String) state.get("_drawnCardId");
            for (Map<String, Object> c : hands.getOrDefault(viewerId, List.of())) {
                if (drawnId != null && !drawnId.equals(c.get("id"))) continue;
                if (isPlayable(state, c)) playable.add((String) c.get("id"));
            }
        }
        view.put("playableCardIds", playable);
        return view;
    }

    // ---------- helpers ----------

    static boolean isPlayable(Map<String, Object> state, Map<String, Object> card) {
        String type = (String) card.get("type");
        if (type.equals("wild") || type.equals("wild4")) return true;
        if (card.get("color").equals(state.get("activeColor"))) return true;
        Map<String, Object> top = topCard(state);
        if (type.equals("number")) {
            return "number".equals(top.get("type"))
                    && card.get("value").equals(top.get("value"));
        }
        return type.equals(top.get("type")); // skip/reverse/draw2 match symbol
    }

    static int cardValue(Map<String, Object> card) {
        return switch ((String) card.get("type")) {
            case "number" -> (Integer) card.get("value");
            case "wild", "wild4" -> 50;
            default -> 20;
        };
    }

    static String describe(Map<String, Object> card) {
        return switch ((String) card.get("type")) {
            case "number" -> card.get("color") + " " + card.get("value");
            case "skip" -> card.get("color") + " Skip";
            case "reverse" -> card.get("color") + " Reverse";
            case "draw2" -> card.get("color") + " +2";
            case "wild" -> "Wild";
            case "wild4" -> "Wild +4";
            default -> String.valueOf(card.get("type"));
        };
    }

    private int direction(Map<String, Object> state) {
        return ((Number) state.get("direction")).intValue();
    }

    private String playerAt(Map<String, Object> state, int steps) {
        List<String> players = StateUtil.players(state);
        int idx = Math.floorMod(StateUtil.turn(state) + direction(state) * steps,
                players.size());
        return players.get(idx);
    }

    private void advance(Map<String, Object> state, int steps) {
        List<String> players = StateUtil.players(state);
        state.put("turn", Math.floorMod(
                StateUtil.turn(state) + direction(state) * steps, players.size()));
    }

    private void bumpSeq(Map<String, Object> state) {
        state.put("moveSeq", ((Number) state.get("moveSeq")).intValue() + 1);
    }

    /** Draw n cards into a hand (reshuffling discard as needed). Returns drawn. */
    private int drawCards(Map<String, Object> state, String playerId, int n) {
        int drawn = 0;
        for (int i = 0; i < n; i++) {
            Map<String, Object> c = drawOne(state);
            if (c == null) break;
            hands(state).get(playerId).add(c);
            drawn++;
        }
        return drawn;
    }

    /** Top of draw pile, reshuffling the discard (minus its top) when empty. */
    private Map<String, Object> drawOne(Map<String, Object> state) {
        List<Map<String, Object>> pile = drawPile(state);
        if (pile.isEmpty()) {
            List<Map<String, Object>> discard = discardPile(state);
            if (discard.size() <= 1) return null;
            Map<String, Object> top = discard.remove(discard.size() - 1);
            pile.addAll(discard);
            discard.clear();
            discard.add(top);
            Collections.shuffle(pile, random);
        }
        return drawTop(pile);
    }

    private static Map<String, Object> drawTop(List<Map<String, Object>> pile) {
        return pile.remove(pile.size() - 1);
    }

    private static Map<String, Object> topCard(Map<String, Object> state) {
        List<Map<String, Object>> discard = discardPile(state);
        return discard.get(discard.size() - 1);
    }

    @SuppressWarnings("unchecked")
    private static Map<String, List<Map<String, Object>>> hands(Map<String, Object> s) {
        return (Map<String, List<Map<String, Object>>>) s.get("_hands");
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> drawPile(Map<String, Object> s) {
        return (List<Map<String, Object>>) s.get("_drawPile");
    }

    @SuppressWarnings("unchecked")
    private static List<Map<String, Object>> discardPile(Map<String, Object> s) {
        return (List<Map<String, Object>>) s.get("_discardPile");
    }
}
