import 'dart:async';

import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/devices/devices_service.dart';

/// Tells when a friend's delegation to me runs out: the server sends nothing at that moment.
class DelegationWatcher {
  DelegationWatcher({
    required this.devices,
    required Stream<RealtimeEvent> events,
    required this.onExpired,
  }) {
    _sub = events
        .where(
          (e) => e.event == 'delegations.changed' || e.event == 'reconnected',
        )
        .listen((_) => _arm());
    _arm();
  }

  final DevicesService devices;
  final void Function(ControlledDevice device) onExpired;

  late final StreamSubscription<RealtimeEvent> _sub;
  Timer? _timer;
  int _lastArm = 0;
  // Told once, even if the server's clock is a little behind and still lists it
  final _told = <(String, DateTime)>{};

  // Waits for the delegation that ends first
  Future<void> _arm() async {
    final arm = ++_lastArm;
    final List<ControlledDevice> list;
    try {
      list = await devices.controllable();
    } on DevicesFailure {
      return; // the next event or reconnection tries again
    }
    if (arm != _lastArm) return;
    _timer?.cancel();
    final ending =
        list
            .where(
              (d) =>
                  d.expiresAt != null &&
                  !_told.contains((d.deviceId, d.expiresAt!)),
            )
            .toList()
          ..sort((a, b) => a.expiresAt!.compareTo(b.expiresAt!));
    if (ending.isEmpty) return;
    final next = ending.first;
    final wait = next.expiresAt!.difference(DateTime.now());
    // A browser timer cannot wait more than 24 days: look again tomorrow
    if (wait > const Duration(days: 1)) {
      _timer = Timer(const Duration(days: 1), _arm);
      return;
    }
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _told.add((next.deviceId, next.expiresAt!));
      onExpired(next);
      _arm();
    });
  }

  void dispose() {
    _lastArm++;
    _timer?.cancel();
    _sub.cancel();
  }
}
