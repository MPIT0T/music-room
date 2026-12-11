import 'package:music_room/data/models/friend.dart';

/// One of my devices (GET /v1/devices).
class Device {
  const Device({
    required this.id,
    required this.name,
    this.platform = 'android',
    this.online = false,
    this.current = false,
    this.signedIn = true,
  });

  final String id;
  final String name;
  final String platform;
  final bool online; // at least one socket of the device is connected
  final bool current; // the device that asked
  final bool signedIn;

  factory Device.fromJson(Map<String, dynamic> j) => Device(
    id: j['id'] as String,
    name: j['name'] as String,
    platform: j['platform'] as String? ?? 'android',
    online: j['online'] as bool? ?? false,
    current: j['current'] as bool? ?? false,
    signedIn: j['signedIn'] as bool? ?? true,
  );
}

/// A friend who may control one of my devices (GET /v1/devices/:id/delegations).
class Delegation {
  const Delegation({required this.user, this.expiresAt});

  final UserSummary user;

  /// null: until I remove it
  final DateTime? expiresAt;

  /// The server also lists the expired ones, with their date.
  bool isActiveAt(DateTime now) =>
      expiresAt == null || now.isBefore(expiresAt!);

  factory Delegation.fromJson(Map<String, dynamic> j) => Delegation(
    user: UserSummary.fromJson(j),
    expiresAt: j['expiresAt'] == null
        ? null
        : DateTime.parse(j['expiresAt'] as String),
  );
}

/// A friend's device that I may control (GET /v1/delegations).
class ControlledDevice {
  const ControlledDevice({
    required this.deviceId,
    required this.deviceName,
    required this.owner,
    this.online = false,
    this.expiresAt,
  });

  final String deviceId;
  final String deviceName;
  final UserSummary owner;
  final bool online;

  /// null: until the owner removes it
  final DateTime? expiresAt;

  factory ControlledDevice.fromJson(Map<String, dynamic> j) => ControlledDevice(
    deviceId: j['deviceId'] as String,
    deviceName: j['deviceName'] as String,
    owner: UserSummary.fromJson(j['owner'] as Map<String, dynamic>),
    online: j['online'] as bool? ?? false,
    expiresAt: j['expiresAt'] == null
        ? null
        : DateTime.parse(j['expiresAt'] as String),
  );
}
