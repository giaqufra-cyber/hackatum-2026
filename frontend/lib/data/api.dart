import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'geo.dart';

/// Backend base URL. Override at build time, e.g.
/// `flutter run --dart-define=API_URL=http://10.0.2.2:5001` (Android emulator).
const apiBaseUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:5001',
);

/// A user as returned by the backend (`/auth/login`, `/auth/me`).
class ApiUser {
  const ApiUser({
    required this.id,
    required this.username,
    this.isAdmin = false,
    this.adoptedTreeId,
    this.profilePicturePath,
  });

  factory ApiUser.fromJson(Map<String, dynamic> json) => ApiUser(
    id: json['id'] as int,
    username: json['username'] as String,
    isAdmin: json['is_admin'] as bool? ?? false,
    adoptedTreeId: json['adopted_tree_id'] as int?,
    profilePicturePath: json['profile_picture_path'] as String?,
  );

  final int id;
  final String username;
  final bool isAdmin;
  final String? profilePicturePath;

  /// Backend id of the tree this user adopted (at most one), or null.
  final int? adoptedTreeId;
}

/// A user who adopted a tree (`GET /trees/<id>/adopters`).
class ApiAdopter {
  const ApiAdopter({
    required this.id,
    required this.username,
    this.adoptedAt,
    this.profilePicturePath,
  });

  factory ApiAdopter.fromJson(Map<String, dynamic> json) => ApiAdopter(
    id: json['id'] as int,
    username: json['username'] as String,
    adoptedAt: DateTime.tryParse(json['adopted_at'] as String? ?? ''),
    profilePicturePath: json['profile_picture_path'] as String?,
  );

  final int id;
  final String username;
  final DateTime? adoptedAt;
  final String? profilePicturePath;
}

enum TreeAlertKind { personal, community, adopter }

class TreeAlert {
  const TreeAlert({
    required this.id,
    required this.title,
    required this.body,
    required this.kind,
  });

  factory TreeAlert.fromJson(Map<String, dynamic> json) => TreeAlert(
    id: json['id'] as int,
    title: json['title'] as String,
    body: json['body'] as String,
    kind: switch (json['type']) {
      'new_message' => TreeAlertKind.personal,
      'new_note' => TreeAlertKind.community,
      _ => TreeAlertKind.adopter,
    },
  );

  final int id;
  final String title;
  final String body;
  final TreeAlertKind kind;
  (TreeAlertKind, int) get key => (kind, id);
}

/// Error from the backend, with a message that can be shown to the user.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Thin HTTP client for the Tree API (see backend/API.md).
class ApiClient {
  ApiClient({this.baseUrl = apiBaseUrl, http.Client? client})
    : _http = client ?? http.Client();

  final String baseUrl;
  final http.Client _http;

  /// Bearer token sent on every request once logged in.
  String? token;

  static const _timeout = Duration(seconds: 10);

  /// `POST /auth/login` → (token, user).
  Future<(String, ApiUser)> login(String username, String password) =>
      _authRequest('/auth/login', username, password);

  /// `POST /auth/register` → (token, user). Registering also logs in.
  Future<(String, ApiUser)> register(String username, String password) =>
      _authRequest('/auth/register', username, password);

  /// `GET /auth/me` → the user the current token belongs to.
  Future<ApiUser> me() async {
    final json = await _send('GET', '/auth/me');
    return ApiUser.fromJson(json as Map<String, dynamic>);
  }

