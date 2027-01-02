package com.boardverse.service;

import com.boardverse.domain.OwnedItem;
import com.boardverse.domain.User;
import com.boardverse.repo.OwnedItemRepository;
import com.boardverse.repo.UserRepository;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.locks.ReentrantLock;
import java.util.stream.Collectors;

/**
 * Avatar builder + wardrobe shop + coin purchases. Server-authoritative:
 * prices come from AvatarCatalogue, ownership and balance are checked
 * here, and a saved avatar config is validated item by item (premium
 * items must be owned) before it is stored.
 *
 * Purchases run inside a lock + transaction on a freshly loaded user
 * row, so a double-tap / retry can neither double-charge nor overspend;
 * the (user, item) unique constraint backs that up at the DB level.
 */
@Service
public class WardrobeService {

    private final UserRepository users;
    private final OwnedItemRepository owned;
    private final TransactionTemplate tx; // null in unit tests (no Spring)
    private final ReentrantLock lock = new ReentrantLock();

    @Autowired
    public WardrobeService(UserRepository users, OwnedItemRepository owned,
                           PlatformTransactionManager txManager) {
        this.users = users;
        this.owned = owned;
        this.tx = txManager == null ? null : new TransactionTemplate(txManager);
    }

    /** Test constructor: fake repositories, no transaction manager. */
    public WardrobeService(UserRepository users, OwnedItemRepository owned) {
        this(users, owned, null);
    }

    private <T> T inTx(java.util.function.Supplier<T> work) {
        lock.lock();
        try {
            return tx == null ? work.get() : tx.execute(status -> work.get());
        } finally {
            lock.unlock();
        }
    }

    private User reload(User me) {
        return users.findById(me.getId())
                .orElseThrow(() -> new IllegalArgumentException("User not found"));
    }

    /** Lazy starter grant for pre-Phase-4 accounts; safe to call always. */
    public User ensureStarterGrant(User me) {
        if (me.isStarterGrantClaimed()) return me;
        return inTx(() -> {
            User fresh = reload(me);
            if (fresh.claimStarterGrant(Coins.STARTER_GRANT)) {
                users.save(fresh);
            }
            return fresh;
        });
    }

    private Set<String> ownedIds(User user) {
        return owned.findByUser(user).stream()
                .map(OwnedItem::getItemId).collect(Collectors.toSet());
    }

    /** Shop payload: catalogue (server prices), my owned ids, balance, look. */
    public Map<String, Object> wardrobe(User me) {
        User fresh = ensureStarterGrant(me);
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("coins", fresh.getCoins());
        out.put("avatar", AvatarCatalogue.parse(fresh.getAvatarConfig(), fresh.getAvatarColor()));
        out.put("owned", ownedIds(fresh).stream().sorted().toList());
        out.put("items", AvatarCatalogue.catalogueView());
        return out;
    }

    /**
     * Buy one item. Already-owned (or free) items return alreadyOwned=true
     * with no charge, so retries/double-taps are harmless. Insufficient
     * balance is rejected before anything changes.
     */
    public Map<String, Object> buy(User me, String itemId) {
        AvatarCatalogue.Item item = AvatarCatalogue.byId(itemId);
        if (item == null) throw new IllegalArgumentException("Unknown item: " + itemId);
        return inTx(() -> {
            User fresh = reload(me);
            fresh.claimStarterGrant(Coins.STARTER_GRANT);
            boolean already = item.free() || owned.existsByUserAndItemId(fresh, item.id());
            if (!already) {
                if (!fresh.spendCoins(item.price())) {
                    throw new IllegalArgumentException(
                            "Not enough coins 🪙 (need " + item.price()
                                    + ", have " + fresh.getCoins() + ")");
                }
                owned.save(new OwnedItem(fresh, item.id()));
            }
            users.save(fresh);
            Map<String, Object> out = new LinkedHashMap<>();
            out.put("itemId", item.id());
            out.put("price", already ? 0 : item.price());
            out.put("alreadyOwned", already);
            out.put("coins", fresh.getCoins());
            out.put("owned", ownedIds(fresh).stream().sorted().toList());
            return out;
        });
    }

    /**
     * Save the equipped look. Partial configs merge onto the current one;
     * unknown keys, wrong-category items and unowned premium items are
     * rejected, so a tampered client cannot wear what it did not buy.
     */
    public Map<String, Object> saveAvatar(User me, Map<String, ?> requested) {
        if (requested == null || requested.isEmpty()) {
            throw new IllegalArgumentException("Avatar config is empty");
        }
        for (String key : requested.keySet()) {
            if (!AvatarCatalogue.CATEGORIES.contains(key)) {
                throw new IllegalArgumentException("Unknown avatar field: " + key);
            }
        }
        return inTx(() -> {
            User fresh = reload(me);
            fresh.claimStarterGrant(Coins.STARTER_GRANT);
            Map<String, String> config =
                    AvatarCatalogue.parse(fresh.getAvatarConfig(), fresh.getAvatarColor());
            Set<String> mine = ownedIds(fresh);
            for (Map.Entry<String, ?> e : requested.entrySet()) {
                String category = e.getKey();
                AvatarCatalogue.Item item =
                        AvatarCatalogue.byId(e.getValue() == null ? null : String.valueOf(e.getValue()));
                if (item == null || !item.category().equals(category)) {
                    throw new IllegalArgumentException(
                            "Invalid " + category + " item: " + e.getValue());
                }
                if (!item.free() && !mine.contains(item.id())) {
                    throw new IllegalArgumentException(
                            "You don't own " + item.name() + " yet 🪙 " + item.price());
                }
                config.put(category, item.id());
            }
            fresh.setAvatarConfig(AvatarCatalogue.toJson(config));
            // Keep the legacy colour (fallback ring/initial) in sync with
            // the chosen background so old surfaces still match the look.
            AvatarCatalogue.Item bg = AvatarCatalogue.byId(config.get("background"));
            if (bg != null && bg.swatch() != null) fresh.setAvatarColor(bg.swatch());
            users.save(fresh);
            return Dtos.userWithCoins(fresh);
        });
    }
}
