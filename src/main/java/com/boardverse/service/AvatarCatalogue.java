package com.boardverse.service;

import com.fasterxml.jackson.databind.ObjectMapper;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Server-authoritative avatar catalogue: every wearable item, its category
 * and its coin price live here and only here. The client fetches this list
 * (GET /api/wardrobe) and mirrors item ids for rendering; it never sets a
 * price. An avatar config is one item id per category:
 * skin, hair, hairColor, eyes, mouth, outfit, outfitColor, accessory,
 * background. Free items (price 0) are owned by everyone; premium items
 * must be bought with coins (see WardrobeService) before they can be worn.
 */
public final class AvatarCatalogue {

    private AvatarCatalogue() {}

    /** One catalogue item. swatch is the preview hex for colour-ish items. */
    public record Item(String id, String category, String name, String icon,
                       int price, String swatch) {
        public boolean free() { return price == 0; }
        public Map<String, Object> view() {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("id", id);
            m.put("category", category);
            m.put("name", name);
            m.put("icon", icon);
            m.put("price", price);
            if (swatch != null) m.put("swatch", swatch);
            return m;
        }
    }

    /** Config keys in builder-tab order. */
    public static final List<String> CATEGORIES = List.of(
            "skin", "hair", "hairColor", "eyes", "mouth",
            "outfit", "outfitColor", "accessory", "background");

    private static Item item(String id, String cat, String name, String icon,
                             int price, String swatch) {
        return new Item(id, cat, name, icon, price, swatch);
    }

    public static final List<Item> ITEMS = build();

    private static List<Item> build() {
        List<Item> items = new ArrayList<>();
        // Skin tones — always free, never paywalled.
        String[][] skins = {
                {"skin-1", "Porcelain", "#FFE3C9"}, {"skin-2", "Sand", "#F7CFA5"},
                {"skin-3", "Honey", "#E8B07D"}, {"skin-4", "Amber", "#C68642"},
                {"skin-5", "Bronze", "#9C6642"}, {"skin-6", "Espresso", "#6F4527"}};
        for (String[] s : skins) items.add(item(s[0], "skin", s[1], "🎨", 0, s[2]));

        items.add(item("hair-buzz", "hair", "Buzz", "💇", 0, null));
        items.add(item("hair-crop", "hair", "Crop", "💇", 0, null));
        items.add(item("hair-long", "hair", "Long", "💇", 0, null));
        items.add(item("hair-bald", "hair", "Bald", "💇", 0, null));
        items.add(item("hair-bun", "hair", "Bun", "💇", 80, null));
        items.add(item("hair-curls", "hair", "Curls", "💇", 100, null));
        items.add(item("hair-spikes", "hair", "Spikes", "💇", 120, null));
        items.add(item("hair-mohawk", "hair", "Mohawk", "💇", 150, null));

        items.add(item("haircolor-black", "hairColor", "Black", "🎨", 0, "#26221F"));
        items.add(item("haircolor-brown", "hairColor", "Brown", "🎨", 0, "#6B4226"));
        items.add(item("haircolor-blond", "hairColor", "Blond", "🎨", 0, "#F2C14E"));
        items.add(item("haircolor-red", "hairColor", "Ginger", "🎨", 0, "#C6532B"));
        items.add(item("haircolor-blue", "hairColor", "Blue", "🎨", 60, "#3E7BFA"));
        items.add(item("haircolor-pink", "hairColor", "Pink", "🎨", 60, "#FF6B9D"));
        items.add(item("haircolor-green", "hairColor", "Green", "🎨", 80, "#2ED573"));
        items.add(item("haircolor-silver", "hairColor", "Silver", "🎨", 100, "#C0C8D8"));

        items.add(item("eyes-round", "eyes", "Round", "👀", 0, null));
        items.add(item("eyes-happy", "eyes", "Happy", "👀", 0, null));
        items.add(item("eyes-wink", "eyes", "Wink", "👀", 0, null));
        items.add(item("eyes-sleepy", "eyes", "Sleepy", "👀", 60, null));
        items.add(item("eyes-star", "eyes", "Star", "👀", 80, null));
        items.add(item("eyes-heart", "eyes", "Heart", "👀", 100, null));

        items.add(item("mouth-smile", "mouth", "Smile", "👄", 0, null));
        items.add(item("mouth-grin", "mouth", "Grin", "👄", 0, null));
        items.add(item("mouth-calm", "mouth", "Calm", "👄", 0, null));
        items.add(item("mouth-laugh", "mouth", "Laugh", "👄", 60, null));
        items.add(item("mouth-wow", "mouth", "Wow", "👄", 60, null));
        items.add(item("mouth-cat", "mouth", "Cat", "👄", 80, null));

        items.add(item("outfit-tee", "outfit", "Tee", "👕", 0, null));
        items.add(item("outfit-hoodie", "outfit", "Hoodie", "👕", 0, null));
        items.add(item("outfit-shirt", "outfit", "Shirt", "👕", 0, null));
        items.add(item("outfit-jersey", "outfit", "Jersey", "👕", 100, null));
        items.add(item("outfit-jacket", "outfit", "Jacket", "👕", 120, null));
        items.add(item("outfit-dress", "outfit", "Dress", "👕", 150, null));
        items.add(item("outfit-suit", "outfit", "Suit", "👕", 200, null));

        String[][] candy = {
                {"lime", "Lime", "#B4FF39"}, {"coral", "Coral", "#FF7A59"},
                {"sky", "Sky", "#4DC9FF"}, {"gold", "Gold", "#FFD23F"},
                {"violet", "Violet", "#B388FF"}, {"pink", "Pink", "#FF6B9D"},
                {"teal", "Teal", "#2EE6C8"}, {"orange", "Orange", "#FF9F43"}};
        for (String[] c : candy) {
            items.add(item("outfitcolor-" + c[0], "outfitColor", c[1], "🎨", 0, c[2]));
        }
        items.add(item("outfitcolor-black", "outfitColor", "Black", "🎨", 60, "#23232B"));
        items.add(item("outfitcolor-white", "outfitColor", "White", "🎨", 60, "#FFFFFF"));
        for (String[] c : candy) {
            items.add(item("bg-" + c[0], "background", c[1], "🖼️", 0, c[2]));
        }
        items.add(item("bg-dots", "background", "Dots", "🖼️", 120, "#4DC9FF"));
        items.add(item("bg-stripes", "background", "Stripes", "🖼️", 120, "#FFD23F"));
        items.add(item("bg-sunset", "background", "Sunset", "🖼️", 150, "#FF7A59"));
        items.add(item("bg-galaxy", "background", "Galaxy", "🖼️", 250, "#3B2E7A"));

        items.add(item("acc-none", "accessory", "None", "✨", 0, null));
        items.add(item("acc-glasses", "accessory", "Glasses", "👓", 0, null));
        items.add(item("acc-earrings", "accessory", "Earrings", "✨", 80, null));
        items.add(item("acc-cap", "accessory", "Cap", "🧢", 80, null));
        items.add(item("acc-bow", "accessory", "Bow", "🎀", 80, null));
        items.add(item("acc-beanie", "accessory", "Beanie", "🧢", 100, null));
        items.add(item("acc-shades", "accessory", "Shades", "🕶️", 100, null));
        items.add(item("acc-headphones", "accessory", "Headphones", "🎧", 150, null));
        items.add(item("acc-crown", "accessory", "Crown", "👑", 300, null));
        return List.copyOf(items);
    }

