import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'audio/audio_manager.dart';
import 'games/optimistic.dart';
import 'models.dart';

/// Single ChangeNotifier holding session, realtime connection and screen data.
/// REST for CRUD, WebSocket for rooms/moves/chat/presence/feed pushes.
class AppState extends ChangeNotifier {
  AppState({
    bool lightTheme = false,
    Api? api,
    String? savedToken,
    this.enableRealtime = true,
  })  : _lightTheme = lightTheme,
        api = api ?? Api(),
        _savedToken = savedToken,
        restoringSession = savedToken != null;

  final Api api;

  /// False only in tests, where opening a real socket would leak timers.
  final bool enableRealtime;

  // ---------- theme ----------
  static const _themePrefKey = 'boardverse_light_theme';
  bool _lightTheme;

  /// Whitish light base instead of the default black. Toggled from the
  /// profile tab, persisted locally so it survives reloads/restarts.
  bool get lightTheme => _lightTheme;

  /// Saved choice, read before runApp so there's no dark flash.
  static Future<bool> loadLightTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_themePrefKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  void setLightTheme(bool light) {
    if (_lightTheme == light) return;
    _lightTheme = light;
    notifyListeners();
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setBool(_themePrefKey, light))
        .catchError((_) => false);
  }

  // ---------- sound ----------
  /// Synthesized game sounds, on by default, muted from the profile
  /// tab next to the theme toggle. See AudioManager for the
  /// sound/animation sync rule.
  bool get soundEnabled => AudioManager.instance.enabled;

  void setSoundEnabled(bool enabled) {
    AudioManager.instance.setEnabled(enabled);
    if (enabled) {
      AudioManager.instance.play(AudioEvent.join);
    }
    notifyListeners();
  }

  User? me;
  bool get loggedIn => me != null;

  // ---------- persisted session ----------
  static const _tokenPrefKey = 'boardverse_token';
  static const _userPrefKey = 'boardverse_user';
  final String? _savedToken;

  /// True while a saved token is being validated on app start; the root
  /// shows a splash instead of flashing the auth screen.
  bool restoringSession;

  /// Saved JWT, read before runApp (with the theme) so a returning user
  /// goes straight to the splash -> shell path, never the login form.
  static Future<String?> loadSavedToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString(_tokenPrefKey);
      return (token == null || token.isEmpty) ? null : token;
    } catch (_) {
      return null;
    }
  }

  void _persistSession() {
    final token = api.token;
    final user = me;
    if (token == null || user == null) return;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setString(_tokenPrefKey, token);
      prefs.setString(_userPrefKey, jsonEncode(user.toJson()));
    }).catchError((_) {});
  }

  Future<void> _clearPersistedSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_tokenPrefKey);
      await prefs.remove(_userPrefKey);
    } catch (_) {}
  }

  /// Validate the saved token against GET /api/me. A 401/403 means it
  /// expired or was revoked: clear it and fall through to auth. A
  /// network failure (server waking from sleep) is not proof the token
  /// is bad, so restore from the cached user and let the websocket
  /// reconnect loop sort itself out.
  Future<void> restoreSession() async {
    final token = _savedToken ?? await loadSavedToken();
    if (token == null) {
      restoringSession = false;
      notifyListeners();
      return;
    }
    restoringSession = true;
    notifyListeners();
    api.token = token;
    try {
      final data = await api.get('/api/me');
      me = User.fromJson(Map<String, dynamic>.from(data as Map));
      _persistSession(); // refresh cached profile
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        api.token = null;
        me = null;
        await _clearPersistedSession();
        restoringSession = false;
        notifyListeners();
        return;
      }
      await _restoreCachedUser();
    } catch (_) {
      await _restoreCachedUser();
    }
    if (me == null) {
      // No cached user to fall back on: treat as logged out.
      api.token = null;
      await _clearPersistedSession();
      restoringSession = false;
      notifyListeners();
      return;
    }
    _wantConnection = true;
    _reconnectAttempts = 0;
    _connectWs();
    refreshLobby().catchError((_) {});
    restoringSession = false;
    notifyListeners();
  }

  Future<void> _restoreCachedUser() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_userPrefKey);
      if (raw != null) {
        me = User.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      }
    } catch (_) {}
  }

  List<GameInfo> games = [];
  List<Room> openRooms = [];
  Set<String> online = {};
  bool wsConnected = false;

  Room? currentRoom;
  final List<ChatMessage> chat = [];

  List<Post> feed = [];
  Map<String, dynamic> friendsData = {};
  List<User> leaderboard = [];

  // Personal (DM) chat: conversations keyed by the other user's id,
  // unread counts per sender, and which conversation is on screen.
  final Map<String, List<DirectMessage>> dmConversations = {};
  Map<String, int> dmUnread = {};
  String? openDmUserId;
  int _dmTagSeq = 0;
  int get dmUnreadTotal => dmUnread.values.fold(0, (a, b) => a + b);

  String? lastError;
  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _reconnectTimer;
  Timer? _pingTimer;
  int _reconnectAttempts = 0;
  bool _wantConnection = false;
  // True between tapping create/join and the ROOM_UPDATE that enters us:
  // lets us adopt a room whose code differs from the previous currentRoom.
  bool _enteringRoom = false;
  bool get enteringRoom => _enteringRoom;
  // 'join' or 'create': where to land if entering fails.
  String _enteringKind = 'join';
  Timer? _enteringTimer;

  /// Bumped every time entering a room fails (server ERROR or timeout).
  /// The shell watches this to leave the "Entering room…" screen and
  /// return to the Rooms tab (join) or Play tab (create); without it a
  /// bad code left the spinner up forever.
  int roomEntryFailureSeq = 0;
  bool lastEntryFailureWasJoin = true;

  void _beginEntering(String kind) {
    _enteringRoom = true;
    _enteringKind = kind;
    _enteringTimer?.cancel();
    // Safety net: if neither ROOM_UPDATE nor ERROR arrives (dead
    // socket, lost message), don't spin forever.
    _enteringTimer = Timer(const Duration(seconds: 8), () {
      if (!_enteringRoom) return;
      _failEntering("Couldn't enter room 🚪");
    });
  }

  void _endEntering() {
    _enteringRoom = false;
    _enteringTimer?.cancel();
    _enteringTimer = null;
  }

  void _failEntering(String message) {
    _endEntering();
    _pendingRoomAction = null;
    lastError = message;
    lastEntryFailureWasJoin = _enteringKind == 'join';
    roomEntryFailureSeq++;
    notifyListeners();
  }

  /// Playful, minimal versions of the server's entry errors.
  static String _friendlyEntryError(String? message) {
    final m = message ?? '';
    if (m.startsWith('Room not found')) return 'Room not found 🚪';
    if (m == 'Room is full') return 'Room is full 🚪';
    if (m == 'Game already started') return 'Game already started 🚪';
    return m.isEmpty ? "Couldn't enter room 🚪" : m;
  }

  // Create/join tapped while the socket was down; sent on next WELCOME.
  Map<String, dynamic>? _pendingRoomAction;
  // Chat texts queued while offline, flushed after rejoining on reconnect.
  final List<String> _pendingChat = [];
  // Last server-confirmed game state while an optimistic move is on
  // screen; restored if the server rejects the move with ERROR.
  Json? _confirmedState;
  String? _optimisticRoomCode;

  // ---------- auth ----------
  Future<void> login(String username, String password) async {
    final data = await api
        .post('/api/auth/login', {'username': username, 'password': password});
    _onAuth(data);
  }

  Future<void> register(
      String username, String password, String displayName) async {
    final data = await api.post('/api/auth/register', {
      'username': username,
      'password': password,
      'displayName': displayName,
    });
    _onAuth(data);
  }

  void _onAuth(dynamic data) {
    api.token = data['token'] as String;
    me = User.fromJson(Map<String, dynamic>.from(data['user'] as Map));
    _wantConnection = true;
    _reconnectAttempts = 0;
    _persistSession();
    _connectWs();
    refreshLobby().catchError((_) {});
    // Feed tab removed (Rooms took its place); feed plumbing below stays
    // dormant server- and client-side for a possible return.
    notifyListeners();
  }

  void logout() {
    AudioManager.instance.resetAnimations();
    _wantConnection = false;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
    api.token = null;
    me = null;
    currentRoom = null;
    _endEntering();
    _pendingRoomAction = null;
    _pendingChat.clear();
    _confirmedState = null;
    _optimisticRoomCode = null;
    _clearPersistedSession();
    chat.clear();
    dmConversations.clear();
    dmUnread = {};
    openDmUserId = null;
    wardrobeItems = [];
    ownedItemIds = {};
    wardrobeLoaded = false;
    wsConnected = false;
    notifyListeners();
  }

  // ---------- websocket ----------
  void _connectWs() {
    if (!enableRealtime || !_wantConnection || api.token == null) return;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = WebSocketChannel.connect(
        Uri.parse('$wsUrl?token=${Uri.encodeComponent(api.token!)}'));
    _sub = _channel!.stream.listen(
      (raw) => _onWsMessage(jsonDecode(raw as String) as Map<String, dynamic>),
      onDone: _onWsDropped,
      onError: (_) => _onWsDropped(),
    );
  }

  /// Socket died (Render sleep/restart, mobile browser backgrounding, ...).
  /// Keep retrying with backoff while logged in instead of going dark.
  void _onWsDropped() {
    wsConnected = false;
    // Chat sent into a dying socket may never have arrived: requeue any
    // still-pending own messages so they flush after reconnect.
    for (final m in chat) {
      if (m.pending && m.fromId == me?.id && !_pendingChat.contains(m.text)) {
        _pendingChat.add(m.text);
      }
    }
    _pingTimer?.cancel();
    notifyListeners();
    if (!_wantConnection || me == null) return;
    if (_reconnectTimer?.isActive ?? false) return;
    final delaySeconds = _reconnectAttempts >= 5
        ? 30
        : 1 << _reconnectAttempts; // 1, 2, 4, 8, 16, then 30s
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), _connectWs);
  }

  bool _send(Map<String, dynamic> message) {
    if (_channel == null) return false;
    try {
      _channel!.sink.add(jsonEncode(message));
      return true;
    } catch (_) {
      return false;
    }
  }

  void _onWsMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'WELCOME':
        wsConnected = true;
        _reconnectAttempts = 0;
        online = ((msg['online'] as List?) ?? []).map((e) => '$e').toSet();
        if (msg['dmUnread'] is Map) {
          dmUnread = (msg['dmUnread'] as Map)
              .map((k, v) => MapEntry('$k', (v as num).toInt()));
        }
        // Reconnect: refetch the open conversation (dedupe by id) and
        // flush any DMs queued while offline.
        if (openDmUserId != null) {
          loadDm(openDmUserId!).catchError((_) => <DirectMessage>[]);
        }
        for (final entry in dmConversations.entries) {
          for (final m in entry.value.where((m) => m.pending)) {
            _send({
              'type': 'DM_SEND',
              'toUserId': entry.key,
              'text': m.text,
              'clientTag': m.clientTag,
            });
          }
        }
        // Keepalive so proxies/Render don't idle-kill the socket.
        _pingTimer?.cancel();
        _pingTimer = Timer.periodic(
            const Duration(seconds: 25), (_) => _send({'type': 'PING'}));
        // Resume where we left off: rejoin our room (server rejoin is
        // idempotent for an existing seat), or run the create/join that
        // was tapped while offline, then flush queued chat.
        if (_pendingRoomAction != null) {
          _send(_pendingRoomAction!);
          _pendingRoomAction = null;
        } else if (currentRoom != null) {
          _send({'type': 'JOIN_ROOM', 'code': currentRoom!.code});
        }
        if (currentRoom != null && _pendingChat.isNotEmpty) {
          for (final text in _pendingChat) {
            _send({'type': 'CHAT', 'code': currentRoom!.code, 'text': text});
          }
          _pendingChat.clear();
        }
        break;
      case 'PRESENCE':
        online = ((msg['online'] as List?) ?? []).map((e) => '$e').toSet();
        break;
      case 'LOBBY':
        openRooms = ((msg['rooms'] as List?) ?? [])
            .map((e) => Room.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        break;
      case 'ROOM_UPDATE':
        final room =
            Room.fromJson(Map<String, dynamic>.from(msg['room'] as Map));
        // Adopt updates for the room we're in, or the one we're entering
        // via create/join (its code differs from any previous room).
        if (_enteringRoom ||
            currentRoom == null ||
            currentRoom!.code == room.code) {
          final prev = currentRoom;
          final wasEntering = _enteringRoom;
          if (prev?.code != room.code) chat.clear();
          currentRoom = room;
          _endEntering();
          if (prev != null &&
              prev.code == room.code &&
              prev.isPlaying &&
              room.isFinished) {
            // Match rewards (points + coins) just landed server-side.
            refreshMe().catchError((_) {});
          }
          _roomSounds(prev, room, wasEntering: wasEntering);
          // Server state supersedes any optimistic move: confirmation,
          // bot reply and divergence all land here with no flicker back.
          _confirmedState = null;
          _optimisticRoomCode = null;
        }
        break;
      case 'CHAT':
        // Ignore chat for a room we already left.
        if (currentRoom != null && msg['code'] != currentRoom!.code) break;
        final from = Map<String, dynamic>.from(msg['from'] as Map);
        final text = msg['text'] as String;
        // Server echo of our optimistic message: mark it sent, don't dup.
        final pending = chat.indexWhere(
            (m) => m.pending && m.fromId == me?.id && m.text == text);
        final at = msg['at'] is num
            ? DateTime.fromMillisecondsSinceEpoch((msg['at'] as num).toInt())
            : null;
        if (pending >= 0) {
          chat[pending].pending = false;
          if (at != null) chat[pending].at = at;
        } else {
          chat.add(ChatMessage(from['displayName'] as String? ?? '?', text,
              fromId: '${from['id']}',
              avatarColor: from['avatarColor'] as String? ?? '#B4FF39',
              avatar: from['avatar'] == null
                  ? null
                  : AvatarConfig.fromJson(from['avatar']),
              at: at));
          if ('${from['id']}' != me?.id) {
            AudioManager.instance.play(AudioEvent.messagePop,
                dedupeKey:
                    'chat:${msg['code']}:${at?.millisecondsSinceEpoch}:$text');
          }
        }
        break;
      case 'FEED_POST':
        final post =
            Post.fromJson(Map<String, dynamic>.from(msg['post'] as Map));
        feed.removeWhere((p) => p.id == post.id);
        feed.insert(0, post);
        break;
      case 'DM_MESSAGE':
        final message = DirectMessage.fromJson(
            Map<String, dynamic>.from(msg['message'] as Map));
        final otherId =
            message.fromId == me?.id ? message.toId : message.fromId;
        final convo = dmConversations.putIfAbsent(otherId, () => []);
        final tag = msg['clientTag'] as String?;
        final pendingIdx = tag == null
            ? -1
            : convo.indexWhere((m) => m.pending && m.clientTag == tag);
        if (pendingIdx >= 0) {
          convo[pendingIdx] = message; // server echo confirms optimistic
        } else if (!convo.any((m) => m.id != null && m.id == message.id)) {
          convo.add(message);
        }
        if (message.fromId != me?.id) {
          AudioManager.instance.play(AudioEvent.messagePop,
              dedupeKey: 'dm:${message.id ?? message.at}');
          if (openDmUserId == otherId) {
            _send({'type': 'DM_READ', 'userId': otherId});
          } else {
            dmUnread[otherId] = (dmUnread[otherId] ?? 0) + 1;
          }
        }
        break;
      case 'ERROR':
        if (_enteringRoom) {
          // Join/create rejected (bad code, full, started, ...): exit
          // the entering screen instead of spinning forever.
          _failEntering(_friendlyEntryError(msg['message'] as String?));
        } else {
          lastError = msg['message'] as String?;
        }
        // Move rejected: roll the board back to the confirmed state.
        if (_optimisticRoomCode != null &&
            currentRoom?.code == _optimisticRoomCode) {
          currentRoom = currentRoom!.copyWithState(_confirmedState);
        }
        _confirmedState = null;
        _optimisticRoomCode = null;
        break;
    }
    notifyListeners();
  }

  /// Common room sounds on live transitions only. First adoption /
  /// reconnect state recovery (prev null or different room, not via a
  /// create/join tap) is silent — no historical sounds. Turn/win
  /// sounds queue behind running animations via the AudioManager
  /// registry so they land with the settled board, never mid-flight;
  /// dedupe keys make optimistic-vs-confirm and repeat broadcasts
  /// fire at most once.
  void _roomSounds(Room? prev, Room room, {required bool wasEntering}) {
    final audio = AudioManager.instance;
    final myId = me?.id;
    if (myId == null) return;
    if (wasEntering) {
      audio.play(AudioEvent.join, dedupeKey: 'join:${room.code}');
      return;
    }
    if (prev == null || prev.code != room.code) return;
    // Someone joined the waiting room.
    if (room.isWaiting && room.seats.length > prev.seats.length) {
      audio.play(AudioEvent.join,
          dedupeKey: 'seat:${room.code}:${room.seats.length}');
    }
    // Identity for this exact state, so repeat broadcasts dedupe but
    // a later rematch/turn with identical text still sounds.
    final stateId = jsonEncode(room.state).hashCode;
    // Game started (host pressed Start, or rematch accepted).
    if (prev.isWaiting && room.isPlaying) {
      audio.play(AudioEvent.phaseChange,
          dedupeKey: 'start:${room.code}:$stateId');
    }
    if (prev.isFinished && room.isPlaying) {
      audio.play(AudioEvent.join,
          dedupeKey: 'rematch-start:${room.code}:$stateId');
    }
    // Rematch requested by the opponent.
    if (room.rematchRequestedBy != null &&
        room.rematchRequestedBy != myId &&
        prev.rematchRequestedBy != room.rematchRequestedBy) {
      audio.play(AudioEvent.messagePop, dedupeKey: 'rematch-ask:${room.code}');
    }
    // Match finished: win/lose after the final animation settles.
    if (prev.isPlaying && room.isFinished) {
      final winners =
          ((room.state?['winners'] as List?) ?? []).map((e) => '$e');
      final event = (room.winnerId == myId || winners.contains(myId))
          ? AudioEvent.win
          : (room.winnerId == null && winners.isEmpty)
              ? AudioEvent.draw
              : AudioEvent.lose;
      audio.playAfterAnimations(event,
          dedupeKey: 'finish:${room.code}:$stateId');
      return;
    }
    // Turn came to me (not the opening turn of a fresh game — the
    // start sound covers that).
    if (room.isPlaying &&
        prev.isPlaying &&
        !prev.isMyTurn(myId) &&
        room.isMyTurn(myId)) {
      audio.playAfterAnimations(AudioEvent.yourTurn,
          dedupeKey: 'turn:${room.code}:$stateId');
    }
  }

  String? consumeError() {
    final e = lastError;
    lastError = null;
    return e;
  }

  @visibleForTesting
  void debugHandleWsMessage(Map<String, dynamic> msg) => _onWsMessage(msg);

  // ---------- lobby / rooms ----------
  Future<void> refreshLobby() async {
    final data = await api.get('/api/games') as List;
    games = data
        .map((e) => GameInfo.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final rooms = await api.get('/api/rooms') as List;
    openRooms = rooms
        .map((e) => Room.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  void createRoom(String gameId,
      {required bool vsBot, int roomSize = 0, int rounds = 0}) {
    chat.clear();
    _pendingChat.clear();
    _beginEntering('create');
    final action = {
      'type': 'CREATE_ROOM',
      'gameId': gameId,
      'vsBot': vsBot,
      'roomSize': roomSize,
      if (rounds > 0) 'rounds': rounds,
    };
    if (!wsConnected || !_send(action)) _pendingRoomAction = action;
  }

  void joinRoom(String code) {
    chat.clear();
    _pendingChat.clear();
    _beginEntering('join');
    final action = {'type': 'JOIN_ROOM', 'code': code.trim().toUpperCase()};
    if (!wsConnected || !_send(action)) _pendingRoomAction = action;
  }

  void startGame() {
    if (currentRoom != null) {
      _send({'type': 'START_GAME', 'code': currentRoom!.code});
    }
  }

  /// Rematch negotiation in a finished 2-player room. The server
  /// broadcasts the new state (pending prompt, declined, or the fresh
  /// game with seats swapped); vs a bot it restarts instantly.
  void rematch(String action) {
    if (currentRoom != null) {
      _send({'type': 'REMATCH', 'code': currentRoom!.code, 'action': action});
    }
  }

  void sendMove(Map<String, dynamic> move) {
    final room = currentRoom;
    if (room == null || me == null) return;
    if (!wsConnected) {
      // Moves are not queued like chat: the position may have moved on
      // by reconnect time. Surface it instead of dropping silently.
      lastError = 'Offline — move not sent, reconnecting…';
      notifyListeners();
      return;
    }
    // Render the move instantly; server ROOM_UPDATE confirms/supersedes,
    // ERROR rolls back to _confirmedState.
    final state = room.state;
    if (state != null && _optimisticRoomCode == null) {
      final optimistic =
          applyOptimisticMove(room.gameId, state, move, room.seatOf(me!.id));
      if (optimistic != null) {
        _confirmedState = state;
        _optimisticRoomCode = room.code;
        currentRoom = room.copyWithState(optimistic);
        notifyListeners();
      }
    }
    if (!_send({'type': 'MOVE', 'code': room.code, 'move': move})) {
      // Socket died under us: undo the optimistic render.
      if (_optimisticRoomCode == room.code) {
        currentRoom = room.copyWithState(_confirmedState);
        _confirmedState = null;
        _optimisticRoomCode = null;
      }
      lastError = 'Connection lost — move not sent';
      notifyListeners();
    }
  }

  void sendChat(String text) {
    final trimmed = text.trim();
    if (currentRoom == null || trimmed.isEmpty || me == null) return;
    // Optimistic echo so the message never silently vanishes; the server
    // echo flips `pending` off. While offline it queues for reconnect.
    chat.add(ChatMessage(me!.displayName, trimmed,
        fromId: me!.id,
        avatarColor: me!.avatarColor,
        avatar: me!.avatar,
        pending: true));
    if (!wsConnected ||
        !_send({'type': 'CHAT', 'code': currentRoom!.code, 'text': trimmed})) {
      _pendingChat.add(trimmed);
    }
    notifyListeners();
  }

  void leaveRoom() {
    AudioManager.instance.resetAnimations();
    if (currentRoom != null) {
      _send({'type': 'LEAVE_ROOM', 'code': currentRoom!.code});
    }
    currentRoom = null;
    _endEntering();
    _pendingRoomAction = null;
    _pendingChat.clear();
    _confirmedState = null;
    _optimisticRoomCode = null;
    chat.clear();
    notifyListeners();
  }

  // ---------- feed ----------
  Future<void> refreshFeed() async {
    final data = await api.get('/api/feed') as List;
    feed = data
        .map((e) => Post.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> createPost(String text) async {
    await api.post('/api/feed', {'text': text});
    // The FEED_POST websocket push inserts it; refresh as a fallback.
    await refreshFeed();
  }

  Future<void> toggleLike(Post post) async {
    final data = await api.post('/api/feed/${post.id}/like');
    post.likedByMe = data['liked'] == true;
    post.likes = (data['likes'] as num).toInt();
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> commentsOf(Post post) async {
    final data = await api.get('/api/feed/${post.id}/comments') as List;
    return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> addComment(Post post, String text) async {
    await api.post('/api/feed/${post.id}/comments', {'text': text});
    post.comments++;
    notifyListeners();
  }

  // ---------- friends / leaderboard / profile ----------
  Future<void> refreshFriends() async {
    friendsData = Map<String, dynamic>.from(await api.get('/api/friends'));
    online = ((friendsData['online'] as List?) ?? []).map((e) => '$e').toSet();
    if (friendsData['dmUnread'] is Map) {
      dmUnread = (friendsData['dmUnread'] as Map)
          .map((k, v) => MapEntry('$k', (v as num).toInt()));
    }
    notifyListeners();
  }

  Future<List<User>> searchUsers(String query) async {
    final data = await api
        .get('/api/users/search?q=${Uri.encodeComponent(query)}') as List;
    return data
        .map((e) => User.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> requestFriend(String username) async {
    await api.post('/api/friends/request', {'username': username});
    await refreshFriends();
  }

  Future<void> acceptFriend(int friendshipId) async {
    await api.post('/api/friends/$friendshipId/accept');
    await refreshFriends();
  }

  Future<void> refreshLeaderboard() async {
    final data = await api.get('/api/leaderboard') as List;
    leaderboard = data
        .map((e) => User.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    notifyListeners();
  }

  Future<void> updateProfile(
      String displayName, String bio, String avatarColor) async {
    final data = await api.put('/api/me', {
      'displayName': displayName,
      'bio': bio,
      'avatarColor': avatarColor,
    });
    me = User.fromJson(Map<String, dynamic>.from(data as Map));
    _persistSession();
    notifyListeners();
  }

  // ---------- avatar builder / wardrobe shop ----------
  List<WardrobeItem> wardrobeItems = [];
  Set<String> ownedItemIds = {};
  bool wardrobeLoaded = false;

  bool ownsItem(WardrobeItem item) =>
      item.free || ownedItemIds.contains(item.id);

  /// Catalogue + owned + balance from the server (prices are server-side).
  Future<void> refreshWardrobe() async {
    final data = Map<String, dynamic>.from(await api.get('/api/wardrobe'));
    wardrobeItems = ((data['items'] as List?) ?? [])
        .map((e) => WardrobeItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    ownedItemIds = ((data['owned'] as List?) ?? []).map((e) => '$e').toSet();
    wardrobeLoaded = true;
    _applyCoins(data['coins']);
    notifyListeners();
  }

  void _applyCoins(dynamic coins) {
    if (coins is num && me != null && me!.coins != coins.toInt()) {
      me = User.fromJson({...me!.toJson(), 'coins': coins.toInt()});
      _persistSession();
    }
  }

  /// Buy an item; server validates balance/ownership and returns the new
  /// balance + owned set. Throws ApiException with a friendly message.
  Future<void> buyItem(String itemId) async {
    final data = Map<String, dynamic>.from(
        await api.post('/api/wardrobe/buy', {'itemId': itemId}));
    ownedItemIds = ((data['owned'] as List?) ?? []).map((e) => '$e').toSet();
    _applyCoins(data['coins']);
    notifyListeners();
  }

  /// Save the equipped look; server rejects unowned premium items.
  Future<void> saveAvatar(AvatarConfig config) async {
    final data = await api.put('/api/me/avatar', {'avatar': config.toJson()});
    me = User.fromJson(Map<String, dynamic>.from(data as Map));
    _persistSession();
    notifyListeners();
  }

  /// Re-fetch own profile (balance/points after a match, starter grant).
  Future<void> refreshMe() async {
    final data = await api.get('/api/me');
    me = User.fromJson(Map<String, dynamic>.from(data as Map));
    _persistSession();
    notifyListeners();
  }

  // ---------- personal chat / profiles ----------
  /// Fetch history (server marks theirs read), merging with any optimistic
  /// messages still in flight. Returns the conversation.
  Future<List<DirectMessage>> loadDm(String userId) async {
    final data = await api.get('/api/dm/$userId') as List;
    final history = data
        .map((e) => DirectMessage.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final existing = dmConversations[userId] ?? [];
    final historyIds = history.map((m) => m.id).toSet();
    // Keep pending optimistic messages the server hasn't echoed yet, and
    // any live messages newer than the fetched page.
    final extras = existing.where(
        (m) => m.pending || (m.id != null && !historyIds.contains(m.id)));
    dmConversations[userId] = [...history, ...extras]
      ..sort((a, b) => a.at.compareTo(b.at));
    dmUnread.remove(userId);
    notifyListeners();
    return dmConversations[userId]!;
  }

  void sendDm(String userId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || me == null) return;
    final tag = 'dm-${me!.id}-${_dmTagSeq++}';
    dmConversations.putIfAbsent(userId, () => []).add(DirectMessage(
          fromId: me!.id,
          toId: userId,
          text: trimmed,
          pending: true,
          clientTag: tag,
        ));
    // If offline it stays pending and flushes on reconnect (see WELCOME).
    if (wsConnected) {
      _send({
        'type': 'DM_SEND',
        'toUserId': userId,
        'text': trimmed,
        'clientTag': tag,
      });
    }
    notifyListeners();
  }

  /// Mark a conversation read locally + server-side (badge clearing).
  void markDmRead(String userId) {
    if (dmUnread.remove(userId) != null) notifyListeners();
    if (wsConnected) _send({'type': 'DM_READ', 'userId': userId});
  }

  /// Fresh public profile + relationship: {user, friendStatus,
  /// friendshipId?, online}. friendStatus: SELF|FRIENDS|INCOMING|OUTGOING|NONE.
  Future<Map<String, dynamic>> fetchProfile(String userId) async {
    final data = await api.get('/api/users/$userId');
    return Map<String, dynamic>.from(data as Map);
  }
}
