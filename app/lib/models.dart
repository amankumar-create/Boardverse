// Plain JSON-shaped models mirroring the backend DTOs.
// Kept intentionally dynamic for game state: each game plugin defines its
// own state fields, and its Dart renderer reads them — no codegen needed.

typedef Json = Map<String, dynamic>;

class User {
  final String id;
  final String username;
  final String displayName;
  final String bio;
  final String avatarColor;
  final int points;
  final int wins;
  final int gamesPlayed;

  User.fromJson(Json j)
      : id = '${j['id']}',
        username = j['username'] as String? ?? '',
        displayName = j['displayName'] as String? ?? '',
        bio = j['bio'] as String? ?? '',
        avatarColor = j['avatarColor'] as String? ?? '#B4FF39',
        points = (j['points'] as num?)?.toInt() ?? 0,
        wins = (j['wins'] as num?)?.toInt() ?? 0,
        gamesPlayed = (j['gamesPlayed'] as num?)?.toInt() ?? 0;

  Json toJson() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'bio': bio,
        'avatarColor': avatarColor,
        'points': points,
        'wins': wins,
        'gamesPlayed': gamesPlayed,
      };
}

class GameInfo {
  final String id;
  final String name;
  final String description;
  final String icon;
  final int minPlayers;
  final int maxPlayers;

  GameInfo.fromJson(Json j)
      : id = j['id'] as String,
        name = j['name'] as String,
        description = j['description'] as String? ?? '',
        icon = j['icon'] as String? ?? '🎲',
        minPlayers = (j['minPlayers'] as num).toInt(),
        maxPlayers = (j['maxPlayers'] as num).toInt();
}

class Seat {
  final String id;
  final String displayName;
  final bool bot;
  final bool online;
  final String avatarColor;

  /// Career wins (game-end overlay); 0 for bots / older payloads.
  final int wins;

  Seat.fromJson(Json j)
      : id = '${j['id']}',
        displayName = j['displayName'] as String? ?? '',
        bot = j['bot'] == true,
        online = j['online'] == true,
        avatarColor = j['avatarColor'] as String? ?? '#B4FF39',
        wins = (j['wins'] as num?)?.toInt() ?? 0;
}

class Room {
  final String code;
  final String gameId;
  final String gameName;
  final String hostId;
  final String status; // WAITING | PLAYING | FINISHED
  final int minPlayers;
  final int maxPlayers;
  final List<Seat> seats;
  final Json? state;
  // Rematch negotiation (2-seat finished rooms): who asked, who said no,
  // who already left the finished room.
  final String? rematchRequestedBy;
  final String? rematchDeclinedBy;
  final List<String> rematchLeft;

  Room.fromJson(Json j)
      : code = j['code'] as String,
        gameId = j['gameId'] as String,
        gameName = j['gameName'] as String? ?? '',
        hostId = '${j['hostId']}',
        status = j['status'] as String? ?? 'WAITING',
        minPlayers = (j['minPlayers'] as num?)?.toInt() ?? 2,
        maxPlayers = (j['maxPlayers'] as num?)?.toInt() ?? 2,
        seats = ((j['seats'] as List?) ?? [])
            .map((e) => Seat.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        state = j['state'] == null
            ? null
            : Map<String, dynamic>.from(j['state'] as Map),
        rematchRequestedBy = j['rematchRequestedBy']?.toString(),
        rematchDeclinedBy = j['rematchDeclinedBy']?.toString(),
        rematchLeft =
            ((j['rematchLeft'] as List?) ?? []).map((e) => '$e').toList();

  /// Same room with a replaced game state (optimistic move rendering and
  /// rollback to the last server-confirmed state).
  Room copyWithState(Json? newState) {
    final room = Room.fromJson({
      'code': code,
      'gameId': gameId,
      'gameName': gameName,
      'hostId': hostId,
      'status': status,
      'minPlayers': minPlayers,
      'maxPlayers': maxPlayers,
      'seats': [
        for (final s in seats)
          {
            'id': s.id,
            'displayName': s.displayName,
            'bot': s.bot,
            'online': s.online,
            'avatarColor': s.avatarColor
          }
      ],
      'state': newState,
      'rematchRequestedBy': rematchRequestedBy,
      'rematchDeclinedBy': rematchDeclinedBy,
      'rematchLeft': rematchLeft,
    });
    return room;
  }

  bool get isWaiting => status == 'WAITING';
  bool get isPlaying => status == 'PLAYING';
  bool get isFinished => status == 'FINISHED';

  /// Index of [userId] in seat order, or -1.
  int seatOf(String userId) => seats.indexWhere((s) => s.id == userId);

  String? get currentPlayerId {
    final s = state;
    if (s == null) return null;
    final players = (s['players'] as List?) ?? [];
    final turn = (s['turn'] as num?)?.toInt() ?? 0;
    if (turn < 0 || turn >= players.length) return null;
    return '${players[turn]}';
  }

  bool isMyTurn(String userId) => isPlaying && currentPlayerId == userId;
  String get lastEvent => state?['lastEvent'] as String? ?? '';
  String? get winnerId =>
      state?['winner'] == null ? null : '${state!['winner']}';
}

class Post {
  final int id;
  final User author;
  final String text;
  final String? kind;
  final String createdAt;
  int likes;
  int comments;
  bool likedByMe;

  Post.fromJson(Json j)
      : id = (j['id'] as num).toInt(),
        author = User.fromJson(Map<String, dynamic>.from(j['author'] as Map)),
        text = j['text'] as String? ?? '',
        kind = j['kind'] as String?,
        createdAt = j['createdAt'] as String? ?? '',
        likes = (j['likes'] as num?)?.toInt() ?? 0,
        comments = (j['comments'] as num?)?.toInt() ?? 0,
        likedByMe = j['likedByMe'] == true;
}

class ChatMessage {
  final String fromName;
  final String text;
  final String? fromId;
  final String avatarColor;
  DateTime at;
  bool pending; // optimistic own message awaiting server echo
  ChatMessage(this.fromName, this.text,
      {this.fromId,
      this.avatarColor = '#B4FF39',
      DateTime? at,
      this.pending = false})
      : at = at ?? DateTime.now();
}

/// One persisted 1:1 message. [id] is null while optimistic (awaiting the
/// server echo, matched by [clientTag]).
class DirectMessage {
  final int? id;
  final String fromId;
  final String toId;
  final String text;
  DateTime at;
  bool pending;
  final String? clientTag;

  DirectMessage({
    this.id,
    required this.fromId,
    required this.toId,
    required this.text,
    DateTime? at,
    this.pending = false,
    this.clientTag,
  }) : at = at ?? DateTime.now();

  factory DirectMessage.fromJson(Json j) {
    final from = Map<String, dynamic>.from(j['from'] as Map);
    return DirectMessage(
      id: (j['id'] as num?)?.toInt(),
      fromId: '${from['id']}',
      toId: '${j['toId']}',
      text: j['text'] as String? ?? '',
      at: j['at'] is num
          ? DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt())
          : null,
    );
  }
}
