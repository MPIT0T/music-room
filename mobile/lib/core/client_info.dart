import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Header carrying [buildUserAgent]: browsers do not let a page set User-Agent.
const userAgentHeader = kIsWeb ? 'x-client' : 'user-agent';

/// What the API logger reads on every request and socket (contract v1.4, subject V.6:
/// platform, device and app version): `MusicRoom/<version> (<platform>; <model>)`.
Future<String> buildUserAgent() async {
  if (kIsWeb) {
    return formatUserAgent(await _webVersion(), 'web', await deviceModelName());
  }
  final devices = DeviceInfoPlugin();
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

/// What tells this device apart in "My devices": its model, or the browser (in the logs too).
Future<String> deviceModelName() async {
  final devices = DeviceInfoPlugin();
  if (kIsWeb) {
    final web = await devices.webBrowserInfo;
    final browser = web.browserName.name;
    return '${browser[0].toUpperCase()}${browser.substring(1)} on ${web.platform ?? 'web'}';
  }
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return (await devices.iosInfo).utsname.machine;
  }
  final android = await devices.androidInfo;
  return '${android.manufacturer} ${android.model}';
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
