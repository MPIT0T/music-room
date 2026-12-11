import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/core/beacon_scanner.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/ui/widgets/widgets.dart';

/// Public rooms of the others, and above them the rooms whose beacon the phone hears.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    this.service,
    this.profile,
    this.scanBeacons = scanBeaconMinors,
  });

  final RoomService? service;
  final ProfileService? profile;

  /// Bluetooth scan, swapped in tests (no Bluetooth there)
  final Future<Set<int>> Function() scanBeacons;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  late final RoomService _service = widget.service ?? roomService;
  late final ProfileService _profile = widget.profile ?? profileService;

  late final StreamSubscription<RealtimeEvent> _eventsSub;
  Timer? _reloadTimer;
  int _lastLoad = 0;

  List<Room>? _rooms; // null until the first answer
  String? _error;

  // iBeacon scan, Android only
  List<Room> _nearby = [];
  bool _scanning = false;
  bool _scanAsked =
      false; // the automatic scan stays silent when it finds nothing
  String? _scanError;

  @override
  void initState() {
    super.initState();
    _load();
    if (!kIsWeb) {
      _scanning = true;
      _runScan();
    }
    // A public room created, deleted, or turned public or private by anyone
    _eventsSub = realtimeService.events
        .where((e) => e.event == 'rooms.changed' || e.event == 'reconnected')
        .listen((_) => _scheduleReload());
  }

  @override
  void dispose() {
    _eventsSub.cancel();
    _reloadTimer?.cancel();
    super.dispose();
  }

  // A burst of events ends in a single GET
  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 300), _load);
  }

  Future<void> _load() async {
    final load = ++_lastLoad;
    try {
      final rooms = await _service.listRoom();
      final me = await _profile.me();
      // A newer request was sent meanwhile: its answer is the one to keep
      if (!mounted || load != _lastLoad) return;
      // The API also returns the caller's private rooms, and my own rooms have their own
      // tab: Discover shows the public rooms of the others only
      setState(() {
        _rooms = rooms
            .where((r) => r.visibility == 'public' && r.ownerId != me.id)
            .toList();
        _error = null;
      });
    } on RoomFailure catch (e) {
      if (mounted && load == _lastLoad) setState(() => _error = e.message);
    } on ProfileFailure catch (e) {
      if (mounted && load == _lastLoad) setState(() => _error = e.message);
    }
  }

  // Listens for the beacons around, then asks the API which public room each one is
  Future<void> _scan() async {
    if (kIsWeb || _scanning) return;
    setState(() {
      _scanning = true;
      _scanAsked = true;
      _scanError = null;
    });
    await _runScan();
  }

  Future<void> _runScan() async {
    try {
      final minors = await widget.scanBeacons();
      final rooms = await Future.wait(minors.map(_service.findByBeacon));
      if (mounted) setState(() => _nearby = rooms.nonNulls.toList());
    } on RoomFailure catch (e) {
      if (mounted) setState(() => _scanError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _scanError =
              'Turn on Bluetooth and allow location to find rooms nearby.',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _refresh() => Future.wait([_load(), _scan()]);

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text("Discover", style: tt.titleLarge),
        actions: [
          if (!kIsWeb)
            IconButton(
              icon: const Icon(Icons.bluetooth_searching),
              tooltip: 'Find rooms nearby',
              onPressed: _scanning ? null : _scan,
            ),
          AppCreateRoomButton(),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(onRefresh: _refresh, child: _body()),
      ),
    );
  }

  Widget _body() {
    final rooms = _rooms;
    if (rooms == null && _error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // Always scrollable, so pull-to-refresh also works on the empty and error states
    return ListView(
      padding: const EdgeInsets.all(Space.screen),
      children: [
        ..._nearbySection(),
        if (rooms == null || rooms.isEmpty) ...[
          const SizedBox(height: Space.xl),
          Text(
            _error ?? 'No public room yet. Create the first one!',
            textAlign: TextAlign.center,
          ),
          if (_error != null)
            TextButton(onPressed: _load, child: const Text('Retry')),
        ] else
          for (final (i, room) in rooms.indexed) ...[
            if (i > 0) const SizedBox(height: Space.cardGap),
            _card(room),
          ],
      ],
    );
  }

  // Shown while scanning, after a scan error, when a beacon was heard, or to answer a
  // scan the user asked for
  List<Widget> _nearbySection() {
    final nothing = !_scanning && _scanError == null && _nearby.isEmpty;
    if (nothing && !_scanAsked) return const [];
    final tt = Theme.of(context).textTheme;
    return [
      Text('Nearby', style: tt.titleMedium),
      const SizedBox(height: Space.sm),
      if (_scanning) const LinearProgressIndicator(),
      if (_scanError != null) Text(_scanError!),
      if (nothing) const Text('No room found nearby.'),
      for (final room in _nearby) ...[
        _card(room),
        const SizedBox(height: Space.cardGap),
      ],
      const SizedBox(height: Space.lg),
      Text('Public rooms', style: tt.titleMedium),
      const SizedBox(height: Space.sm),
    ];
  }

  Widget _card(Room room) =>
      AppRoomCard(room: room, onTap: () => context.push('/rooms/${room.id}'));
}
