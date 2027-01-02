package com.boardverse.domain;

import jakarta.persistence.*;

@Entity
@Table(name = "users")
public class User {
    @Id @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(unique = true, nullable = false, length = 40)
    private String username;

    @Column(nullable = false)
    private String passwordHash;

    @Column(nullable = false, length = 60)
    private String displayName;

    @Column(length = 200)
    private String bio = "";

    @Column(length = 16)
    private String avatarColor = "#B4FF39";

    private int points;
    private int wins;
    private int gamesPlayed;

    /**
     * Wardrobe coins. New accounts start with the starter grant already
     * claimed; rows that predate Phase 4 get coins=0 / claimed=false from
     * the column defaults and claim the same grant lazily on first
     * profile/shop/match access (see claimStarterGrant).
     */
    @Column(columnDefinition = "integer default 0")
    private int coins = 200;

    @Column(columnDefinition = "boolean default false")
    private boolean starterGrantClaimed = true;

    /** Avatar config JSON (one catalogue item id per category); null = legacy. */
    @Column(length = 1000)
    private String avatarConfig;

    protected User() {}

    public User(String username, String passwordHash, String displayName) {
        this.username = username;
        this.passwordHash = passwordHash;
        this.displayName = displayName;
    }

    public Long getId() { return id; }
    public String getUsername() { return username; }
    public String getPasswordHash() { return passwordHash; }
    public String getDisplayName() { return displayName; }
    public void setDisplayName(String displayName) { this.displayName = displayName; }
    public String getBio() { return bio; }
    public void setBio(String bio) { this.bio = bio; }
    public String getAvatarColor() { return avatarColor; }
    public void setAvatarColor(String avatarColor) { this.avatarColor = avatarColor; }
    public int getPoints() { return points; }
    public int getWins() { return wins; }
    public int getGamesPlayed() { return gamesPlayed; }
    public int getCoins() { return coins; }
    public boolean isStarterGrantClaimed() { return starterGrantClaimed; }
    public String getAvatarConfig() { return avatarConfig; }
    public void setAvatarConfig(String avatarConfig) { this.avatarConfig = avatarConfig; }

    public void addCoins(int amount) { this.coins += amount; }

    /** Deducts if affordable; returns false (no change) otherwise. */
    public boolean spendCoins(int amount) {
        if (amount < 0 || coins < amount) return false;
        coins -= amount;
        return true;
    }

    /** One-time starter grant; idempotent. Returns true if it paid out. */
    public boolean claimStarterGrant(int amount) {
        if (starterGrantClaimed) return false;
        starterGrantClaimed = true;
        coins += amount;
        return true;
    }

    public void recordMatch(boolean won, int pointsEarned) {
        this.gamesPlayed++;
        if (won) this.wins++;
        this.points += pointsEarned;
    }
}
