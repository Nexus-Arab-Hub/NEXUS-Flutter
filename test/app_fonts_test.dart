import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/theme/app_typography.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the UI font ships with the app at every weight it uses', () async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final family = manifest.cast<Map<String, dynamic>>().singleWhere(
      (f) => f['family'] == AppTypography.sansFamily,
    );
    final fonts = (family['fonts'] as List).cast<Map<String, dynamic>>();
    expect(fonts.map((f) => f['weight']), [400, 500, 600, 700]);
    for (final font in fonts) {
      final data = await rootBundle.load(font['asset'] as String);
      expect(data.lengthInBytes, greaterThan(100000));
    }
  });
}
