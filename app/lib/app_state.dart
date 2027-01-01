import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
import 'games/optimistic.dart';
import 'models.dart';

/// Single ChangeNotifier holding session, realtime connection and screen data.
/// REST for CRUD, WebSocket for rooms/moves/chat/presence/feed pushes.
class AppState extends ChangeNotifier {
  final Api api = Api();

  User? me;
  bool get loggedIn => me != null;

  List<GameInfo> games = [];
  List<Room> openRooms = [];
  Set<String> online = {};
  bool wsConnected = false;

  Room? currentRoom;
  final List<ChatMessage> chat = [];

  List<Post> feed = [];
  Map<String, dynamic> friendsData = {};
  List<User> leaderboard = [];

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
    final data = await api.post(
        '/api/auth/login', {'username': username, 'password': password});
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
    _connectWs();
    refreshLobby();
    refreshFeed();
    notifyListeners();
  }

  void logout() {
    _wantConnection = false;
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    _sub?.cancel();
    _channel?.sink.close();
    _channel = null;
    api.token = null;
    me = null;
    currentRoom = null;
    _enteringRoom = false;
    _pendingRoomAction = null;
    _pendingChat.clear();
    _confirmedState = null;
    _optimisticRoomCode = null;
    _confirmedState = null;
    _optimisticRoomCode = null;
    chat.clear();
    wsConnected = false;
    notifyListeners();
  }

  // ---------- websocket ----------
  void _connectWs() {
    if (!_wantConnection || api.token == null) return;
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
        // Keepalive so proxies/Render don't idle-kill the socket.
        _pingTimer?.cancel();
        _pingTimer = Timer.periodic(const Duration(seconds: 25),
            (_) => _send({'type': 'PING'}));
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
          if (currentRoom?.code != room.code) chat.clear();
          currentRoom = room;
          _enteringRoom = false;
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
              at: at));
        }
        break;
      case 'FEED_POST':
        final post =
            Post.fromJson(Map<String, dynamic>.from(msg['post'] as Map));
        feed.removeWhere((p) => p.id == post.id);
        feed.insert(0, post);
        break;
      case 'ERROR':
        lastError = msg['message'] as String?;
        _enteringRoom = false;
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

  String? consumeError() {
    final e = lastError;
    lastError = null;
    return e;
  }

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

  void createRoom(String gameId, {required bool vsBot, int roomSize = 0}) {
    chat.clear();
    _pendingChat.clear();
    _enteringRoom = true;
    final action = {
      'type': 'CREATE_ROOM',
      'gameId': gameId,
      'vsBot': vsBot,
      'roomSize': roomSize,
    };
    if (!wsConnected || !_send(action)) _pendingRoomAction = action;
  }

  void joinRoom(String code) {
    chat.clear();
    _pendingChat.clear();
    _enteringRoom = true;
    final action = {'type': 'JOIN_ROOM', 'code': code.trim().toUpperCase()};
    if (!wsConnected || !_send(action)) _pendingRoomAction = action;
  }

  void startGame() {
    if (currentRoom != null) {
      _send({'type': 'START_GAME', 'code': currentRoom!.code});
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
        fromId: me!.id, avatarColor: me!.avatarColor, pending: true));
    if (!wsConnected ||
        !_send({'type': 'CHAT', 'code': currentRoom!.code, 'text': trimmed})) {
      _pendingChat.add(trimmed);
    }
    notifyListeners();
  }

  void leaveRoom() {
    if (currentRoom != null) {
      _send({'type': 'LEAVE_ROOM', 'code': currentRoom!.code});
    }
    currentRoom = null;
    _enteringRoom = false;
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
    online =
        ((friendsData['online'] as List?) ?? []).map((e) => '$e').toSet();
    notifyListeners();
  }

  Future<List<User>> searchUsers(String query) async {
    final data =
        await api.get('/api/users/search?q=${Uri.encodeComponent(query)}')
            as List;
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
    notifyListeners();
  }
}