  /// `GET /trees?south=…&west=…&north=…&east=…` → raw tree JSON objects
  /// inside the box. Needs a token.
  Future<List<Map<String, dynamic>>> treesInBox({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    final query = Uri(
      queryParameters: {
        'south': '$south',
        'west': '$west',
        'north': '$north',
        'east': '$east',
      },
    ).query;
    final json = await _send('GET', '/trees?$query') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `GET /trees/<id>` → the raw tree JSON. Needs a token.
  Future<Map<String, dynamic>> tree(int id) async =>
      await _send('GET', '/trees/$id') as Map<String, dynamic>;

  /// `POST /trees/<id>/adopt` → the tree JSON with its new `adopter_count`.
  /// Throws [ApiException] with status 409 if the user already adopted a
  /// different tree.
  Future<Map<String, dynamic>> adoptTree(int id) async {
    final json =
        await _send('POST', '/trees/$id/adopt') as Map<String, dynamic>;
    return json['tree'] as Map<String, dynamic>;
  }

  /// `DELETE /trees/<id>/adopt`.
  Future<void> unadoptTree(int id) => _send('DELETE', '/trees/$id/adopt');

  /// `GET /trees/<id>/adopters` → the tree's community, earliest first.
  Future<List<ApiAdopter>> treeAdopters(int id) async {
    final json = await _send('GET', '/trees/$id/adopters') as List<dynamic>;
    return [
      for (final a in json.cast<Map<String, dynamic>>()) ApiAdopter.fromJson(a),
    ];
  }

  /// `GET /trees/<id>/messages` → the tree's message wall, newest first.
  /// With [afterId] only the messages newer than that message id (polling).
  /// The messages for you only come with their text when [at] (where you
  /// are) is at the tree; otherwise they are `locked`.
  Future<List<Map<String, dynamic>>> treeMessages(
    int id, {
    int? afterId,
    LatLon? at,
  }) async {
    final query = Uri(
      queryParameters: {
        'after_id': ?afterId?.toString(),
        if (at != null) ...{'lat': '${at.lat}', 'lon': '${at.lon}'},
      },
    ).query;
    final path = '/trees/$id/messages${query.isEmpty ? '' : '?$query'}';
    final json = await _send('GET', path) as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `POST /trees/<id>/messages` → the new message, left at the tree for
  /// [recipientId] (another adopter). Only adopters of the tree may write
  /// (403 otherwise), standing at it ([at]); [content] is 1–280 characters.
  Future<Map<String, dynamic>> postTreeMessage(
    int id,
    String content, {
    required int recipientId,
    required LatLon at,
  }) async => await _send(
    'POST',
    '/trees/$id/messages',
    body: {'content': content, 'recipient_id': recipientId, ..._position(at)},
  ) as Map<String, dynamic>;

  /// `POST /messages/<id>/read` (recipient only, at the tree): the message
  /// is deleted.
  Future<void> readMessage(int id, {required LatLon at}) =>
      _send('POST', '/messages/$id/read', body: _position(at));

  /// Where you are, for the requests that need you at the tree (the backend
  /// checks you are within its reach).
  static Map<String, double> _position(LatLon at) => {
    'lat': at.lat,
    'lon': at.lon,
  };

  Future<List<TreeAlert>> nearbyTreeAlerts(
    int treeId,
    double lat,
    double lon,
  ) async {
    final json = await _send(
      'POST',
      '/notifications/nearby',
      body: {'tree_id': treeId, 'lat': lat, 'lon': lon},
    ) as List<dynamic>;
    return json
        .map((row) => TreeAlert.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<void> markTreeAlertsSeen(List<(TreeAlertKind, int)> alerts) => _send(
    'POST',
    '/notifications/nearby/seen',
    body: {
      'ids': [
        for (final (kind, id) in alerts)
          if (kind != TreeAlertKind.community) id,
      ],
      if (alerts.any((alert) => alert.$1 == TreeAlertKind.community))
        'note_ids': [
          for (final (kind, id) in alerts)
            if (kind == TreeAlertKind.community) id,
        ],
    },
  );

  /// Unread messages on tree [id] for you (`GET /notifications/unread-count
  /// ?tree_id=…&type=new_message`): new messages from others on the tree you
  /// adopted. Kept by the backend, so it survives app restarts.
  Future<({int alerts, int personal})> unreadMessageCounts(int id) async {
    final json = await _send(
      'GET',
      '/notifications/unread-count?tree_id=$id&type=new_message',
    ) as Map<String, dynamic>;
    return (
      alerts: json['unread_count'] as int,
      personal: json['unread_personal_count'] as int? ?? 0,
    );
  }

  /// `DELETE /messages/<id>` (own messages, or any as admin).
  Future<void> deleteMessage(int id) => _send('DELETE', '/messages/$id');

  /// `GET /trees/<id>/gifts` → the tree's gifts, newest first. Notes of
  /// hanging things are `null` unless you gave or took them.
  Future<List<Map<String, dynamic>>> treeGifts(int id) async {
    final json = await _send('GET', '/trees/$id/gifts') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `POST /trees/<id>/gifts` → the new gift. [body] holds `tier`, `note`,
  /// `anonymous` and, depending on the tier, `item` + `shop_id` (thing) or
  /// `care` + `has_photo` / `report` (time).
  /// Only standing at the tree ([at]).
  Future<Map<String, dynamic>> createGift(
    int treeId,
    Map<String, Object?> body, {
    required LatLon at,
  }) async => await _send(
    'POST',
    '/trees/$treeId/gifts',
    body: {...body, ..._position(at)},
  ) as Map<String, dynamic>;

  /// `POST /gifts/<id>/claim` → the claim with its `code`, `expires_at` and
  /// the `gift` (including the note). 409 if someone was faster, 429 if you
  /// already took a gift this week.
  /// `POST /gifts/<id>/read` → the note with its text. Unless it is pinned
  /// or yours, reading it takes it off the tree.
  /// Only standing at the tree ([at]).
  Future<Map<String, dynamic>> readNote(
    int giftId, {
    required LatLon at,
  }) async =>
      await _send('POST', '/gifts/$giftId/read', body: _position(at))
          as Map<String, dynamic>;

  /// `PUT /gifts/<id>/pin` (the note's author) → the note.
  Future<Map<String, dynamic>> pinNote(int giftId, bool pinned) async =>
      await _send('PUT', '/gifts/$giftId/pin', body: {'pinned': pinned})
          as Map<String, dynamic>;

  /// Only standing at the tree ([at]).
  Future<Map<String, dynamic>> claimGift(
    int giftId, {
    required LatLon at,
  }) async =>
      await _send('POST', '/gifts/$giftId/claim', body: _position(at))
          as Map<String, dynamic>;

  /// `GET /me/claims` → the gifts you took, newest first.
  Future<List<Map<String, dynamic>>> myClaims() async {
    final json = await _send('GET', '/me/claims') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `GET /trees/<id>/nudges` → fellow adopters who told the tree something
  /// good or bad in the last day, newest first, for you to write to.
  Future<List<Map<String, dynamic>>> treeNudges(int treeId) async {
    final json = await _send('GET', '/trees/$treeId/nudges') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `POST /nudges/<memory_id>/dismiss` — "not now": the tree stops
  /// suggesting it.
  Future<void> dismissNudge(int memoryId) async {
    await _send('POST', '/nudges/$memoryId/dismiss');
  }

  /// `GET /me/stats` → `{gifts_given, care_actions, wall_posts}` for the
  /// profile card.
  Future<Map<String, dynamic>> myStats() async =>
      await _send('GET', '/me/stats') as Map<String, dynamic>;

  /// `POST /me/claims/reset` — demo helper that lifts your weekly limit.
  Future<void> resetWeeklyLimit() async {
    await _send('POST', '/me/claims/reset');
  }

  /// `POST /claims/redeem` → `{status, claim}`; status is one of `ok`,
  /// `unknown`, `wrong_shop`, `already_redeemed`, `expired`.
  Future<Map<String, dynamic>> redeemCode(String code, String shopId) async =>
      await _send(
        'POST',
        '/claims/redeem',
        body: {'code': code, 'shop_id': shopId},
      ) as Map<String, dynamic>;

  /// `GET /trees/<id>/posts` → what the tree itself posted for its
  /// adopters (activity suggestions), newest first; without their text
  /// (`locked`) unless [at] is at the tree.
  Future<List<Map<String, dynamic>>> treePosts(int id, {LatLon? at}) async {
    final query = at == null ? '' : '?lat=${at.lat}&lon=${at.lon}';
    final json = await _send('GET', '/trees/$id/posts$query') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `POST /tree-posts/<id>/read` (at the tree) → the post, now read by you.
  Future<Map<String, dynamic>> readTreePost(
    int id, {
    required LatLon at,
  }) async =>
      await _send('POST', '/tree-posts/$id/read', body: _position(at))
          as Map<String, dynamic>;

  /// `GET /shops` → the partner shops around Munich (and in Garching).
  Future<List<Map<String, dynamic>>> shops() async {
    final json = await _send('GET', '/shops') as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `GET /shops/<id>/gifts` → things hung at that shop in the last 7 days.
  Future<List<Map<String, dynamic>>> shopGifts(String shopId) async {
    final json = await _send(
      'GET',
      '/shops/${Uri.encodeComponent(shopId)}/gifts',
    ) as List<dynamic>;
    return json.cast<Map<String, dynamic>>();
  }

  /// `POST /trees/<id>/chat` → what the tree says next.
  ///
  /// [messages] is the whole conversation, oldest first, as (fromTree, text)
  /// pairs; the last one must be the user's. Returns the reply and whether
  /// the model declined to answer (the reply is then an in-character line).
  Future<({String reply, bool refused})> chatWithTree(
    int id,
    List<({bool fromTree, String text})> messages, {
    String? treeName,
    String? weather,
  }) async {
    final json = await _send(
      'POST',
      '/trees/$id/chat',
      body: {
        'messages': [
          for (final m in messages)
            {'role': m.fromTree ? 'tree' : 'user', 'content': m.text},
        ],
        'tree_name': ?treeName,
        'weather': ?weather,
      },
      // The tree takes a moment to think.
      timeout: const Duration(seconds: 60),
    ) as Map<String, dynamic>;
    return (
      reply: json['reply'] as String,
      refused: json['refused'] as bool? ?? false,
    );
  }

  /// `GET /weather` → the current Munich weather (`kind`, `intensity`,
  /// `is_day`, `temperature_c`, …). Needs a token.
  Future<Map<String, dynamic>> weather() async =>
      await _send('GET', '/weather') as Map<String, dynamic>;

  /// `GET /trees/<id>/model` → the tree's low-poly 3D model as binary glTF
  /// (`.glb`, around 0.5 MB), in the current season's look. With [weather]
  /// (a `kind` from [weather]) it comes with an animated low-poly sky: rain,
  /// snow, sun or moon, … at [time] (`morning`, `day`, `evening`,
  /// `night`). [envelopes] pins cream envelopes to the trunk for unread
  /// notes on the tree and [personal] red ones for personal messages (3 at
  /// most together); [gifts] (item names like `brezn`, oldest first, up to
  /// 6) hang low-poly versions of the waiting gifts from the crown. [mode]
  /// (`spring` … `winter`, or a festival like `christmas`) overrides the
  /// season the backend picks from today's date. Needs a
  /// token.
  Future<Uint8List> treeModel(
    int id, {
    String? weather,
    double? intensity,
    String? time,
    int envelopes = 0,
    int personal = 0,
    int treePosts = 0,
    List<String> gifts = const [],
    String? mode,
  }) async => (await treeModelIfChanged(
    id,
    weather: weather,
    intensity: intensity,
    time: time,
    envelopes: envelopes,
    personal: personal,
    treePosts: treePosts,
    gifts: gifts,
    mode: mode,
  )).bytes!;

  /// Like [treeModel], for a model you already have: with its [etag], the
  /// backend answers without the file when nothing changed (`bytes` is then
  /// null). Returns the model's current ETag to keep for next time.
  Future<({Uint8List? bytes, String? etag})> treeModelIfChanged(
    int id, {
    String? weather,
    double? intensity,
    String? time,
    int envelopes = 0,
    int personal = 0,
    int treePosts = 0,
    List<String> gifts = const [],
    String? mode,
    String? etag,
  }) async {
    final params = {
      'mode': ?mode,
      if (weather != null) ...{
        'weather': weather,
        'intensity': ?intensity?.toStringAsFixed(2),
        'time': ?time,
      },
      if (envelopes > 0) 'envelopes': '$envelopes',
      if (personal > 0) 'personal': '$personal',
      if (treePosts > 0) 'tree': '$treePosts',
      if (gifts.isNotEmpty) 'gifts': gifts.join(','),
    };
    final query = params.isEmpty
        ? ''
        : '?${Uri(queryParameters: params).query}';
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/trees/$id/model$query'),
    );
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (etag != null) request.headers['If-None-Match'] = etag;
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(const Duration(seconds: 60)),
      );
    } catch (_) {
      throw const ApiException('Cannot load the 3D model right now.');
    }
    if (response.statusCode == 304) return (bytes: null, etag: etag);
    if (response.statusCode != 200) {
      throw ApiException(
        _errorMessage(response),
        statusCode: response.statusCode,
      );
    }
    return (bytes: response.bodyBytes, etag: response.headers['etag']);
  }

  Future<(String, ApiUser)> _authRequest(
    String path,
    String username,
    String password,
  ) async {
    final json = await _send(
      'POST',
      path,
      body: {'username': username, 'password': password},
    ) as Map<String, dynamic>;
    return (
      json['token'] as String,
      ApiUser.fromJson(json['user'] as Map<String, dynamic>),
    );
  }

  Future<Object?> _send(
    String method,
    String path, {
    Object? body,
    Duration timeout = _timeout,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(timeout),
      );
    } catch (_) {
      throw const ApiException(
        'Cannot reach the server. Check your connection and try again.',
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response.body.isEmpty ? null : jsonDecode(response.body);
    }
    throw ApiException(
      _errorMessage(response),
      statusCode: response.statusCode,
    );
  }

  /// Flask returns errors as HTML pages; the message sits in the first <p>.
  static String _errorMessage(http.Response response) {
    final match = RegExp(
      r'<p>(.*?)</p>',
      dotAll: true,
    ).firstMatch(response.body);
    final text = match?.group(1)?.trim();
    if (text != null && text.isNotEmpty) return _unescape(text);
    return switch (response.statusCode) {
      400 => 'Please check your input.',
      401 => 'Please sign in again.',
      403 => 'You are not allowed to do this.',
      404 => 'Not found.',
      409 => 'This already exists.',
      _ => 'Something went wrong (${response.statusCode}).',
    };
  }

  static String _unescape(String s) => s
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}
