package com.boardverse;

import com.boardverse.game.IllegalMoveException;
import com.boardverse.game.StateUtil;
import com.boardverse.game.impl.UnoPlugin;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

class UnoPluginTest {

    private final UnoPlugin uno = new UnoPlugin(new Random(42));

    // ---------- helpers to build deterministic states ----------

    private static Map<String, Object> card(String id, String color, String type, int value) {
        Map<String, Object> c = new LinkedHashMap<>();
        c.put("id", id);
        c.put("color", color);
        c.put("type", type);
        c.put("value", value);
        return c;
    }

    /** State with given hands, discard top, active colour; draw pile padded. */
    private Map<String, Object> state(List<String> players,
                                      Map<String, List<Map<String, Object>>> hands,
                                      Map<String, Object> top, String activeColor) {
        Map<String, Object> s = StateUtil.baseState(players);
        Map<String, List<Map<String, Object>>> h = new LinkedHashMap<>();
        hands.forEach((k, v) -> h.put(k, new ArrayList<>(v)));
        s.put("_hands", h);
        List<Map<String, Object>> draw = new ArrayList<>();
        for (int i = 0; i < 30; i++) draw.add(card("d" + i, "blue", "number", i % 10));
        s.put("_drawPile", draw);
        s.put("_discardPile", new ArrayList<>(List.of(top)));
        s.put("_drawnCardId", null);
        s.put("activeColor", activeColor);
        s.put("direction", 1);
        s.put("moveSeq", 0);
        s.put("lastPlayed", null);
        s.put("lastDraw", null);
        s.put("finalScore", null);
        return s;
    }

    @SuppressWarnings("unchecked")
    private List<Map<String, Object>> hand(Map<String, Object> s, String pid) {
        return ((Map<String, List<Map<String, Object>>>) s.get("_hands")).get(pid);
    }

    // ---------- deck / setup ----------

    @Test
    void deckIs108AndSetupDeals7Each() {
        Map<String, Object> s = uno.initialState(List.of("a", "b", "c"));
        assertEquals(7, hand(s, "a").size());
        assertEquals(7, hand(s, "b").size());
        assertEquals(7, hand(s, "c").size());
        Map<String, Object> view = uno.publicState(s, "a");
        assertEquals(108 - 21 - 1, view.get("drawCount"));
        assertEquals(1, view.get("discardCount"));
        // Start card is always a number card (action/wild re-flipped).
        Map<?, ?> top = (Map<?, ?>) view.get("discardTop");
        assertEquals("number", top.get("type"));
        assertEquals(top.get("color"), view.get("activeColor"));
        // All card ids unique across hands + piles.
        List<String> ids = new ArrayList<>();
        hand(s, "a").forEach(c -> ids.add((String) c.get("id")));
        hand(s, "b").forEach(c -> ids.add((String) c.get("id")));
        hand(s, "c").forEach(c -> ids.add((String) c.get("id")));
        assertEquals(ids.size(), ids.stream().distinct().count());
    }

    // ---------- matching ----------