    private static final Map<String, Item> BY_ID = index();

    private static Map<String, Item> index() {
        Map<String, Item> m = new LinkedHashMap<>();
        for (Item i : ITEMS) m.put(i.id(), i);
        return Map.copyOf(m);
    }

    public static Item byId(String id) {
        return id == null ? null : BY_ID.get(id);
    }

    public static List<Map<String, Object>> catalogueView() {
        return ITEMS.stream().map(Item::view).toList();
    }

    /**
     * Default look for a user who never opened the builder, derived from
     * their legacy avatar colour so existing users keep their colour
     * identity as outfit + background.
     */
    public static Map<String, String> defaultConfig(String avatarColor) {
        String candy = candyNameFor(avatarColor);
        Map<String, String> m = new LinkedHashMap<>();
        m.put("skin", "skin-3");
        m.put("hair", "hair-crop");
        m.put("hairColor", "haircolor-black");
        m.put("eyes", "eyes-round");
        m.put("mouth", "mouth-smile");
        m.put("outfit", "outfit-tee");
        // Outfit contrasts with the background (same colour would make
        // the torso vanish into the backdrop).
        m.put("outfitColor", "outfitcolor-" + switch (candy) {
            case "lime", "gold" -> "violet";
            case "pink", "teal" -> "sky";
            case "sky", "coral", "orange" -> "violet";
            default -> "gold"; // violet backdrop
        });
        m.put("accessory", "acc-none");
        m.put("background", "bg-" + candy);
        return m;
    }

    /** Nearest candy colour name for a legacy #RRGGBB avatar colour. */
    static String candyNameFor(String hex) {
        if (hex == null || !hex.matches("#[0-9a-fA-F]{6}")) return "lime";
        int r = Integer.parseInt(hex.substring(1, 3), 16);
        int g = Integer.parseInt(hex.substring(3, 5), 16);
        int b = Integer.parseInt(hex.substring(5, 7), 16);
        String best = "lime";
        long bestDist = Long.MAX_VALUE;
        for (Item i : ITEMS) {
            if (!i.category().equals("background") || !i.free()) continue;
            String s = i.swatch();
            long dr = r - Integer.parseInt(s.substring(1, 3), 16);
            long dg = g - Integer.parseInt(s.substring(3, 5), 16);
            long db = b - Integer.parseInt(s.substring(5, 7), 16);
            long d = dr * dr + dg * dg + db * db;
            if (d < bestDist) {
                bestDist = d;
                best = i.id().substring(3);
            }
        }
        return best;
    }

    private static final ObjectMapper JSON = new ObjectMapper();

    /** Canonical JSON stored on the user row. */
    public static String toJson(Map<String, String> config) {
        try {
            return JSON.writeValueAsString(config);
        } catch (Exception e) {
            throw new IllegalStateException("avatar config not serializable", e);
        }
    }

    /**
     * Stored config (or the colour-derived default when null/legacy),
     * sanitized: unknown keys dropped, invalid/missing values replaced
     * with defaults. Always returns exactly the 9 category keys, so
     * payloads are stable and the client never renders garbage.
     */
    public static Map<String, String> parse(String json, String avatarColor) {
        Map<String, String> out = defaultConfig(avatarColor);
        if (json == null || json.isBlank()) return out;
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> raw = JSON.readValue(json, Map.class);
            for (String cat : CATEGORIES) {
                Object v = raw.get(cat);
                Item item = v == null ? null : byId(String.valueOf(v));
                if (item != null && item.category().equals(cat)) {
                    out.put(cat, item.id());
                }
            }
        } catch (Exception ignored) {
            // Corrupt stored config: fall back to the default look.
        }
        return out;
    }
}
