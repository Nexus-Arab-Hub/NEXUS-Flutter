import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../local_storage/daos/privacy_settings_dao.dart';
import '../local_storage/daos/users_dao.dart';
import '../local_storage/models/privacy_settings_row.dart';
import '../local_storage/models/user_row.dart';
import 'asset_ids.dart';
import 'auth_session.dart';
import 'token_storage.dart';
import '../utils/log_redaction.dart';
import '../l10n/l10n.dart';

// ============================================================
// USER SERVICE EXCEPTION
// ============================================================

class UserServiceException implements Exception {
  final String message;

  UserServiceException(this.message);

  @override
  String toString() => message;
}

// ============================================================
// USER PROFILE MODEL
// ============================================================

class UserProfile {
  final String id;
  final String username;
  final String displayName;
  final String email;
  final String phone;

  final String profileImageId;

  final String bio;
  final String bioStatus;

  final int accountBadge;

  final int friendsCount;
  final int followersCount;
  final int followingCount;
  final int postsCount;

  final DateTime? birthDate;

  UserProfile({
    required this.id,
    required this.username,
    required this.displayName,
    required this.email,
    required this.phone,
    required this.profileImageId,
    required this.bio,
    required this.bioStatus,
    required this.accountBadge,
    required this.friendsCount,
    required this.followersCount,
    required this.followingCount,
    required this.postsCount,
    required this.birthDate,
  });

  // ==========================================================
  // JSON -> USER PROFILE
  // ==========================================================

  factory UserProfile.fromJson(
    Map<String, dynamic> json,
  ) {
    return UserProfile(
      id: _parseString(json['id']),

      username: _parseString(
        json['username'],
      ),

      displayName: _parseString(
        json['display_name'],
      ),

      email: _parseString(
        json['email'],
      ),

      phone: _parseString(
        json['phone'],
      ),

      profileImageId: normalizeAssetId(
        json['profile_image_id'],
      ),

      bio: _parseString(
        json['bio'],
      ),

      bioStatus: _parseString(
        json['bio_status'],
      ),

      accountBadge: _parseAccountBadge(
        json['account_badge'],
      ),

      friendsCount: _parseInt(
        json['friends_count'],
      ),

      followersCount: _parseInt(
        json['followers_count'],
      ),

      followingCount: _parseInt(
        json['following_count'],
      ),

      postsCount: _parseInt(
        json['posts_count'],
      ),

      birthDate: _parseDateTime(
        json['birth_date'],
      ),
    );
  }

  UserRow toRow() {
    return UserRow(
      id: id,
      username: username,
      displayName: displayName,
      phone: phone,
      email: email,
      profileImageId: profileImageId,
      bio: bio,
      bioStatus: bioStatus,
      accountBadge: accountBadge.toString(),
      friendsCount: friendsCount,
      followersCount: followersCount,
      followingCount: followingCount,
      postsCount: postsCount,
      birthDate: birthDate?.toIso8601String(),
      fetchedAt: DateTime.now().toUtc().toIso8601String(),
    );
  }

  factory UserProfile.fromRow(UserRow row) {
    return UserProfile(
      id: row.id,
      username: row.username ?? '',
      displayName: row.displayName ?? '',
      email: row.email ?? '',
      phone: row.phone ?? '',
      profileImageId: normalizeAssetId(row.profileImageId),
      bio: row.bio ?? '',
      bioStatus: row.bioStatus ?? '',
      accountBadge: int.tryParse(row.accountBadge ?? '0') ?? 0,
      friendsCount: row.friendsCount ?? 0,
      followersCount: row.followersCount ?? 0,
      followingCount: row.followingCount ?? 0,
      postsCount: row.postsCount ?? 0,
      birthDate:
          row.birthDate != null ? DateTime.tryParse(row.birthDate!) : null,
    );
  }

  // ==========================================================
  // HELPERS
  // ==========================================================

  static String _parseString(
    dynamic value,
  ) {
    if (value == null) {
      return '';
    }

    return value.toString();
  }

  // ==========================================================
  // INTEGER PARSER
  // ==========================================================

  static int _parseInt(
    dynamic value,
  ) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    if (value is String) {
      return int.tryParse(value) ?? 0;
    }

