import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/core/location_service.dart';
import 'package:music_room/core/members_service.dart';
import 'package:music_room/core/queue_service.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/room_player.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/queue_item.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/data/models/room_playback.dart';
import 'package:music_room/ui/format.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/ui/screens/room/add_track_sheet.dart';
import 'package:music_room/ui/screens/room/invite_sheet.dart';
import 'package:music_room/ui/screens/room/play_device_sheet.dart';
import 'package:music_room/ui/screens/room/room_settings_sheet.dart';
import 'package:music_room/ui/screens/room/share_control_sheet.dart';
import 'package:music_room/ui/widgets/widgets.dart';

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key, required this.roomId});

  final String roomId;

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  static const _rowHeight = 72.0; // two-line ListTile
  static const _slide = Duration(milliseconds: 200);

  final _realtime = realtimeService;
  late final StreamSubscription<RealtimeEvent> _eventsSub;
  late final RoomPlayer _player =
      RoomPlayer(queue: queueService, store: sessionStore)
        ..onTrackEnded = _onTrackEnded
        ..onError = _showMessage;
  int _lastLoad = 0;
  int _lastPlaybackLoad = 0;

  Room? _room;
  String? _ownerName;
  String? _myId; // only the owner can share the control: read once
  RoomQueue? _queue;
  RoomPlayback? _playback;
  String? _error;
  bool _isBusy = false; // a player command is in flight
  bool _deleted = false; // the room no longer exists: no request about it can succeed

  @override
  void initState() {
    super.initState();
    _realtime.subscribe(widget.roomId);
    _loadAll();
    _loadMyId();
    _eventsSub = _realtime.events.listen((e) {
      // The room is gone: leave now, reloading it would only fail with 404s
      if (e.event == 'room.changed' &&
          e.roomId == widget.roomId &&
          e.change == 'deleted') {
        _deleted = true;
        _close();
        return;
      }
      // A delegation granted or removed changes canControl (the player buttons) at once;
      // the event names a device, not a room, so every open room reloads its playback
      if ((e.event == 'room.playback' && e.roomId == widget.roomId) ||
          e.event == 'delegations.changed') {
        _loadPlayback();
      } else if (e.event == 'reconnected' ||
          (e.event == 'room.changed' && e.roomId == widget.roomId)) {
        _loadAll();
      }
    });
  }

  void _loadAll() {
    _loadRoom();
    _load();
    _loadPlayback();
  }

  @override
  void dispose() {
    // ponytail: no unsubscribe, MyRoomsScreen below shares this room and the set has no counter
    _eventsSub.cancel();
    _player.dispose();
    // Offline, the server pauses the room by itself when the socket drops
    // (nothing to release if the room was deleted)
    if (!_deleted) queueService.releasePlayback(widget.roomId).ignore();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs a user action and shows any failure in a SnackBar. True when it went through.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on QueueFailure catch (e) {
      _showMessage(e.message);
      // A refusal means the screen is out of date (delegation ended, track changed...)
      if (e.code != 'network_error' && e.code != 'rate_limited') {
        _load();
        _loadPlayback();
      }
    } on LocationFailure catch (e) {
      _showMessage(e.message);
    }
    return false;
  }

  // "lat,lng" of the phone, only in a place_time room: the others do not need it
  Future<String?> _location() async =>
      _room?.accessPolicy == AccessPolicy.placeTime.apiValue
      ? await locationService.header()
      : null;

  Future<void> _loadRoom() async {
    try {
      final room = await roomService.getRoom(widget.roomId);
      if (mounted) setState(() => _room = room);
      if (_ownerName == null) _loadOwnerName(room.ownerId);
    } on RoomFailure catch (e) {
      if (mounted && _room == null) setState(() => _error = e.message);
      // The room was deleted, or I was removed from it, while I was looking at it
      if (e.code == 'not_found' && _room != null) _close(e.message);
    }
  }

  // The room is gone: leave once, however many events and answers say so
  bool _closed = false;
  void _close([String? message]) {
    if (_closed || !mounted) return;
    _closed = true;
    if (message != null) _showMessage(message);
    context.pop();
  }

  Future<void> _loadMyId() async {
    try {
      final me = await profileService.me();
      if (mounted) setState(() => _myId = me.id);
    } on Exception {
      // ponytail: without it the share button stays hidden, no retry
    }
  }

  bool get _isOwner => _myId != null && _myId == _room?.ownerId;

  // Not the owner, and the room is not open to everyone: I can only be here by invitation
  // (a public room seen by anyone has nothing to leave)
  bool get _isInvited =>
      _myId != null && !_isOwner && _room?.visibility == 'private';

  Future<void> _playOnDevice() => showPlayDeviceSheet(
    context,
    roomId: widget.roomId,
    activeDeviceId: _playback?.activeDeviceId,
  );

  Future<void> _settings() async {
    final room = _room;
    if (room == null) return;
    final deleted = await showRoomSettingsSheet(context, room: room);
    if (!mounted) return;
    if (deleted) {
      _deleted = true;
      _close();
    } else {
      _loadRoom(); // the event also comes, but the answer is already here
    }
  }

  Future<void> _leave() async {
    final id = _myId;
    if (id == null) return;
    try {
      await membersService.remove(widget.roomId, id);
      _close();
    } on MembersFailure catch (e) {
      _showMessage(e.message);
    }
  }

  // The control belongs to the device that plays the room; before the first play, it will
  // be this one (the first owner device to press play becomes the player)
  Future<void> _shareControl() async {
    final deviceId = _playback?.activeDeviceId ?? await sessionStore.deviceId();
    if (deviceId == null || !mounted) return;
    await showShareControlSheet(
      context,
      deviceId: deviceId,
      // go, not push: the room sits above the tab bar, and pushing a route of the tab bar
      // from there fails (duplicate navigator key), see ProfileScreen which also uses go
      onAddFriend: () => context.go('/profile/friends'),
    );
  }

  // Only used to say who controls the playback: without it the line says "the owner"
  Future<void> _loadOwnerName(String ownerId) async {
    try {
      final owner = await profileService.user(ownerId);
      if (mounted) setState(() => _ownerName = owner.displayName);
    } on Exception {
      // ponytail: cosmetic, no retry
    }
  }

  // Ids of the playing and queued tracks, for the "In the room" mark of the search
  Set<String> _inRoom() => {
    ?_queue?.playing?.track.id,
    for (final item in _queue?.queue ?? const <QueueItem>[]) item.track.id,
  };

  Future<void> _loadPlayback() async {
    final load = ++_lastPlaybackLoad;
    try {
      final playback = await queueService.playback(widget.roomId);
      if (!mounted || load != _lastPlaybackLoad) return;
      setState(() => _playback = playback);
      await _player.sync(playback);
      if (mounted) setState(() {}); // playsHere may have changed
    } on QueueFailure catch (e) {
      _showMessage(e.message);
    }
  }

  // The track ended on this device: the next one starts for everybody
  void _onTrackEnded(String roomTrackId) => _run(() async {
    await queueService.skip(widget.roomId, expectedItemId: roomTrackId);
    await _load();
  });

  Future<void> _command(Future<void> Function() action) async {
    setState(() => _isBusy = true);
    await _run(action);
    if (mounted) setState(() => _isBusy = false);
  }

  Future<void> _togglePlay(PlaybackSnapshot snap) => _command(() async {
    await queueService.setPlayback(
      widget.roomId,
      playing: !snap.playing,
      position: _currentPosition(),
    );
    await _loadPlayback();
  });

  Future<void> _seek(PlaybackSnapshot snap, Duration position) =>
      _command(() async {
        await queueService.setPlayback(
          widget.roomId,
          playing: snap.playing,
          position: position,
        );
        await _loadPlayback();
      });

  // Where the track is: the real audio on the playing device, the server's count elsewhere
  Duration _currentPosition() {
    final snap = _playback?.snapshot;
    if (snap == null) return Duration.zero;
    return _player.localPosition ?? snap.positionAt(DateTime.now());
  }

  // One stream for the screen's life, so the bar does not restart at each rebuild.
  // It ticks only while the bar is on screen: the generator stops when nobody listens.
  late final Stream<Duration> _positions = _tickPositions().asBroadcastStream();

  Stream<Duration> _tickPositions() async* {
    while (true) {
      yield _currentPosition();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  Future<void> _skip() => _command(() async {
    await queueService.skip(
      widget.roomId,
      expectedItemId: _playback?.snapshot?.roomTrackId,
    );
    await _load();
    await _loadPlayback();
  });

  Future<bool> _addTrack(QueueTrack track) => _run(() async {
    await queueService.addTrack(
      widget.roomId,
      track.id,
      location: await _location(),
    );
    await _load();
  });

  Future<void> _load() async {
    final load = ++_lastLoad;
    try {
      final queue = await queueService.queue(widget.roomId);
      if (!mounted || load != _lastLoad) return;
      setState(() {
        _queue = queue;
        _error = null;
      });
    } on QueueFailure catch (e) {
      if (mounted && load == _lastLoad) setState(() => _error = e.message);
    }
  }

  Future<void> _toggleVote(QueueItem item) => _run(() async {
    final location = await _location();
    if (item.myVote) {
      await queueService.unvote(widget.roomId, item.id, location: location);
    } else {
      await queueService.vote(widget.roomId, item.id, location: location);
    }
    await _load();
  });

  // Who can vote, told before the user tries
  String? _rule() {
    final room = _room;
    if (room == null) return null;
    if (room.accessPolicy == AccessPolicy.invited.apiValue) {
      return 'Only invited members can vote.';
    }
    if (room.accessPolicy == AccessPolicy.placeTime.apiValue &&
        room.windowStart != null &&
        room.windowEnd != null) {
      final l = MaterialLocalizations.of(context);
      String format(DateTime d) {
        final local = d.toLocal();
        return '${l.formatMediumDate(local)} '
            '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
      }

      return 'Votes count within ${room.placeRadius} m of the place, '
          'from ${format(room.windowStart!)} to ${format(room.windowEnd!)}.';
    }
    return null;
  }

  // "Artist · 3:12"
  String _artistLine(QueueTrack track) => track.durationMs == null
      ? track.artist
      : '${track.artist} · '
            '${formatDuration(Duration(milliseconds: track.durationMs!))}';

  Widget _nowPlaying() {
    final tt = Theme.of(context).textTheme;
    final queue = _queue!;
    final playback = _playback;
    final snap = playback?.snapshot;
    final canControl = playback?.canControl ?? false;
    final item = queue.playing;

    final String status;
    if (snap == null) {
      status = 'Nothing is playing';
    } else if (_player.playsHere) {
      status = snap.playing ? 'Playing on this device' : 'Paused';
    } else {
      status = snap.playing ? 'Playing on another device' : 'Paused';
    }

    final durationMs = item?.track.durationMs;
    final controller = canControl
        ? 'You control the playback.'
        : 'Only ${_ownerName ?? 'the room owner'} and the friends they chose '
              'control the playback.';

    final tile = ListTile(
      leading: item == null
          ? const Icon(Icons.graphic_eq)
          : SizedBox(
              width: 48,
              child: AppTrackCover(imageUrl: item.track.coverUrl, iconSize: 24),
            ),
      title: Text(item?.track.title ?? status, style: tt.titleMedium),
      subtitle: Text(item == null ? '' : '${item.track.artist} · $status'),
      trailing: !canControl
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (snap != null)
                  IconButton(
                    tooltip: snap.playing ? 'Pause' : 'Play',
                    icon: Icon(snap.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: _isBusy ? null : () => _togglePlay(snap),
                  ),
                IconButton(
                  tooltip: snap == null ? 'Start' : 'Next track',
                  icon: const Icon(Icons.skip_next),
                  onPressed: _isBusy || (snap == null && queue.queue.isEmpty)
                      ? null
                      : _skip,
                ),
              ],
            ),
    );

    return Column(
      children: [
        tile,
        if (snap != null && durationMs != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.screen),
            child: AppPlayerProgress(
              position: _positions,
              duration: Duration(milliseconds: durationMs),
              // Whoever controls the playback can move the bar
              onSeek: canControl ? (position) => _seek(snap, position) : null,
            ),
          ),
        if (playback != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: Text(controller),
          ),
      ],
    );
  }

  // Circle with the vote count; filled when I voted. Tap = vote / unvote.
  Widget _voteButton(QueueItem item) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => _toggleVote(item),
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: item.myVote ? cs.primary : null,
          border: Border.all(color: item.myVote ? cs.primary : cs.outline),
        ),
        child: Text(
          '${item.votes}',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: item.myVote ? cs.onPrimary : null),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final queue = _queue;
    return Scaffold(
      appBar: AppBar(
        title: Text(_room?.name ?? 'Room'),
        actions: [
          // Inviting only matters when the room is private or votes are for the invited
          if (_isOwner &&
              (_room!.visibility == RoomVisibility.private.name ||
                  _room!.accessPolicy == AccessPolicy.invited.apiValue))
            IconButton(
              tooltip: 'Invite people',
              icon: const Icon(Icons.group_add_outlined),
              onPressed: () => showInviteSheet(context, roomId: widget.roomId),
            ),
          if (_isOwner)
            IconButton(
              tooltip: 'Share control',
              icon: const Icon(Icons.settings_remote_outlined),
              onPressed: _shareControl,
            ),
          if (_isOwner)
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(
                  onTap: _playOnDevice,
                  child: const Text('Play on another device'),
                ),
                PopupMenuItem(
                  onTap: _settings,
                  child: const Text('Room settings'),
                ),
              ],
            )
          else if (_isInvited)
            PopupMenuButton<void>(
              itemBuilder: (_) => [
                PopupMenuItem(onTap: _leave, child: const Text('Leave room')),
              ],
            ),
        ],
      ),
      floatingActionButton: queue == null
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Add a track'),
              onPressed: () =>
                  showAddTrackSheet(context, onAdd: _addTrack, inRoom: _inRoom),
            ),
      body: queue == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text(_error!),
            )
          : Column(
              children: [
                if (_rule() != null)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.info_outline),
                    title: Text(_rule()!),
                  ),
                _nowPlaying(),
                const Divider(height: 1),
                if (queue.queue.isEmpty)
                  const ListTile(title: Text('No track in the queue yet.')),
                // Rows have a fixed height, so a row's top is index * _rowHeight:
                // AnimatedPositioned slides it to its new rank, however far it moves.
                // The key keeps the same widget for the same track between two lists.
                Expanded(
                  child: SingleChildScrollView(
                    child: SizedBox(
                      // Room under the last row for the add button
                      height: queue.queue.length * _rowHeight + 88,
                      child: Stack(
                        children: [
                          for (var i = 0; i < queue.queue.length; i++)
                            AnimatedPositioned(
                              key: ValueKey(queue.queue[i].id),
                              duration: _slide,
                              curve: Curves.easeOut,
                              top: i * _rowHeight,
                              left: 0,
                              right: 0,
                              height: _rowHeight,
                              child: ListTile(
                                leading: SizedBox(
                                  width: 48,
                                  child: AppTrackCover(
                                    imageUrl: queue.queue[i].track.coverUrl,
                                    iconSize: 24,
                                  ),
                                ),
                                title: Text(queue.queue[i].track.title),
                                subtitle: Text(
                                  _artistLine(queue.queue[i].track),
                                ),
                                trailing: _voteButton(queue.queue[i]),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
