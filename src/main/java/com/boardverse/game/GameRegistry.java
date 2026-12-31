package com.boardverse.game;

import org.springframework.stereotype.Component;

import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/**
 * Auto-discovers every {@link GamePlugin} bean. Adding a game = adding one
 * {@code @Component} class; nothing here (or anywhere else) changes.
 */
@Component
public class GameRegistry {

    private final Map<String, GamePlugin> byId = new LinkedHashMap<>();

    public GameRegistry(List<GamePlugin> plugins) {
        for (GamePlugin plugin : plugins) {
            GamePlugin clash = byId.putIfAbsent(plugin.id(), plugin);
            if (clash != null) {
                throw new IllegalStateException("Duplicate game id: " + plugin.id());
            }
        }
    }

    public Optional<GamePlugin> find(String id) {
        return Optional.ofNullable(byId.get(id));
    }

    public GamePlugin require(String id) {
        return find(id).orElseThrow(() -> new IllegalArgumentException("Unknown game: " + id));
    }

    public Collection<GamePlugin> all() {
        return byId.values();
    }
}