    return 0;
  }

  // ==========================================================
  // ACCOUNT BADGE PARSER
  // ==========================================================
  //
  // Proto enum:
  //
  // UNVERIFIED = 0
  // BLUE_BADGE = 1
  // GOLDEN_BADGE = 2
  // SILVER_BADGE = 3
  //
  // Depending on the JSON/proto configuration, the backend
  // may return either the enum number or enum name.
  //
  // We support both.
  // ==========================================================

  static int _parseAccountBadge(
    dynamic value,
  ) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    if (value is String) {
      final numericValue = int.tryParse(value);

      if (numericValue != null) {
        return numericValue;
      }

      switch (value.toUpperCase()) {
        case 'UNVERIFIED':
          return 0;

        case 'BLUE_BADGE':
          return 1;

        case 'GOLDEN_BADGE':
        case 'GOLD_BADGE':
          return 2;

        case 'SILVER_BADGE':
          return 3;

        default:
          return 0;
      }
    }

    return 0;
  }

  // ==========================================================
  // TIMESTAMP PARSER
  // ==========================================================
  //
  // Proto field:
  //
  // google.protobuf.Timestamp birth_date = 14;
  //
  // Proto JSON normally represents Timestamp as an RFC3339
  // string, for example:
  //
  // "2002-05-15T00:00:00Z"
  // ==========================================================

  static DateTime? _parseDateTime(
    dynamic value,
  ) {
    if (value == null) {
      return null;
    }

    if (value is String) {
      if (value.isEmpty) {
        return null;
      }

      return DateTime.tryParse(value);
    }

    return null;
  }
}

// ============================================================
// USER SERVICE
// ============================================================

class UserService {
  // ==========================================================
  // API BASE URL
  // ==========================================================
  //
  // Android Emulator -> Windows host machine.
  //
  // If you run Flutter on a physical phone, replace this with
  // the Windows machine LAN IP, for example:
  //
  // http://192.168.1.100:8080
  // ==========================================================

  static const String baseUrl = ApiConfig.httpBaseUrl;

  final http.Client _client;
  final UsersDao _usersDao;

  final TokenStorage _tokenStorage =
      TokenStorage();

  UserService({
    http.Client? client,
    UsersDao? usersDao,
  })  : _client = client ?? AuthenticatedClient(),
        _usersDao = usersDao ?? const UsersDao();

  Future<String?> getCurrentUserId() => _tokenStorage.getUserId();

  Future<void> registerContact({
  String? phone,
  String? email,
}) async {
  try {
    if ((phone == null || phone.isEmpty) &&
        (email == null || email.isEmpty)) {
      throw UserServiceException(
        'Phone or email is required.',
      );
    }

    if (phone != null &&
        phone.isNotEmpty &&
        email != null &&
        email.isNotEmpty) {
      throw UserServiceException(
        'Send either phone or email, not both.',
      );
    }

    final headers = await _authHeaders();

    final Map<String, dynamic> body = {};

    if (phone != null && phone.isNotEmpty) {
      body['phone'] = phone;
    } else if (email != null && email.isNotEmpty) {
      body['email'] = email;
    }

    final response = await _client
        .post(
          Uri.parse(
            '$baseUrl/api/v1/users/contacts',
          ),
          headers: headers,
          body: jsonEncode(body),
        )
        .timeout(
          const Duration(seconds: 15),
        );

    _debugResponse(
      'REGISTER CONTACT',
      response,
    );

    _ensureSuccess(response);
  } on UserServiceException {
    rethrow;
  } on http.ClientException {
    throw UserServiceException(
      'Could not connect to the server.',
    );
  } on FormatException {
    throw UserServiceException(
      'Invalid response received from the server.',
    );
  } catch (e) {
    throw UserServiceException(
      'Could not connect to the server.',
    );
  }
}
  // ==========================================================
  // AUTH HEADERS
  // ==========================================================

