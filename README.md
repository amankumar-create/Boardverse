# 🎲 BoardVerse

A 2D board-games platform with a social network — **Java Spring Boot monolith backend**
(WebSockets + REST + JPA) and a **Flutter frontend** (one Dart codebase for Android, iOS and Web).
The Flutter web build is served by the Spring Boot app itself, so the whole product is
one process, one port, one Docker image — deployable free.

**Games:** Ludo (2–4P, captures, safe squares, extra rolls) • Snakes & Ladders (2–4P) •
Connect Four (2P) • Tic-Tac-Toe (2P, the plugin example) • Chess (2P, full rules) •
Punchline (3–8P party game) • Uno (2–4P card game, private hands) •
Reversi (2P, outflank-and-flip with automatic passes) •
Dots and Boxes (2–4P, claim edges, complete boxes, move again) •
Battleship (2P, secret fleets, drag placement, hunt/target bot) — each vs Bot or with friends in
rooms (join by code). **Social:** accounts, profiles, friends with online presence, feed with
likes/comments, auto match-result posts, leaderboard, in-room chat.

The headline design goal: **plugging in a new game takes ~15 minutes and touches 2 files**
(one Java class + one Dart renderer). The engine, rooms, WebSocket, lobby, feed and
leaderboard never change. See [Add a new game](#add-a-new-game-in-15-minutes).

---

## Architecture

```
┌──────────────────────────── Flutter app (app/) ────────────────────────────┐
│  Android ──┐                                                                │
│  iOS ──────┼─► REST (http) ──────────────┐                                  │
│  Web ──────┘   WebSocket (web_socket_    │   Screens: Auth · Lobby · Room  │
│                channel) ──────────────┐  │   Feed · Friends · Ranks ·      │
│                Provider state         │  │   Profile                       │
│                games/renderers.dart ──┘  │   (renderer map by game id)     │
└──────────────────────────────────────────┼──┼───────────────────────────────┘
                                           │  │
┌──────────────────── Spring Boot monolith (one jar, one port) ──────────────┐
│  Static resources  ◄── Flutter web build (build/web copied in)              │
│  REST  /api/**     ── auth · games catalogue · feed · friends · ranks       │
│  WS    /ws         ── presence · lobby · rooms · moves · chat · feed push   │
│                                                                             │
│  RoomService (server-authoritative engine, in-memory rooms, bot turns)      │
│        │  validates every move through the plugin                           │
│  GameRegistry ── auto-discovers every GamePlugin bean (Spring DI)           │
│        ├── ConnectFourPlugin   ├── SnakesAndLaddersPlugin                   │
│        ├── LudoPlugin          └── TicTacToePlugin   ◄── your new game here │
│                                                                             │
│  SocialService ── feed/likes/comments/friends/leaderboard/match rewards     │
│  AuthService ──── BCrypt + hand-rolled HMAC JWT                             │
│  JPA ──────────── H2 file DB (default)  or  Postgres via DATABASE_URL       │
└─────────────────────────────────────────────────────────────────────────────┘
```

Key decisions:

- **Server-authoritative:** clients send move *intents*; the plugin validates against
  server state and broadcasts the new state. Cheating by editing the client does nothing.
- **Game state is JSON-shaped maps** (`Map<String,Object>`), so the engine broadcasts it
  verbatim and renderers just read fields. No per-game DTOs, no codegen.
- **Raw JSON WebSocket protocol** (no STOMP): tiny client, works identically on
  Android/iOS/Web via `web_socket_channel`.
- **Rooms/presence in memory** (single node). Fine for free tiers and thousands of
  concurrent rooms; the scale-out path is Redis pub/sub + sticky sessions (see Next steps).

---

## Run it locally

Prerequisites: **JDK 21 + Maven** and **Flutter SDK (stable)**.
On Ubuntu: `sudo apt-get install openjdk-21-jdk-headless maven`, and install Flutter from
<https://docs.flutter.dev/get-started/install>.

### Backend only (API + placeholder page)

```bash
cd boardverse
mvn spring-boot:run
# → http://localhost:8080   (API at /api/games, WebSocket at /ws)
```

Zero setup: an H2 file database is created in `./data/` and demo users are seeded.
Delete `./data/` to reset.

### Full app in the browser (monolith serving Flutter web)

```bash
cd boardverse
./build-web.sh          # flutter build web + copy into backend static resources
mvn spring-boot:run
# → http://localhost:8080   (the real app)
```

### Flutter app in dev mode (hot reload)

```bash
# terminal 1: backend
mvn spring-boot:run

# terminal 2: frontend — pick your target
cd app
flutter run -d chrome                                   # web (talks to localhost:8080)
flutter run                                             # Android emulator (uses 10.0.2.2:8080)
flutter run --dart-define=API_BASE=http://192.168.1.10:8080   # physical phone on your LAN
```

API base URL resolution (`app/lib/api.dart`): `--dart-define=API_BASE=…` wins;
on web it defaults to the page's own origin (so the monolith deployment needs zero config,
and `https://` automatically becomes `wss://` for the socket);
on mobile it defaults to the Android-emulator host alias `10.0.2.2:8080`.

