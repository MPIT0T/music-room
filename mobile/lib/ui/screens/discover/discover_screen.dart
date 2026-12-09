import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/ui/widgets/widgets.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key, this.service, this.profile});

  final RoomService? service;
  final ProfileService? profile;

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

  @override
  void initState() {
    super.initState();
    _load();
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

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text("Discover", style: tt.titleLarge),
        actions: [
          AppCreateRoomButton(),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(onRefresh: _load, child: _body()),
      ),
    );
  }

  Widget _body() {
    final rooms = _rooms;
    if (rooms == null && _error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // Always scrollable, so pull-to-refresh also works on the empty and error states
    if (rooms == null || rooms.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(Space.screen),
        children: [
          const SizedBox(height: Space.xl),
          Text(
            _error ?? 'No public room yet. Create the first one!',
            textAlign: TextAlign.center,
          ),
          if (_error != null)
            TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(Space.screen),
      itemCount: rooms.length,
      itemBuilder: (context, i) => AppRoomCard(
        room: rooms[i],
        onTap: () => context.push('/rooms/${rooms[i].id}'),
      ),
      separatorBuilder: (_, _) => const SizedBox(height: Space.cardGap),
    );
  }
}
