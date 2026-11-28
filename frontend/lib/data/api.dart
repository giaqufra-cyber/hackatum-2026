import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
  });

  factory ApiUser.fromJson(Map<String, dynamic> json) => ApiUser(
    id: json['id'] as int,
    username: json['username'] as String,
    isAdmin: json['is_admin'] as bool? ?? false,
    adoptedTreeId: json['adopted_tree_id'] as int?,
  );

  final int id;
  final String username;
  final bool isAdmin;

  /// Backend id of the tree this user adopted (at most one), or null.
  final int? adoptedTreeId;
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

  /// `GET /trees/<id>/model` → the tree's low-poly 3D model as binary glTF
  /// (`.glb`, around 0.5 MB). With [weather] (e.g. `rain`, see backend/API.md)
  /// it comes with an animated low-poly sky. Needs a token.
  Future<Uint8List> treeModel(
    int id, {
    String? weather,
    double? intensity,
    bool night = false,
  }) async {
    final query = weather == null
        ? ''
        : '?${Uri(queryParameters: {'weather': weather, if (intensity != null) 'intensity': intensity.toStringAsFixed(2), 'night': '$night'}).query}';
    final request = http.Request(
      'GET',
      Uri.parse('$baseUrl/trees/$id/model$query'),
    );
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(const Duration(seconds: 60)),
      );
    } catch (_) {
      throw const ApiException('Cannot load the 3D model right now.');
    }
    if (response.statusCode != 200) {
      throw ApiException(
        _errorMessage(response),
        statusCode: response.statusCode,
      );
    }
    return response.bodyBytes;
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

  Future<Object?> _send(String method, String path, {Object? body}) async {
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
        await _http.send(request).timeout(_timeout),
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
