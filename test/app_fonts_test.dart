import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/theme/app_fonts.dart';
import 'package:nexus/core/theme/app_typography.dart';

void main() {
  test('the UI family is registered at every weight the type scale uses', () {
    final files = AppFonts.families[AppTypography.sansFamily];
    expect(files, isNotNull);
    expect(files!.map((f) => f.weight), [400, 500, 600, 700]);
  });

  test('every file is pinned by hash and size and comes over https', () {
    for (final files in AppFonts.families.values) {
      for (final f in files) {
        expect(f.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(f.length, greaterThan(100000));
        expect(Uri.parse(f.url).scheme, 'https');
        expect(Uri.parse(f.url).host, 'fonts.gstatic.com');
      }
    }
  });

  test('without a source the catalogue hash address is used', () {
    const f = AppFontFile(400, 'abc', 1);
    expect(f.url, 'https://fonts.gstatic.com/s/a/abc.ttf');
  });
}
