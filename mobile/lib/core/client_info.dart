import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Header carrying [buildUserAgent]: browsers do not let a page set User-Agent.
const userAgentHeader = kIsWeb ? 'x-client' : 'user-agent';

/// What the API logger reads on every request and socket (contract v1.4, subject V.6:
/// platform, device and app version): `MusicRoom/<version> (<platform>; <model>)`.
Future<String> buildUserAgent() async {
  final devices = DeviceInfoPlugin();
  if (kIsWeb) {
    final browser = (await devices.webBrowserInfo).userAgent ?? '';
    return formatUserAgent(await _webVersion(), 'web', browserModel(browser));
  }
  final version = (await PackageInfo.fromPlatform()).version;
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return formatUserAgent(
      version,
      'ios',
      (await devices.iosInfo).utsname.machine,
    );
  }
  return formatUserAgent(version, 'android', (await devices.androidInfo).model);
}

// On web the version is downloaded (version.json) and every request waits for it:
// a slow or failed download must not block the app
Future<String> _webVersion() async {
  try {
    final info = await PackageInfo.fromPlatform().timeout(
      const Duration(seconds: 3),
    );
    return info.version;
  } catch (_) {
    return '';
  }
}

/// "Chrome 142 on Linux" from the browser's own User-Agent. The order matters: Edge and
/// Opera also claim to be Chrome, Chrome to be Safari, Android to be Linux.
@visibleForTesting
String browserModel(String userAgent) {
  const browsers = {
    'Firefox': r'(?:Firefox|FxiOS)/(\d+)',
    'Samsung Internet': r'SamsungBrowser/(\d+)',
    'Opera': r'OPR/(\d+)',
    'Edge': r'Edg(?:e|A|iOS)?/(\d+)',
    'Chrome': r'(?:Chrome|CriOS)/(\d+)',
    'Safari': r'Version/(\d+).*Safari/',
  };
  const systems = {
    'Android': 'Android',
    'iPhone': 'iPhone',
    'iPad': 'iPad',
    'Windows': 'Windows',
    'Mac OS X': 'macOS',
    'CrOS': 'ChromeOS',
    'Linux': 'Linux',
  };
  var browser = 'Unknown browser';
  for (final MapEntry(key: name, value: pattern) in browsers.entries) {
    final match = RegExp(pattern).firstMatch(userAgent);
    if (match == null) continue;
    browser = '$name ${match[1]}';
    break;
  }
  for (final MapEntry(key: marker, value: name) in systems.entries) {
    if (userAgent.contains(marker)) return '$browser on $name';
  }
  return browser;
}

/// Pure formatting, tested on its own. Characters that would break the API's parser
/// (`(`, `)`, `;`, spaces in the version, control characters) are replaced.
@visibleForTesting
String formatUserAgent(String version, String platform, String model) {
  String clean(String value) => String.fromCharCodes(
    value.codeUnits.map((c) => c < 32 || '();'.codeUnits.contains(c) ? 32 : c),
  ).trim();
  final safeVersion = clean(version).replaceAll(' ', '');
  final safeModel = clean(model);
  return 'MusicRoom/${safeVersion.isEmpty ? '0' : safeVersion} '
      '($platform; ${safeModel.isEmpty ? 'unknown' : safeModel})';
}
