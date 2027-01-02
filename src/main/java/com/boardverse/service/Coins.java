package com.boardverse.service;

/**
 * The coin economy, in one place. Coins are earned by playing matches
 * (SocialService.recordMatchResult) and spent in the wardrobe shop
 * (WardrobeService). No real money, no other faucet or sink.
 *
 * Rules:
 *   win (incl. each joint winner) .... +50
 *   draw (every human) ............... +25
 *   played, did not win .............. +10
 *   starter grant (once per account).. +200
 * Bots never earn. Points (leaderboard) are a separate currency and
 * keep their existing +100/+10 rules.
 */
public final class Coins {
    private Coins() {}

    public static final int WIN = 50;
    public static final int DRAW = 25;
    public static final int PLAY = 10;
    public static final int STARTER_GRANT = 200;
}
