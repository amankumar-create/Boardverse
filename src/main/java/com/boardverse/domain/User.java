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

    public void recordMatch(boolean won, int pointsEarned) {
        this.gamesPlayed++;
        if (won) this.wins++;
        this.points += pointsEarned;
    }
}
