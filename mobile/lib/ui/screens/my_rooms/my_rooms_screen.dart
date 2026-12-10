import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_room/ui/widgets/widgets.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:go_router/go_router.dart';

class MyRoomsScreen extends StatefulWidget {
  const MyRoomsScreen({super.key, this.service, this.profile});

  final RoomService? service;
  final ProfileService? profile;

  @override
  State<MyRoomsScreen> createState() => _MyRoomsScreenState();
}

class _MyRoomsScreenState extends State<MyRoomsScreen> {
  late final RoomService _service = widget.service ?? roomService;
  late final ProfileService _profile = widget.profile ?? profileService;
  String? _myId; // read once: a reload follows every room event

  final _realtime = realtimeService;
  late final StreamSubscription<RealtimeEvent> _eventsSub;
  late final StreamSubscription<void> _createdSub;
  Timer? _reloadTimer;
  int _lastLoad = 0;

  List<Room> _rooms = [];
  bool _loaded =
      false; // the empty message must not flash before the first answer
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    // rooms.changed: a room was created, deleted, or turned public or private
    _eventsSub = _realtime.events
        .where(
          (e) =>
              e.event == 'room.changed' ||
              e.event == 'rooms.changed' ||
              e.event == 'reconnected',
        )
        .listen((_) => _scheduleReload());
    _createdSub = _service.created.listen((_) => _scheduleReload());
  }

  @override
  void dispose() {
    for (final room in _rooms) {
      _realtime.unsubscribe(room.id);
    }
    _eventsSub.cancel();
    _createdSub.cancel();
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
      final visible = await _service.listRoom();
      _myId ??= (await _profile.me()).id;
      // A newer request was sent meanwhile: its answer is the one to keep
      if (!mounted || load != _lastLoad) return;
      // The API also returns the public rooms of the others: they are in Discover
      final rooms = visible
          .where((r) => r.ownerId == _myId || r.visibility != 'public')
          .toList();
      final ids = rooms.map((room) => room.id).toSet();
      final removed = _rooms.map((room) => room.id).toSet().difference(ids);
      setState(() {
        _rooms = rooms;
        _loaded = true;
        _error = null;
      });
      removed.forEach(_realtime.unsubscribe);
      ids.forEach(_realtime.subscribe);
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
        title: Text("My rooms", style: tt.titleLarge),
        actions: [
          AppCreateRoomButton(),
          const SizedBox(width: Space.sm),
        ],
      ),
      body: AppScreenBody(
        scrollable: false,
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            if (_error != null) ...[
              Text(_error!),
              const SizedBox(height: Space.md),
            ],
            // Pull to refresh: being invited to a room sends no event to the invited
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: _loaded && _rooms.isEmpty
                    // A list, so the pull also works on the empty state
                    ? ListView(
                        children: const [
                          SizedBox(height: Space.xl),
                          Center(
                            child: Text('No room yet. Create your first one!'),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        itemCount: _rooms.length,
                        itemBuilder: (context, index) => AppRoomCard(
                          room: _rooms[index],
                          onTap: () =>
                              context.push('/rooms/${_rooms[index].id}'),
                        ),
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: Space.cardGap),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
