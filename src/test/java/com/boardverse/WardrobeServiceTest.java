package com.boardverse;

import com.boardverse.domain.OwnedItem;
import com.boardverse.domain.User;
import com.boardverse.repo.OwnedItemRepository;
import com.boardverse.repo.PostRepository;
import com.boardverse.repo.UserRepository;
import com.boardverse.service.AvatarCatalogue;
import com.boardverse.service.Coins;
import com.boardverse.service.SocialService;
import com.boardverse.service.WardrobeService;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.*;

/** Coins + wardrobe rules with in-memory fake repositories. */
class WardrobeServiceTest {

    private User user(long id, String name) throws Exception {
        User u = new User(name.toLowerCase(), "hash", name);
        set(u, "id", id);
        return u;
    }

    private void set(Object o, String field, Object value) throws Exception {
        Field f = o.getClass().getDeclaredField(field);
        f.setAccessible(true);
        f.set(o, value);
    }

    /** Pre-Phase-4 row: no coins, grant unclaimed, no avatar config. */
    private User legacyUser(long id, String name) throws Exception {
        User u = user(id, name);
        set(u, "coins", 0);
        set(u, "starterGrantClaimed", false);
        return u;
    }

    @SuppressWarnings("unchecked")
    private <T> T fake(Class<T> type,
                       Map<String, java.util.function.Function<Object[], Object>> handlers) {
        return (T) Proxy.newProxyInstance(getClass().getClassLoader(),
                new Class<?>[]{type}, (proxy, method, args) -> {
                    var h = handlers.get(method.getName());
                    if (h == null) throw new UnsupportedOperationException(method.getName());
                    return h.apply(args == null ? new Object[0] : args);
                });
    }

    private static class Fixture {
        User aman, priya, rohan;
        List<User> all;
        List<OwnedItem> owned = new ArrayList<>();
        WardrobeService wardrobe;
        SocialService social;
    }

    private Fixture fixture() throws Exception {
        Fixture fx = new Fixture();
        fx.aman = user(1, "Aman");
        fx.priya = user(2, "Priya");
        fx.rohan = user(3, "Rohan");
        fx.all = List.of(fx.aman, fx.priya, fx.rohan);
        UserRepository users = fake(UserRepository.class, Map.of(
                "findById", args -> fx.all.stream()
                        .filter(u -> u.getId().equals(args[0])).findFirst(),
                "save", args -> args[0]));
        OwnedItemRepository owned = fake(OwnedItemRepository.class, Map.of(
                "findByUser", args -> fx.owned.stream()
                        .filter(o -> o.getUser() == args[0]).toList(),
                "existsByUserAndItemId", args -> fx.owned.stream()
                        .anyMatch(o -> o.getUser() == args[0]
                                && o.getItemId().equals(args[1])),
                "save", args -> {
                    fx.owned.add((OwnedItem) args[0]);
                    return args[0];
                }));
        PostRepository posts = fake(PostRepository.class, Map.of(
                "save", args -> args[0]));
        fx.wardrobe = new WardrobeService(users, owned);
        fx.social = new SocialService(users, null, posts, null, null);
        return fx;
    }

    @Test
    void cataloguePricesAreServerSideAndComplete() {
        assertEquals(72, AvatarCatalogue.ITEMS.size());
        assertEquals(41, AvatarCatalogue.ITEMS.stream().filter(i -> i.free()).count());
        assertEquals(31, AvatarCatalogue.ITEMS.stream().filter(i -> !i.free()).count());
        assertEquals(300, AvatarCatalogue.byId("acc-crown").price());
        assertEquals(60, AvatarCatalogue.ITEMS.stream()
                .filter(i -> !i.free()).mapToInt(i -> i.price()).min().orElseThrow());
        // Skin tones are never paywalled; every category has a free option.
        assertTrue(AvatarCatalogue.ITEMS.stream()
                .filter(i -> i.category().equals("skin")).allMatch(i -> i.free()));
        for (String cat : AvatarCatalogue.CATEGORIES) {
            assertTrue(AvatarCatalogue.ITEMS.stream()
                    .anyMatch(i -> i.category().equals(cat) && i.free()), cat);
        }
        // Ids unique, default config uses only free items.
        assertEquals(72, AvatarCatalogue.ITEMS.stream().map(i -> i.id()).distinct().count());
        AvatarCatalogue.defaultConfig("#FF6B9D").values().forEach(id ->
                assertTrue(AvatarCatalogue.byId(id).free(), id));
        assertEquals("bg-pink",
                AvatarCatalogue.defaultConfig("#FF6B9D").get("background"));
    }

    @Test
    void configParsingSanitizesAndDefaults() {
        var parsed = AvatarCatalogue.parse(
                "{\"hair\":\"hair-bun\",\"eyes\":\"nope\",\"evil\":\"x\"}", "#4DC9FF");
        assertEquals("hair-bun", parsed.get("hair"));
        assertEquals("eyes-round", parsed.get("eyes")); // invalid -> default
        assertEquals("bg-sky", parsed.get("background")); // from legacy colour
        assertEquals(9, parsed.size());
        assertEquals(AvatarCatalogue.defaultConfig("#B4FF39"),
                AvatarCatalogue.parse(null, "#B4FF39"));
        assertEquals(AvatarCatalogue.defaultConfig("#B4FF39"),
                AvatarCatalogue.parse("not json", "#B4FF39"));
    }

    @Test
    void newAccountsStartWithGrantAndLegacyClaimsOnce() throws Exception {
        Fixture fx = fixture();
        assertEquals(Coins.STARTER_GRANT, fx.aman.getCoins());
        User legacy = legacyUser(9, "Old");
        fx.all = new ArrayList<>(fx.all);
        fx.all.add(legacy);
        assertEquals(200, fx.wardrobe.ensureStarterGrant(legacy).getCoins());
        assertEquals(200, fx.wardrobe.ensureStarterGrant(legacy).getCoins());
        assertEquals(200, fx.wardrobe.wardrobe(legacy).get("coins"));
    }