    @Test
    void matchingColourNumberAndSymbol() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(
                        card("x1", "red", "number", 3),     // colour match
                        card("x2", "blue", "number", 5),    // number match
                        card("x3", "blue", "number", 9)),   // no match
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s, "a",
                Map.of("action", "play", "cardId", "x3")));
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x2"));
        assertEquals("blue", s.get("activeColor"));
        assertEquals(1, StateUtil.turn(s));

        // Symbol match: blue skip on red skip.
        Map<String, Object> s2 = state(List.of("a", "b", "c"),
                Map.of("a", List.of(card("x1", "blue", "skip", -1),
                                     card("x2", "blue", "number", 2)),
                       "b", List.of(card("y1", "green", "number", 1)),
                       "c", List.of(card("z1", "green", "number", 1))),
                card("t", "red", "skip", -1), "red");
        uno.applyMove(s2, "a", Map.of("action", "play", "cardId", "x1"));
        assertEquals(2, StateUtil.turn(s2)); // b skipped
    }

    @Test
    void cannotPlayCardNotInHandOrOutOfTurn() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "red", "number", 3)),
                       "b", List.of(card("y1", "red", "number", 4))),
                card("t", "red", "number", 5), "red");
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s, "b",
                Map.of("action", "play", "cardId", "y1"))); // not b's turn
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s, "a",
                Map.of("action", "play", "cardId", "y1"))); // b's card
    }

    // ---------- action cards ----------

    @Test
    void skipAndReverseAndTwoPlayerReverse() {
        // 3P reverse flips direction, previous player is next.
        Map<String, Object> s = state(List.of("a", "b", "c"),
                Map.of("a", List.of(card("x1", "red", "reverse", -1),
                                     card("x2", "red", "number", 2)),
                       "b", List.of(card("y1", "green", "number", 1)),
                       "c", List.of(card("z1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x1"));
        assertEquals(-1, s.get("direction"));
        assertEquals(2, StateUtil.turn(s)); // c, going backwards

        // 2P reverse = skip: same player again.
        Map<String, Object> s2 = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "red", "reverse", -1),
                                     card("x2", "red", "number", 2)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s2, "a", Map.of("action", "play", "cardId", "x1"));
        assertEquals(0, StateUtil.turn(s2));
    }

    @Test
    void drawTwoAndWildFourMakeNextDrawAndLoseTurn() {
        Map<String, Object> s = state(List.of("a", "b", "c"),
                Map.of("a", List.of(card("x1", "red", "draw2", -1),
                                     card("x2", "red", "number", 2)),
                       "b", List.of(card("y1", "green", "number", 1)),
                       "c", List.of(card("z1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x1"));
        assertEquals(3, hand(s, "b").size());
        assertEquals(2, StateUtil.turn(s)); // c — b lost the turn
        // Penalty draw is reported for the client's staggered animation.
        @SuppressWarnings("unchecked")
        Map<String, Object> lastDraw = (Map<String, Object>) s.get("lastDraw");
        assertEquals("b", lastDraw.get("playerId"));
        assertEquals(2, lastDraw.get("count"));
        assertEquals(s.get("moveSeq"), lastDraw.get("seq"));
        assertEquals(lastDraw, uno.publicState(s, "a").get("lastDraw"));

        Map<String, Object> s2 = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "wild", "wild4", -1),
                                     card("x2", "red", "number", 2)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        // Wild without colour choice is rejected.
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s2, "a",
                Map.of("action", "play", "cardId", "x1")));
        uno.applyMove(s2, "a", Map.of("action", "play", "cardId", "x1",
                "chosenColor", "green"));
        assertEquals("green", s2.get("activeColor"));
        assertEquals(5, hand(s2, "b").size());
        assertEquals(0, StateUtil.turn(s2)); // 2P: b drew + lost turn, a again
        @SuppressWarnings("unchecked")
        Map<String, Object> lastDraw4 = (Map<String, Object>) s2.get("lastDraw");
        assertEquals("b", lastDraw4.get("playerId"));
        assertEquals(4, lastDraw4.get("count"));
    }

    @Test
    void wildChoosesColour() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "wild", "wild", -1),
                                     card("x2", "red", "number", 2)),
                       "b", List.of(card("y1", "yellow", "number", 1),
                                     card("y2", "red", "number", 1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x1",
                "chosenColor", "yellow"));
        assertEquals("yellow", s.get("activeColor"));
        // Red card no longer playable on yellow wild.
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s, "b",
                Map.of("action", "play", "cardId", "y2")));
        uno.applyMove(s, "b", Map.of("action", "play", "cardId", "y1"));
    }

    // ---------- draw flow ----------

    @Test
    void drawUnplayablePassesTurnDrawPlayableMayPlayOrPass() {
        // Draw pile top is last element: d29 = blue 9 (unplayable on red 5).
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "blue", "number", 3)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "draw"));
        assertEquals(2, hand(s, "a").size());
        assertEquals(1, StateUtil.turn(s)); // turn moved on

        // Playable draw: top of pile red 7.
        Map<String, Object> s2 = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "blue", "number", 3)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> pile = (List<Map<String, Object>>) s2.get("_drawPile");
        pile.add(card("top", "red", "number", 7));
        uno.applyMove(s2, "a", Map.of("action", "draw"));
        assertEquals(0, StateUtil.turn(s2)); // still a — decision pending
        // Only the drawn card may be played now.
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s2, "a",
                Map.of("action", "play", "cardId", "x1")));
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s2, "a",
                Map.of("action", "draw"))); // no double draw
        uno.applyMove(s2, "a", Map.of("action", "play", "cardId", "top"));
        assertEquals(1, StateUtil.turn(s2));

        // Pass path.
        Map<String, Object> s3 = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "blue", "number", 3)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> pile3 = (List<Map<String, Object>>) s3.get("_drawPile");
        pile3.add(card("top", "red", "number", 7));
        assertThrows(IllegalMoveException.class, () -> uno.applyMove(s3, "a",
                Map.of("action", "pass"))); // pass only after drawing
        uno.applyMove(s3, "a", Map.of("action", "draw"));
        uno.applyMove(s3, "a", Map.of("action", "pass"));
        assertEquals(2, hand(s3, "a").size());
        assertEquals(1, StateUtil.turn(s3));
    }

    @Test
    void reshufflesDiscardWhenDrawPileEmpty() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "blue", "number", 3)),
                       "b", List.of(card("y1", "green", "number", 1))),
                card("t", "red", "number", 5), "red");
        s.put("_drawPile", new ArrayList<>());
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> discard =
                (List<Map<String, Object>>) s.get("_discardPile");
        discard.add(0, card("old1", "green", "number", 8));
        discard.add(0, card("old2", "yellow", "skip", -1));
        uno.applyMove(s, "a", Map.of("action", "draw"));
        assertEquals(2, hand(s, "a").size());
        Map<String, Object> view = uno.publicState(s, "a");
        assertEquals(1, view.get("discardCount")); // only top remains
        assertEquals("t", ((Map<?, ?>) view.get("discardTop")).get("id"));
        assertEquals(1, view.get("drawCount")); // 2 reshuffled - 1 drawn
    }

    // ---------- win / uno / privacy / bot ----------

    @Test
    void winScoresOpponentsRemainingCards() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "red", "number", 3)),
                       "b", List.of(card("y1", "green", "number", 9),
                                     card("y2", "blue", "skip", -1),
                                     card("y3", "wild", "wild", -1))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x1"));
        assertTrue(StateUtil.finished(s));
        assertEquals("a", s.get("winner"));
        assertEquals(9 + 20 + 50, s.get("finalScore"));
    }

    @Test
    void unoBadgeAtOneCard() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "red", "number", 3),
                                     card("x2", "red", "number", 4)),
                       "b", List.of(card("y1", "green", "number", 1),
                                     card("y2", "green", "number", 2))),
                card("t", "red", "number", 5), "red");
        uno.applyMove(s, "a", Map.of("action", "play", "cardId", "x1"));
        assertTrue(String.valueOf(s.get("lastEvent")).contains("UNO"));
        assertEquals(List.of("a"), uno.publicState(s, "b").get("unoPlayerIds"));
    }

    @Test
    void publicStateHidesOtherHandsAndPiles() {
        Map<String, Object> s = uno.initialState(List.of("a", "b"));
        Map<String, Object> viewA = uno.publicState(s, "a");
        for (String key : viewA.keySet()) {
            assertFalse(key.startsWith("_"), "private key leaked: " + key);
        }
        @SuppressWarnings("unchecked")
        List<Map<String, Object>> myHand =
                (List<Map<String, Object>>) viewA.get("myHand");
        assertEquals(7, myHand.size());
        List<String> bIds = hand(s, "b").stream()
                .map(c -> (String) c.get("id")).toList();
        for (Map<String, Object> c : myHand) {
            assertFalse(bIds.contains(c.get("id")));
        }
        assertEquals(Map.of("a", 7, "b", 7), viewA.get("handCounts"));
        // Null viewer (lobby broadcast) sees no hand at all.
        assertEquals(List.of(), uno.publicState(s, null).get("myHand"));
        // Playable ids only for the player whose turn it is, and every
        // playable id belongs to that player's hand.
        List<String> aIds = hand(s, "a").stream()
                .map(c -> (String) c.get("id")).toList();
        for (Object pid : (List<?>) viewA.get("playableCardIds")) {
            assertTrue(aIds.contains(pid));
        }
        assertEquals(List.of(), uno.publicState(s, "b").get("playableCardIds"));
    }

    @Test
    void botAlwaysPlaysLegalMoveAndGameTerminates() {
        UnoPlugin bot = new UnoPlugin(new Random(7));
        Map<String, Object> s = bot.initialState(List.of("a", "b", "c", "d"));
        int guard = 0;
        while (!StateUtil.finished(s) && guard++ < 5000) {
            String current = StateUtil.currentPlayer(s);
            Map<String, Object> move = bot.botMove(s, current);
            bot.applyMove(s, current, move); // throws if illegal
        }
        assertTrue(StateUtil.finished(s), "bot game should finish");
        assertNotNull(s.get("winner"));
        assertEquals(0, hand(s, (String) s.get("winner")).size());
    }

    @Test
    void botChoosesMostCommonColourForWild() {
        Map<String, Object> s = state(List.of("a", "b"),
                Map.of("a", List.of(card("x1", "wild", "wild", -1),
                                     card("x2", "green", "number", 2),
                                     card("x3", "green", "number", 3),
                                     card("x4", "blue", "number", 4)),
                       "b", List.of(card("y1", "yellow", "number", 1))),
                card("t", "red", "number", 5), "red");
        // Green/blue cards unplayable on red 5, so bot must use the wild.
        Map<String, Object> move = uno.botMove(s, "a");
        assertEquals("play", move.get("action"));
        assertEquals("green", move.get("chosenColor"));
    }
}
