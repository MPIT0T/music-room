import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The User-Agent the API logger reads on every request (subject V.6:
/// platform, device and app version): `MusicRoom/<version> (<platform>; <model>)`.
/// Null on web: browsers do not let a page set User-Agent.
Future<String?> buildUserAgent() async {
  if (kIsWeb) return null;
  final version = (await PackageInfo.fromPlatform()).version;
  final devices = DeviceInfoPlugin();
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    return _formatUserAgent(
      version,
      'ios',
      (await devices.iosInfo).utsname.machine,
    );
  }
  return _formatUserAgent(
    version,
    'android',
    (await devices.androidInfo).model,
  );
}

/// Characters that would break the API's parser
/// (`(`, `)`, `;`, spaces in the version, control characters) are replaced.
String _formatUserAgent(String version, String platform, String model) {
  String clean(String value) => String.fromCharCodes(
    value.codeUnits.map((c) => c < 32 || '();'.codeUnits.contains(c) ? 32 : c),
  ).trim();
  final safeVersion = clean(version).replaceAll(' ', '');
  final safeModel = clean(model);
  return 'MusicRoom/${safeVersion.isEmpty ? '0' : safeVersion} '
      '($platform; ${safeModel.isEmpty ? 'unknown' : safeModel})';
}
