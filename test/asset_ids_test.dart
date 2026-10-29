import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/local_storage/models/user_row.dart';
import 'package:nexus/services/asset_ids.dart';
import 'package:nexus/services/user_service.dart';

void main() {
  const realId = '872e382e-a284-431d-b480-5b17d72540b9';

  group('normalizeAssetId', () {
    test('the nil UUID means "no photo"', () {
      expect(normalizeAssetId(nilAssetId), '');
      expect(normalizeAssetId('  $nilAssetId '), '');
    });

    test('missing values mean "no photo"', () {
      expect(normalizeAssetId(null), '');
      expect(normalizeAssetId(''), '');
      expect(normalizeAssetId('   '), '');
    });

    test('a real id is kept, trimmed', () {
      expect(normalizeAssetId(realId), realId);
      expect(normalizeAssetId(' $realId '), realId);
    });
  });

  group('UserProfile', () {
    test('fromJson turns the nil profile_image_id into no photo', () {
      final user = UserProfile.fromJson({
        'id': 'u1',
        'profile_image_id': nilAssetId,
      });
      expect(user.profileImageId, isEmpty);
    });

    test('fromJson keeps a real profile_image_id', () {
      final user = UserProfile.fromJson({
        'id': 'u1',
        'profile_image_id': realId,
      });
      expect(user.profileImageId, realId);
    });

    test('fromRow ignores a nil id cached by an older app version', () {
      final user = UserProfile.fromRow(UserRow(
        id: 'u1',
        profileImageId: nilAssetId,
        fetchedAt: DateTime.utc(2026, 10, 27).toIso8601String(),
      ));
      expect(user.profileImageId, isEmpty);
    });
  });
}
