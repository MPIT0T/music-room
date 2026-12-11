import 'package:flutter_test/flutter_test.dart';
import 'package:music_room/core/client_info.dart';

// Same pattern as parseUserAgent in backend/src/logger.js
final apiPattern = RegExp(
  r'^MusicRoom/([^\s()]+) \((android|ios|web); ([^)]+)\)',
);

void main() {
  test('the User-Agent matches what the API logger parses', () {
    final ua = formatUserAgent('1.0.0', 'android', 'Pixel 7');

    expect(ua, 'MusicRoom/1.0.0 (android; Pixel 7)');
    final match = apiPattern.firstMatch(ua)!;
    expect([match[1], match[2], match[3]], ['1.0.0', 'android', 'Pixel 7']);
  });

  test('characters that would break the format are neutralized', () {
    final ua = formatUserAgent('1.0 beta', 'android', 'Evil); x (y\n');

    expect(apiPattern.hasMatch(ua), isTrue);
    expect(ua, isNot(contains('\n')));
    expect(apiPattern.firstMatch(ua)![1], '1.0beta');
  });

  test('the web app is described by its browser and system', () {
    const webkit = 'AppleWebKit/537.36 (KHTML, like Gecko)';
    const models = {
      'Mozilla/5.0 (X11; Linux x86_64) $webkit Chrome/142.0.0.0 Safari/537.36':
          'Chrome 142 on Linux',
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) $webkit Chrome/142.0.0.0 Safari/537.36 Edg/141.0.0.0':
          'Edge 141 on Windows',
      'Mozilla/5.0 (X11; Ubuntu; Linux x86_64; rv:145.0) Gecko/20100101 Firefox/145.0':
          'Firefox 145 on Linux',
      'Mozilla/5.0 (Linux; Android 10; K) $webkit Chrome/142.0.0.0 Mobile Safari/537.36':
          'Chrome 142 on Android',
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1':
          'Safari 18 on iPhone',
      '': 'Unknown browser',
    };

    models.forEach((browser, model) {
      expect(browserModel(browser), model);
      final ua = formatUserAgent('1.0.0', 'web', browserModel(browser));
      expect(apiPattern.firstMatch(ua)![3], model);
    });
  });

  test('empty values still give a parsable header', () {
    expect(apiPattern.hasMatch(formatUserAgent('', 'ios', '')), isTrue);
  });
}