### Demo accounts

| Username | Password   | Notes                              |
|----------|------------|------------------------------------|
| `aman`   | `demo1234` | friends with priya, request from rohan |
| `priya`  | `demo1234` |                                    |
| `rohan`  | `demo1234` |                                    |

### Tests

```bash
mvn test          # game rules: win detection, illegal moves, ludo capture/safe squares,
                  # bot legality, plugin registry discovery
cd app && flutter analyze
```

---

## Deploy for free (playable + shareable link)

The repo ships a multi-stage `Dockerfile` (Flutter web → Spring jar → slim JRE,
heap tuned for 512 MB: `-Xmx320m`, SerialGC) listening on `$PORT` (default 8080).

### Option A — Render (free) + Neon Postgres (free) ⭐ easiest

1. Push this repo to GitHub.
2. Create a free Postgres at [neon.tech](https://neon.tech) and copy its connection
   string (`postgres://user:pass@host/db?sslmode=require`).
3. On [render.com](https://render.com): **New → Blueprint**, pick the repo
   (`render.yaml` is detected automatically).
4. In the service's **Environment** tab set `DATABASE_URL` to the Neon string.
   `BOARDVERSE_JWT_SECRET` is generated for you.
5. Deploy. You get `https://boardverse-xxxx.onrender.com` — share it; friends
   register and join your room by code. WebSockets work out of the box (`wss://`).

Caveats of free tiers: the service **sleeps after ~15 min idle** and takes ~1 min to
wake on the next visit (first load feels slow, then it's fine). In-memory rooms reset
on sleep/restart — accounts, feed and leaderboard persist in Neon. Don't use the
default H2 file DB on Render: its disk is ephemeral.

### Option B — Oracle Cloud Always Free ARM VM (always-on)

Oracle's Always Free tier gives an ARM VM with **2 OCPU / 12 GB RAM** — no sleeping,
plenty for this app plus Postgres.

```bash
# on the VM (Ubuntu ARM), after installing Docker:
git clone <your-repo> boardverse && cd boardverse
docker compose up -d --build        # app + Postgres, http://<vm-ip>:8080
```

For a real domain + HTTPS/WSS, put **Caddy** in front (automatic Let's Encrypt,
WebSocket upgrade handled transparently):

```
# /etc/caddy/Caddyfile
boardverse.example.com {
    reverse_proxy localhost:8080
}
```

Point DNS at the VM, open ports 80/443 in the Oracle security list + `ufw`, and the
Flutter web app will use `https://`/`wss://` automatically (same-origin default).
For the mobile apps, build with `--dart-define=API_BASE=https://boardverse.example.com`.

### Option C — anywhere Docker runs

```bash
docker build -t boardverse .
docker run -p 8080:8080 -e DATABASE_URL=postgres://… -e BOARDVERSE_JWT_SECRET=… boardverse
# or local stack with Postgres:
docker compose up --build
```

Environment variables: `PORT` (default 8080), `DATABASE_URL`
(`postgres://…`, Neon/Render/Railway format; alternatively
`SPRING_DATASOURCE_URL/USERNAME/PASSWORD`), `BOARDVERSE_JWT_SECRET` (set a long
random string in production).

---

## Add a new game in ~15 minutes

### 1. Backend — one Java class

Copy `TicTacToePlugin.java` (the reference example) to
`src/main/java/com/boardverse/game/impl/YourGamePlugin.java`, annotate `@Component`,
implement `GamePlugin`:

```java
@Component
public class YourGamePlugin implements GamePlugin {
    public String id() { return "your-game"; }        // kebab-case, unique
    public String name() { return "Your Game"; }
    public String description() { return "…"; }
    public String icon() { return "🎯"; }
    public int minPlayers() { return 2; }
    public int maxPlayers() { return 4; }

    public Map<String,Object> initialState(List<String> playerIds) {
        var state = StateUtil.baseState(playerIds);   // players/turn/finished/winner
        state.put("board", /* your fields */);
        return state;
    }

    public void applyMove(Map<String,Object> state, String playerId,
                          Map<String,Object> move) {
        StateUtil.requireTurn(state, playerId);        // throws if not their turn
        // validate the move; throw IllegalMoveException to reject (state untouched)
        // mutate state; StateUtil.advanceTurn(state) or keep turn for extra moves
        // on game end: StateUtil.finish(state, winnerId, "event text")
    }

    public Map<String,Object> botMove(Map<String,Object> state, String playerId) {
        return Map.of(/* a legal move, same shape clients send */);
    }
}
```

That's it server-side. Spring injects it into `GameRegistry`; it appears in
`GET /api/games`, the lobby, rooms, bot matches, leaderboard and feed automatically.

State conventions the engine relies on: `players` (ids in seat order), `turn` (index),
`finished` (bool), `winner` (id or null), `lastEvent` (human-readable string shown in UI).

### 2. Frontend — one Dart renderer

Add a function to `app/lib/games/renderers.dart` and register it in the map:

```dart
Widget yourGameRenderer(BuildContext context, Room room, String myUserId,
    void Function(Map<String, dynamic> move) sendMove) {
  final state = room.state!;
  final myTurn = room.isMyTurn(myUserId);
  return /* your board widget; call sendMove({...}) on tap */;
}

final Map<String, GameRenderer> gameRenderers = {
  // …existing games…
  'your-game': yourGameRenderer,   // ← the only registration line
};
```

### Optimistic rendering — standing rule for every game

Never make the player wait on a websocket round trip to see their own move:

- **Deterministic move** (placement, card play, submit, vote): apply it
  locally the instant they tap. Add a case in
  `app/lib/games/optimistic.dart` (`applyOptimisticMove`); AppState renders
  it immediately, the server broadcast confirms/supersedes it, and an
  `ERROR` rolls back to the last confirmed state. Predict the exact next
  turn when the rules allow (Uno skip/reverse); otherwise lock input.
- **Server-random outcome** (dice roll, card draw): start the animation
  instantly on tap and reveal the server's result when it lands — dice
  tumble ~1.5s and settle on the server number (`games/dice.dart`), a
  drawn card flies as a card back and flips in on confirm. Never show a
  guessed outcome, never sit idle waiting for the reply.
- **Opponent/bot moves** animate on broadcast, with token/card movement
  sequenced after any dice/card animation, not before it.

A new game that does neither needs a deliberate reason.

### Sound — synced to animation, standing rule

One `AudioManager` (`app/lib/audio/`), semantic events, synthesized
sounds (Web Audio oscillators + filtered noise, no asset files; native
builds are silent behind the same interface for now). Mute toggle in
the profile tab, persisted, on by default.

**Sounds and animations must never be out of sync.** A sound is fired
by the same code that starts its animation — never by a separate timer
or by guessing from state changes:

- Own optimistic action: sound on tap, the frame the animation starts.
- Opponent/bot action: sound when their animation starts on broadcast,
  including queued animations (each Uno penalty card sounds at its own
  flight start; dice land sounds at settle; Ludo step clicks follow the
  slide's progress).
- Turn/win/lose sounds queue behind running animations
  (`beginAnimation`/`endAnimation` + `playAfterAnimations`) so they land
  with the settled board, not mid-flight.
- Dedupe keys (moveSeq/state identity) suppress optimistic-vs-confirm
  replays; reconnect/state recovery never replays historical sounds.
- Audio failure is always a silent no-op; it never blocks gameplay.

### 3. Test it

Add a unit test next to `GamePluginTest` (win detection + one illegal move),
run `mvn test`, then `./build-web.sh && mvn spring-boot:run` and play it vs the bot.

---

## WebSocket protocol

Connect: `ws://host/ws?token=<JWT>` (token from `/api/auth/login|register`).

Client → server:

```jsonc
{"type":"CREATE_ROOM","gameId":"ludo","vsBot":true}
{"type":"JOIN_ROOM","code":"K7PX2A"}
{"type":"START_GAME","code":"K7PX2A"}
{"type":"MOVE","code":"K7PX2A","move":{"action":"roll"}}   // move shape is per-game
{"type":"CHAT","code":"K7PX2A","text":"gg"}
{"type":"LEAVE_ROOM","code":"K7PX2A"}
{"type":"REMATCH","code":"K7PX2A","action":"request"}  // request|accept|decline, finished 2P rooms
{"type":"PING"}
```

Server → client: `WELCOME {user, online}`, `PRESENCE {online}`, `LOBBY {rooms}`,
`ROOM_UPDATE {room}` (full authoritative state after every change),
`CHAT {code, from, text}`, `FEED_POST {post}`, `ERROR {message}`, `PONG`.

REST: `POST /api/auth/register|login`, `GET|PUT /api/me`, `PUT /api/me/avatar`,
`GET /api/wardrobe`, `POST /api/wardrobe/buy`, `GET /api/games`,
`GET /api/rooms`, `GET|POST /api/feed`, `POST /api/feed/{id}/like`,
`GET|POST /api/feed/{id}/comments`, `GET /api/friends`,
`POST /api/friends/request`, `POST /api/friends/{id}/accept`,
`GET /api/users/search?q=`, `GET /api/leaderboard`.
Auth: `Authorization: Bearer <JWT>` (BCrypt passwords, 7-day HMAC JWT).

Scoring: win = **+100 pts**, playing = **+10 pts**; result auto-posts to the feed.

---

## Avatars, wardrobe & coins 🎨🪙

Every player has a **code-drawn vector avatar** (Flutter `CustomPainter`, no
image assets) built from one catalogue item per category: skin tone, hair
style + colour, eyes, mouth, outfit + colour, accessory (glasses, cap,
headphones, crown…) and backdrop. Build yours from **Profile → 🎨 Avatar**
(live preview, category tabs, tap a locked item to try it on and buy it);
the look renders everywhere the old initial disc did — friends, room seats
and chips, leaderboard, DMs, profile sheets, game-end overlay. Bots keep
the initial fallback.

**Coins** are the wardrobe currency (no real money). Exact economy
(`service/Coins.java`):

| Event | Coins |
|---|---|
| Win a match (each joint winner) | **+50 🪙** |
| Draw (every human) | **+25 🪙** |
| Played, didn't win (incl. bot won) | **+10 🪙** |
| Starter grant, once per account | **+200 🪙** |

Points (leaderboard) are separate and unchanged (+100/+10). Bots earn
nothing. The **shop** (Profile → 🛍️) previews any item on your avatar
before buying; balance shows as a 🪙 pill in profile, builder and shop,
and refreshes after a match.

**Server-authoritative:** the catalogue and prices live only in
`service/AvatarCatalogue.java` (72 items: 41 free — skin tones always
free — and 31 premium at 60–300 🪙). `GET /api/wardrobe` serves items +
owned ids + balance; `POST /api/wardrobe/buy` checks balance/ownership
inside a lock + transaction (double-buys return `alreadyOwned`, never
double-charge; the `owned_items` unique constraint backs this up);
`PUT /api/me/avatar` validates every equipped item against owned+free
and rejects unowned premium items, unknown keys and wrong-category ids.
The config is stored as JSON on the user row and rides along in every
user/seat payload (no extra queries); seat avatars are a snapshot taken
at join/rejoin.

**Migration:** new accounts start with the 200 🪙 grant and a default
look. Existing accounts get the default look derived from their legacy
avatar colour (backdrop = that colour, outfit = a contrasting candy)
and claim the same 200 🪙 lazily on first profile/shop/match access —
idempotent via a `starterGrantClaimed` flag. New columns/tables are
created by Hibernate `ddl-auto=update` (Neon included); no manual SQL.

---

## Project structure

```
boardverse/
├── Dockerfile / render.yaml / docker-compose.yml   # free deployment
├── build-web.sh                                    # Flutter web → backend static
├── pom.xml
├── src/main/java/com/boardverse/
│   ├── game/            GamePlugin SPI · GameRegistry · StateUtil
│   │   └── impl/        ConnectFour · SnakesAndLadders · Ludo · TicTacToe
│   ├── service/         RoomService (engine) · SocialService · AuthService
│   │                    AvatarCatalogue · WardrobeService · Coins
│   ├── ws/              WebSocket handler + presence
│   ├── web/             REST controller
│   ├── domain/ repo/    JPA entities + Spring Data repositories
│   └── config/          WebSocket, DATABASE_URL, demo seed data
├── src/main/resources/  application.properties (+ postgres profile), static/
├── src/test/            game-rule unit tests
└── app/                 Flutter app (Android · iOS · Web)
    └── lib/
        ├── main.dart  app_state.dart (Provider)  api.dart  models.dart  theme.dart
        ├── screens/   auth · lobby · room · feed · friends/ranks/profile
        └── games/renderers.dart   ← renderer registry (mirror of backend SPI)
```

## Known simplifications / next steps

- **Ludo:** no three-consecutive-sixes forfeit, no blockades, first place ends the game
  (no 2nd/3rd ranking). Track is rendered as a 52-square strip + seat panels rather
  than a cross-shaped board.
- **Rooms/presence are in-memory, single node.** Scale-out: Redis pub/sub for
  cross-node broadcasts + sticky sessions, or move room state to Redis.
- **Auth** is a compact hand-rolled JWT (no refresh tokens / revocation). For a public
  launch, add rate limiting on `/api/auth/*` and consider Spring Security.
- **No matchmaking queue / tournaments / spectating yet** — rooms are create/join-by-code
  or vs-bot. The engine already supports adding a queue service beside `RoomService`.
- **Disconnects:** seats persist mid-game so players can rejoin; there's no turn timer
  or auto-forfeit yet.
- Push notifications, avatar image uploads (vector builder shipped — see above), and iOS/Android store builds
  (`flutter build apk` / Xcode archive) are straightforward follow-ups.
