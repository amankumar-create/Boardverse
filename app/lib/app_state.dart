import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';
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
    _connectWs();
    refreshLobby();
    refreshFeed();
    notifyListeners();
  }

  void logout() {
    _sub?.cancel();
    _channel?.sink.close();
    api.token = null;
    me = null;
    currentRoom = null;
    chat.clear();
    wsConnected = false;
    notifyListeners();
  }

  // ---------- websocket ----------
  void _connectWs() {
    _sub?.cancel();
    _channel?.sink.close();
    _channel = WebSocketChannel.connect(
        Uri.parse('$wsUrl?token=${Uri.encodeComponent(api.token!)}'));
    _sub = _channel!.stream.listen(
      (raw) => _onWsMessage(jsonDecode(raw as String) as Map<String, dynamic>),
      onDone: () {
        wsConnected = false;
        notifyListeners();
      },
      onError: (_) {
        wsConnected = false;
        notifyListeners();
      },
    );
  }

  void _send(Map<String, dynamic> message) {
    _channel?.sink.add(jsonEncode(message));
  }

  void _onWsMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'WELCOME':
        wsConnected = true;
        online = ((msg['online'] as List?) ?? []).map((e) => '$e').toSet();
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
        // Only adopt updates for the room we're in (or entering).
        if (currentRoom == null || currentRoom!.code == room.code) {
          if (currentRoom?.code != room.code) chat.clear();
          currentRoom = room;
        }
        break;
      case 'CHAT':
        final from = Map<String, dynamic>.from(msg['from'] as Map);
        chat.add(ChatMessage(
            from['displayName'] as String? ?? '?', msg['text'] as String));
        break;
      case 'FEED_POST':
        final post =
            Post.fromJson(Map<String, dynamic>.from(msg['post'] as Map));
        feed.removeWhere((p) => p.id == post.id);
        feed.insert(0, post);
        break;
      case 'ERROR':
        lastError = msg['message'] as String?;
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

  void createRoom(String gameId, {required bool vsBot}) {
    chat.clear();
    _send({'type': 'CREATE_ROOM', 'gameId': gameId, 'vsBot': vsBot});
  }

  void joinRoom(String code) {
    chat.clear();
    _send({'type': 'JOIN_ROOM', 'code': code.trim().toUpperCase()});
  }

  void startGame() {
    if (currentRoom != null) {
      _send({'type': 'START_GAME', 'code': currentRoom!.code});
    }
  }

  void sendMove(Map<String, dynamic> move) {
    if (currentRoom != null) {
      _send({'type': 'MOVE', 'code': currentRoom!.code, 'move': move});
    }
  }

  void sendChat(String text) {
    if (currentRoom != null && text.trim().isNotEmpty) {
      _send({'type': 'CHAT', 'code': currentRoom!.code, 'text': text.trim()});
    }
  }

  void leaveRoom() {
    if (currentRoom != null) {
      _send({'type': 'LEAVE_ROOM', 'code': currentRoom!.code});
    }
    currentRoom = null;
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
