import 'package:music_room/data/models/friend.dart';

/// One of my devices (GET /v1/devices).
class Device {
  const Device({required this.id, required this.name});

  final String id;
  final String name;

  factory Device.fromJson(Map<String, dynamic> j) =>
      Device(id: j['id'] as String, name: j['name'] as String);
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