  Future<Map<String, String>> _authHeaders() async {
    final accessToken =
        await _tokenStorage.getAccessToken();

    if (accessToken == null ||
        accessToken.isEmpty) {
      throw UserServiceException(
        'Authentication token was not found. Please login again.',
      );
    }

    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Authorization': 'Bearer $accessToken',
    };
  }

  // ==========================================================
  // GET CURRENT USER
  // ==========================================================
  //
  // Backend:
  //
  // GET /api/v1/users/{id}
  //
  // Gateway:
  //
  // GetUser(...)
  //
  // Then:
  //
  // respondJSON(w, fetchedUser)
  //
  // Therefore the HTTP response is the User object directly.
  // ==========================================================

  Future<UserProfile> getCurrentUser() async {
    try {
      // --------------------------------------------------------
      // 1. Get user ID from JWT
      // --------------------------------------------------------

      final userId =
          await _tokenStorage.getUserId();

      if (userId == null || userId.isEmpty) {
        throw UserServiceException(
          'User ID was not found. Please login again.',
        );
      }

      // --------------------------------------------------------
      // 2. Get authorization headers
      // --------------------------------------------------------

      final headers =
          await _authHeaders();

      // --------------------------------------------------------
      // 3. Call API Gateway
      // --------------------------------------------------------

      final fetchSeq = CurrentUserProfileStore.beginFetch();
      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/users/$userId',
            ),
            headers: headers,
          )
          .timeout(
            const Duration(seconds: 15),
          );

      // --------------------------------------------------------
      // DEBUG
      // --------------------------------------------------------

      _debugResponse(
        'GET USER',
        response,
      );

      // --------------------------------------------------------
      // 4. Check response
      // --------------------------------------------------------

      _ensureSuccess(response);

      // --------------------------------------------------------
      // 5. Decode JSON
      // --------------------------------------------------------

      final decoded =
          jsonDecode(response.body);

      if (decoded
          is! Map<String, dynamic>) {
        throw UserServiceException(
          'Invalid user data returned by the server.',
        );
      }

      // --------------------------------------------------------
      // 6. Convert JSON -> UserProfile
      // --------------------------------------------------------

      final profile = UserProfile.fromJson(
        decoded,
      );

      // Share the fresh profile (e.g. the Home greeting updates at once).
      CurrentUserProfileStore.publish(profile, fetchSeq);

      try {
        await _usersDao.upsertUser(profile.toRow());
      } catch (e) {
        debugPrint('USERS DAO UPSERT ERROR: $e');
      }

      return profile;
    } on UserServiceException {
      rethrow;
    } on http.ClientException {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    } on FormatException {
      throw UserServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    }
  }



  Future<UserProfile> updateCurrentUser({
    String? username,
    String? displayName,
    String? bio,
    String? profileImageId,
    DateTime? birthDate,
  }) async {
    try {
      // --------------------------------------------------------
      // 1. Get authorization headers
      //
      // We don't need to get userId here because the backend
      // gets it from the authenticated request context.
      // --------------------------------------------------------

      final headers = await _authHeaders();

      // --------------------------------------------------------
      // 2. Build UpdateUserRequest
      // --------------------------------------------------------

      final Map<String, dynamic> body = {};

      if (username != null) {
        body['username'] = username;
      }

      if (displayName != null) {
        body['display_name'] = displayName;
      }

      if (bio != null) {
        body['bio'] = bio;
      }

      if (profileImageId != null) {
        body['profile_image_id'] = profileImageId;
      }

      if (birthDate != null) {
        body['birth_date'] = birthDate.toUtc().toIso8601String();
      }

      // --------------------------------------------------------
      // 3. Don't send an empty PATCH
      // --------------------------------------------------------

      if (body.isEmpty) {
        throw UserServiceException(
          'There are no profile changes to save.',
        );
      }

      // --------------------------------------------------------
      // 4. Call API Gateway
      // --------------------------------------------------------

      final response = await _client
          .patch(
            Uri.parse('$baseUrl/api/v1/users/'),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));

      // --------------------------------------------------------
      // DEBUG
      // --------------------------------------------------------

      _debugResponse('UPDATE USER', response);

      // --------------------------------------------------------
      // 5. Check response
      // --------------------------------------------------------

      _ensureSuccess(response);

      // --------------------------------------------------------
      // 6. UpdateUserResponse is empty.
      //
      // Fetch the latest user from backend.
      // --------------------------------------------------------

      return await getCurrentUser();
    } on UserServiceException {
      rethrow;
    } on http.ClientException {
      throw UserServiceException(currentL10n().errorNetwork);
    } on FormatException {
      throw UserServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      throw UserServiceException(currentL10n().errorNetwork);
    }
  }

  // ==========================================================
  // GET PRIVACY SETTINGS
  // ==========================================================
  //
  // Backend:
  //
  // GET /api/v1/users/privacy-settings/
  //
  // Gateway:
  //
  // GetPrivacySettings
  // ==========================================================

  Future<PrivacySettings> getPrivacySettings() async {
    try {
      final headers =
          await _authHeaders();

      final response = await _client
          .get(
            Uri.parse(
              '$baseUrl/api/v1/users/privacy-settings/',
            ),
            headers: headers,
          )
          .timeout(
            const Duration(seconds: 15),
          );

      _debugResponse(
        'GET PRIVACY SETTINGS',
        response,
      );

      _ensureSuccess(response);

      final decoded =
          jsonDecode(response.body);

      if (decoded
          is! Map<String, dynamic>) {
        throw UserServiceException(
          'Invalid privacy settings returned by the server.',
        );
      }

      return PrivacySettings.fromJson(
        decoded,
      );
    } on UserServiceException {
      rethrow;
    } on http.ClientException {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    } on FormatException {
      throw UserServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ==========================================================
  // UPDATE PRIVACY SETTINGS
  // ==========================================================
  //
  // Backend:
  //
  // PATCH /api/v1/users/privacy-settings/
  //
  // The gateway sets:
  //
  // req.UserId = callerID
  //
  // Therefore Flutter doesn't send user_id.
  // ==========================================================

  Future<void> updatePrivacySettings({
    int? avatarVisibility,
    int? phoneVisibility,
    int? emailVisibility,
    int? lastSeenVisibility,
    bool? readReceiptsEnabled,
    bool? findByUsername,
  }) async {
    try {
      final headers =
          await _authHeaders();

      final Map<String, dynamic> body = {};

      if (avatarVisibility != null) {
        body['avatar_visibility'] =
            _visibilityToJson(
          avatarVisibility,
        );
      }

      if (phoneVisibility != null) {
        body['phone_visibility'] =
            _visibilityToJson(
          phoneVisibility,
        );
      }

      if (emailVisibility != null) {
        body['email_visibility'] =
            _visibilityToJson(
          emailVisibility,
        );
      }

      if (lastSeenVisibility != null) {
        body['last_seen_visibility'] =
            _visibilityToJson(
          lastSeenVisibility,
        );
      }

      if (readReceiptsEnabled != null) {
        body['read_receipts_enabled'] =
            readReceiptsEnabled;
      }

      if (findByUsername != null) {
        body['find_by_username'] =
            findByUsername;
      }

      if (body.isEmpty) {
        throw UserServiceException(
          'There are no privacy changes to save.',
        );
      }

      final response = await _client
          .patch(
            Uri.parse(
              '$baseUrl/api/v1/users/privacy-settings/',
            ),
            headers: headers,
            body: jsonEncode(body),
          )
          .timeout(
            const Duration(seconds: 15),
          );

      _debugResponse(
        'UPDATE PRIVACY SETTINGS',
        response,
      );

      _ensureSuccess(response);
    } on UserServiceException {
      rethrow;
    } on http.ClientException {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    } on FormatException {
      throw UserServiceException(
        'Invalid response received from the server.',
      );
    } catch (e) {
      throw UserServiceException(
        'Could not connect to the server.',
      );
    }
  }

  // ==========================================================
  // EXTRACT BACKEND ERROR
  // ==========================================================

  String _extractError(
    http.Response response,
  ) {
    try {
      if (response.body.isEmpty) {
        return 'Request failed (${response.statusCode})';
      }

      final decoded =
          jsonDecode(response.body);

      if (decoded
          is Map<String, dynamic>) {
        final error =
            decoded['error'];

        if (error != null &&
            error.toString().isNotEmpty) {
          return error.toString();
        }

        final message =
            decoded['message'];

        if (message != null &&
            message.toString().isNotEmpty) {
          return message.toString();
        }
      }
    } catch (_) {
      // Ignore JSON parsing errors.
    }

    return 'Request failed (${response.statusCode})';
  }

  // ==========================================================
  // HTTP STATUS CHECK
  // ==========================================================

  void _ensureSuccess(
    http.Response response,
  ) {
    if (response.statusCode < 200 ||
        response.statusCode >= 300) {
      throw UserServiceException(
        _extractError(response),
      );
    }
  }

  // ==========================================================
  // DEBUG RESPONSE
  // ==========================================================

  void _debugResponse(
    String operation,
    http.Response response,
  ) {
    debugPrint(
      '$operation STATUS: ${response.statusCode}',
    );

    // Bodies carry personal data (emails, phones) and presigned URLs: never
    // write them to device logs outside debug builds.
    if (kDebugMode) {
      debugPrint(
        '$operation BODY: ${redactForLog(response.body)}',
      );
    }
  }

  // ==========================================================
  // VISIBILITY ENUM
  // ==========================================================
  //
  // Backend enum:
  //
  // EVERYONE = 0
  // FRIENDS = 1
  // CONTACTS = 2
  // NOBODY = 3
  //
  // Proto JSON normally uses enum names.
  // ==========================================================

  String _visibilityToJson(
    int value,
  ) {
    switch (value) {
      case 0:
        return 'EVERYONE';

      case 1:
        return 'FRIENDS';

      case 2:
        return 'CONTACTS';

      case 3:
        return 'NOBODY';

      default:
        throw UserServiceException(
          'Invalid visibility value.',
        );
    }
  }

  // ==========================================================
  // DISPOSE
  // ==========================================================

  void dispose() {
    _client.close();
  }
}

// ============================================================
// PRIVACY SETTINGS MODEL
// ============================================================

class PrivacySettings {
  final int avatarVisibility;
  final int phoneVisibility;
  final int emailVisibility;
  final int lastSeenVisibility;

  final bool readReceiptsEnabled;
  final bool findByUsername;

  PrivacySettings({
    required this.avatarVisibility,
    required this.phoneVisibility,
    required this.emailVisibility,
    required this.lastSeenVisibility,
    required this.readReceiptsEnabled,
    required this.findByUsername,
  });

  factory PrivacySettings.fromJson(
    Map<String, dynamic> json,
  ) {
    return PrivacySettings(
      avatarVisibility:
          _parseVisibility(
        json['avatar_visibility'],
      ),

      phoneVisibility:
          _parseVisibility(
        json['phone_visibility'],
      ),

      emailVisibility:
          _parseVisibility(
        json['email_visibility'],
      ),

      lastSeenVisibility:
          _parseVisibility(
        json['last_seen_visibility'],
      ),

      readReceiptsEnabled:
          _parseBool(
        json['read_receipts_enabled'],
      ),

      findByUsername:
          _parseBool(
        json['find_by_username'],
      ),
    );
  }

  // ==========================================================
  // VISIBILITY PARSER
  // ==========================================================

  static int _parseVisibility(
    dynamic value,
  ) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    if (value is String) {
      final numericValue =
          int.tryParse(value);

      if (numericValue != null) {
        return numericValue;
      }

      switch (value.toUpperCase()) {
        case 'EVERYONE':
          return 0;

        case 'FRIENDS':
          return 1;

        case 'CONTACTS':
          return 2;

        case 'NOBODY':
          return 3;

        default:
          return 0;
      }
    }

    return 0;
  }

  // ==========================================================
  // BOOLEAN PARSER
  // ==========================================================

  static bool _parseBool(
    dynamic value,
  ) {
    if (value is bool) {
      return value;
    }

    if (value is String) {
      return value.toLowerCase() == 'true';
    }

    if (value is num) {
      return value != 0;
    }

    return false;
  }

  PrivacySettings copyWith({
    int? avatarVisibility,
    int? phoneVisibility,
    int? emailVisibility,
    int? lastSeenVisibility,
    bool? readReceiptsEnabled,
    bool? findByUsername,
  }) {
    return PrivacySettings(
      avatarVisibility: avatarVisibility ?? this.avatarVisibility,
      phoneVisibility: phoneVisibility ?? this.phoneVisibility,
      emailVisibility: emailVisibility ?? this.emailVisibility,
      lastSeenVisibility: lastSeenVisibility ?? this.lastSeenVisibility,
      readReceiptsEnabled: readReceiptsEnabled ?? this.readReceiptsEnabled,
      findByUsername: findByUsername ?? this.findByUsername,
    );
  }
}