    @Test
    void buyDeductsAndOwns() throws Exception {
        Fixture fx = fixture();
        var out = fx.wardrobe.buy(fx.aman, "hair-bun"); // 80
        assertEquals(120, out.get("coins"));
        assertEquals(false, out.get("alreadyOwned"));
        assertEquals(List.of("hair-bun"), out.get("owned"));
        assertEquals(120, fx.aman.getCoins());
        var shop = fx.wardrobe.wardrobe(fx.aman);
        assertEquals(120, shop.get("coins"));
        assertEquals(List.of("hair-bun"), shop.get("owned"));
        assertEquals(72, ((List<?>) shop.get("items")).size());
    }

    @Test
    void insufficientBalanceRejectedWithoutCharge() throws Exception {
        Fixture fx = fixture();
        var e = assertThrows(IllegalArgumentException.class,
                () -> fx.wardrobe.buy(fx.aman, "acc-crown")); // 300 > 200
        assertTrue(e.getMessage().contains("Not enough coins"));
        assertEquals(200, fx.aman.getCoins());
        assertTrue(fx.owned.isEmpty());
        assertThrows(IllegalArgumentException.class,
                () -> fx.wardrobe.buy(fx.aman, "acc-nope"));
    }

    @Test
    void doubleBuyNeverDoubleCharges() throws Exception {
        Fixture fx = fixture();
        fx.wardrobe.buy(fx.aman, "acc-cap"); // 80
        var again = fx.wardrobe.buy(fx.aman, "acc-cap");
        assertEquals(true, again.get("alreadyOwned"));
        assertEquals(0, again.get("price"));
        assertEquals(120, fx.aman.getCoins());
        assertEquals(1, fx.owned.size());
        // Free items: no charge, no ownership row needed.
        var free = fx.wardrobe.buy(fx.aman, "hair-long");
        assertEquals(true, free.get("alreadyOwned"));
        assertEquals(120, fx.aman.getCoins());
        assertEquals(1, fx.owned.size());
    }

    @Test
    void equipUnownedPremiumRejectedOwnedAndFreeAccepted() throws Exception {
        Fixture fx = fixture();
        assertThrows(IllegalArgumentException.class, () ->
                fx.wardrobe.saveAvatar(fx.aman, Map.of("accessory", "acc-crown")));
        assertNull(fx.aman.getAvatarConfig());
        // Wrong category / unknown field / unknown item all rejected.
        assertThrows(IllegalArgumentException.class, () ->
                fx.wardrobe.saveAvatar(fx.aman, Map.of("hair", "eyes-round")));
        assertThrows(IllegalArgumentException.class, () ->
                fx.wardrobe.saveAvatar(fx.aman, Map.of("cape", "acc-cap")));
        assertThrows(IllegalArgumentException.class, () ->
                fx.wardrobe.saveAvatar(fx.aman, Map.of("hair", "hair-nope")));

        fx.wardrobe.buy(fx.aman, "acc-cap");
        var out = fx.wardrobe.saveAvatar(fx.aman, Map.of(
                "accessory", "acc-cap",
                "hair", "hair-long",
                "background", "bg-sky"));
        @SuppressWarnings("unchecked")
        Map<String, String> avatar = (Map<String, String>) out.get("avatar");
        assertEquals("acc-cap", avatar.get("accessory"));
        assertEquals("hair-long", avatar.get("hair"));
        assertEquals("bg-sky", avatar.get("background"));
        assertEquals("#4DC9FF", fx.aman.getAvatarColor()); // legacy colour synced
        assertEquals(120, out.get("coins"));
    }

    @Test
    void coinsEarnedOnMatchWinPlayJointDrawAndBotWin() throws Exception {
        Fixture fx = fixture();
        // Aman wins, Priya played.
        fx.social.recordMatchResult("Chess", List.of("1", "2"), List.of("1"));
        assertEquals(250, fx.aman.getCoins()); // 200 + 50
        assertEquals(210, fx.priya.getCoins()); // 200 + 10
        assertEquals(100, fx.aman.getPoints());
        // Joint winners both get the full win reward.
        fx.social.recordMatchResult("Dots and Boxes",
                List.of("1", "2", "3"), List.of("1", "2"));
        assertEquals(300, fx.aman.getCoins());
        assertEquals(260, fx.priya.getCoins());
        assertEquals(210, fx.rohan.getCoins());
        // Draw pays every human 25.
        fx.social.recordMatchResult("Tic-Tac-Toe", List.of("1", "2"), List.of());
        assertEquals(325, fx.aman.getCoins());
        assertEquals(285, fx.priya.getCoins());
        // Bot winner is not a draw: humans get the play reward.
        fx.social.recordMatchResult("Ludo", List.of("1"), List.of("bot-x-0"));
        assertEquals(335, fx.aman.getCoins());
    }

    @Test
    void legacyUserEarnsGrantPlusRewardOnFirstMatch() throws Exception {
        Fixture fx = fixture();
        User legacy = legacyUser(9, "Old");
        fx.all = new ArrayList<>(fx.all);
        fx.all.add(legacy);
        fx.social.recordMatchResult("Chess", List.of("9", "2"), List.of("9"));
        assertEquals(250, legacy.getCoins()); // 200 grant + 50 win
        fx.social.recordMatchResult("Chess", List.of("9", "2"), List.of("9"));
        assertEquals(300, legacy.getCoins()); // grant not paid twice
    }
}
