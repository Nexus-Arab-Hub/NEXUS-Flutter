import '../app_database.dart';
import '../models/user_row.dart';

class UsersDao {
  const UsersDao();

  /// A summary response (from GetUserSummary) only fills a few fields, and
  /// the rest come back null - not "cleared". A blind replace-the-whole-row
  /// upsert would let a summary fetch erase a previously cached full
  /// profile (bio, email, counts, etc). Instead, any field the incoming
  /// row does not have is kept from the existing cached row.
  Future<void> upsertUser(UserRow user) async {
    final db = await AppDatabase.instance.database;
    final existing = await getUserById(user.id);

    if (existing == null) {
      await db.insert('users', user.toMap());
      return;
    }

    final merged = UserRow(
      id: user.id,
      username: user.username ?? existing.username,
      displayName: user.displayName ?? existing.displayName,
      phone: user.phone ?? existing.phone,
      email: user.email ?? existing.email,
      profileImageId: user.profileImageId ?? existing.profileImageId,
      bio: user.bio ?? existing.bio,
      bioStatus: user.bioStatus ?? existing.bioStatus,
      accountBadge: user.accountBadge ?? existing.accountBadge,
      friendsCount: user.friendsCount ?? existing.friendsCount,
      followersCount: user.followersCount ?? existing.followersCount,
      followingCount: user.followingCount ?? existing.followingCount,
      postsCount: user.postsCount ?? existing.postsCount,
      birthDate: user.birthDate ?? existing.birthDate,
      createdAt: user.createdAt ?? existing.createdAt,
      updatedAt: user.updatedAt ?? existing.updatedAt,
      fetchedAt: user.fetchedAt,
    );
    await db.update('users', merged.toMap(), where: 'id = ?', whereArgs: [user.id]);
  }

  /// [getUserById] for many ids in one query per 500 ids: id -> row.
  Future<Map<String, UserRow>> getUsersByIds(List<String> ids) async {
    final result = <String, UserRow>{};
    final unique = ids.where((id) => id.isNotEmpty).toSet().toList();
    if (unique.isEmpty) return result;
    final db = await AppDatabase.instance.database;
    for (var i = 0; i < unique.length; i += 500) {
      final part = unique.sublist(
        i,
        i + 500 < unique.length ? i + 500 : unique.length,
      );
      final rows = await db.query(
        'users',
        where: 'id IN (${List.filled(part.length, '?').join(',')})',
        whereArgs: part,
      );
      for (final row in rows.map(UserRow.fromMap)) {
        result[row.id] = row;
      }
    }
    return result;
  }

  Future<UserRow?> getUserById(String id) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return UserRow.fromMap(rows.first);
  }

  /// True if this user's cached profile is missing or older than [ttl].
  /// Only users.fetched_at is ever checked against a TTL in this schema.
  Future<bool> isProfileStale(String id, Duration ttl) async {
    final user = await getUserById(id);
    if (user == null) return true;
    final fetchedAt = DateTime.tryParse(user.fetchedAt);
    if (fetchedAt == null) return true;
    return DateTime.now().toUtc().difference(fetchedAt.toUtc()) > ttl;
  }
}