// ============================================================
// PRIVACY SETTINGS STORE
// Shared in-memory store and notifier connecting user privacy choices
// directly to Chat, Profile, and other parts of the application.
// ============================================================

/// Latest profile of the signed-in user, shared by every screen (e.g. the
/// Home greeting) so a profile edit shows up everywhere without a refetch.
///
/// Fetches are ordered by when their request STARTED: a slow response from
/// an older request can never overwrite a profile fetched after a later
/// update (e.g. the read-back inside [UserService.updateCurrentUser]).
class CurrentUserProfileStore {
  CurrentUserProfileStore._();

  static final ValueNotifier<UserProfile?> profile = ValueNotifier(null);

  static int _requestSeq = 0;
  static int _publishedSeq = 0;

  /// Call right before sending a profile request; pass the result to
  /// [publish] when it succeeds.
  static int beginFetch() => ++_requestSeq;

  static void publish(UserProfile value, int seq) {
    if (seq < _publishedSeq) return; // stale response
    _publishedSeq = seq;
    profile.value = value;
  }

  /// Greeting name: display name, else username, else null.
  static String? get displayName {
    final current = profile.value;
    if (current == null) return null;
    if (current.displayName.trim().isNotEmpty) {
      return current.displayName.trim();
    }
    if (current.username.trim().isNotEmpty) return current.username.trim();
    return null;
  }

