/// The user-service sends the all-zero UUID as profile_image_id for users
/// without a photo. It names no asset: requesting it only earns a 404.
const String nilAssetId = '00000000-0000-0000-0000-000000000000';

/// [raw] as a trimmed asset id, or '' when it is missing or the nil UUID.
String normalizeAssetId(Object? raw) {
  final id = (raw ?? '').toString().trim();
  return id == nilAssetId ? '' : id;
}