  /// Logout / account switch: the next account must not see this profile.
  static void clear() {
    _publishedSeq = ++_requestSeq;
    profile.value = null;
  }
}

class PrivacySettingsStore {
  static PrivacySettings? _current;
  static bool _loading = false;
  static const PrivacySettingsDao _privacyDao = PrivacySettingsDao();

  static final ValueNotifier<PrivacySettings?> notifier = ValueNotifier(null);

  static PrivacySettings? get current => _current;

  /// In unknown/loading state, direct read receipts are conservatively disabled.
  static bool get readReceiptsEnabled => _current?.readReceiptsEnabled ?? false;

  static bool get isAvatarNobody => (_current?.avatarVisibility ?? 0) == 3;

  static bool get isPhoneNobody => (_current?.phoneVisibility ?? 0) == 3;

  static bool get isEmailNobody => (_current?.emailVisibility ?? 0) == 3;

  static bool get isLastSeenNobody => (_current?.lastSeenVisibility ?? 0) == 3;

  static Future<PrivacySettings?> ensureLoaded({bool force = false}) async {
    if (_current != null && !force) return _current;
    if (_loading && _current != null) return _current;
    _loading = true;

    final users = UserService();
    try {
      final userId = await users.getCurrentUserId();

      // 1. Check local SQLite cache first if in-memory is empty
      if (userId != null && userId.isNotEmpty && _current == null) {
        final cached = await _privacyDao.getSettings(userId);
        if (cached != null) {
          _current = PrivacySettings(
            avatarVisibility: cached.avatarVisibility,
            phoneVisibility: 0,
            emailVisibility: cached.emailVisibility,
            lastSeenVisibility: cached.lastSeenVisibility,
            readReceiptsEnabled: cached.readReceiptsEnabled,
            findByUsername: cached.findByUsername,
          );
          notifier.value = _current;
        }
      }

      // 2. Fetch fresh settings from network
      final settings = await users.getPrivacySettings();
      _current = settings;
      notifier.value = settings;

      // 3. Persist verified server settings to SQLite
      if (userId != null && userId.isNotEmpty) {
        await _privacyDao.upsertSettings(
          PrivacySettingsRow(
            userId: userId,
            avatarVisibility: settings.avatarVisibility,
            emailVisibility: settings.emailVisibility,
            lastSeenVisibility: settings.lastSeenVisibility,
            readReceiptsEnabled: settings.readReceiptsEnabled,
            findByUsername: settings.findByUsername,
            cachedAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      }
      return settings;
    } catch (e) {
      debugPrint('PRIVACY: Failed to load privacy settings from network: $e');
      // Network or parse failure: retain cached row if available.
      // If no cache existed, _current remains null (unknown state).
      // Temporary defaults are NEVER persisted to SQLite.
      return _current;
    } finally {
      _loading = false;
      users.dispose();
    }
  }

  static Future<void> update(PrivacySettings settings) async {
    _current = settings;
    notifier.value = settings;

    final users = UserService();
    try {
      final userId = await users.getCurrentUserId();
      if (userId != null && userId.isNotEmpty) {
        await _privacyDao.upsertSettings(
          PrivacySettingsRow(
            userId: userId,
            avatarVisibility: settings.avatarVisibility,
            emailVisibility: settings.emailVisibility,
            lastSeenVisibility: settings.lastSeenVisibility,
            readReceiptsEnabled: settings.readReceiptsEnabled,
            findByUsername: settings.findByUsername,
            cachedAt: DateTime.now().toUtc().toIso8601String(),
          ),
        );
      }
    } catch (e) {
      debugPrint('PRIVACY: Failed to persist updated settings to SQLite: $e');
    } finally {
      users.dispose();
    }
  }

  static void clear() {
    _current = null;
    notifier.value = null;
    _loading = false;
  }
}