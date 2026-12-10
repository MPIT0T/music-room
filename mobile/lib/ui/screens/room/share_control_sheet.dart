import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/friends/friends_service.dart';
import 'package:music_room/ui/theme/tokens.dart';

/// Lets the owner choose which friends control the playback of [deviceId], the device
/// that plays the room, and for how long. The control belongs to the device, not to the
/// room: it holds for every room this device plays. A friend can only be picked once the
/// friendship is accepted, so [onAddFriend] opens the place where requests are sent.
Future<void> showShareControlSheet(
  BuildContext context, {
  required String deviceId,
  required VoidCallback onAddFriend,
  DevicesService? devices,
  FriendsService? friends,
  Stream<RealtimeEvent>? events,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ShareControlSheet(
    deviceId: deviceId,
    onAddFriend: onAddFriend,
    devices: devices,
    friends: friends,
    events: events,
  ),
);

class _ShareControlSheet extends StatefulWidget {
  const _ShareControlSheet({
    required this.deviceId,
    required this.onAddFriend,
    this.devices,
    this.friends,
    this.events,
  });

  final String deviceId;
  final VoidCallback onAddFriend;
  final DevicesService? devices;
  final FriendsService? friends;
  final Stream<RealtimeEvent>? events;

  @override
  State<_ShareControlSheet> createState() => _ShareControlSheetState();
}

enum _Length { hour, day, forever, custom }

class _ShareControlSheetState extends State<_ShareControlSheet> {
  DevicesService get _devices => widget.devices ?? devicesService;
  FriendsService get _friends => widget.friends ?? friendsService;

  late final StreamSubscription<RealtimeEvent> _eventsSub;
  String? _deviceName;
  List<UserSummary> _friendList = [];
  // userId -> end of the delegation (null: until removed); only the live ones
  Map<String, DateTime?> _granted = {};
  final _busy = <String>{}; // friends whose switch was just pressed
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    // A grant or a removal, from here or from the friend's side: the switches follow
    _eventsSub = (widget.events ?? realtimeService.events)
        .where(
          (e) => e.event == 'delegations.changed' || e.event == 'reconnected',
        )
        .listen((_) => _refreshGranted());
  }

  @override
  void dispose() {
    _eventsSub.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // One after the other: a failure then reaches the catch below as itself
      final devices = await _devices.list();
      final friends = await _friends.list();
      final granted = await _fetchGranted();
      if (!mounted) return;
      setState(() {
        _deviceName = devices
            .where((d) => d.id == widget.deviceId)
            .map((d) => d.name)
            .firstOrNull;
        _friendList = friends;
        _granted = granted;
        _error = null;
      });
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FriendsFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Map<String, DateTime?>> _fetchGranted() async {
    final now = DateTime.now();
    final all = await _devices.delegations(widget.deviceId);
    return {
      for (final d in all)
        if (d.isActiveAt(now)) d.user.userId: d.expiresAt,
    };
  }

  Future<void> _refreshGranted() async {
    try {
      final granted = await _fetchGranted();
      if (mounted) setState(() => _granted = granted);
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  /// Asks for how long. Null: cancelled; a record with a null [end]: until removed.
  Future<({DateTime? end})?> _chooseEnd() async {
    final length = await showDialog<_Length>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Give control for'),
        children: [
          for (final (value, label) in const [
            (_Length.hour, '1 hour'),
            (_Length.day, '24 hours'),
            (_Length.forever, 'Until I remove it'),
            (_Length.custom, 'Pick a date and time...'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, value),
              child: Text(label),
            ),
        ],
      ),
    );
    if (length == null || !mounted) return null;
    final now = DateTime.now();
    switch (length) {
      case _Length.hour:
        return (end: now.add(const Duration(hours: 1)));
      case _Length.day:
        return (end: now.add(const Duration(hours: 24)));
      case _Length.forever:
        return (end: null);
      case _Length.custom:
        final date = await showDatePicker(
          context: context,
          initialDate: now,
          firstDate: now,
          lastDate: now.add(const Duration(days: 365)),
        );
        if (date == null || !mounted) return null;
        final time = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(
            now.add(const Duration(hours: 1)),
          ),
        );
        if (time == null || !mounted) return null;
        final end = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        if (!end.isAfter(now)) {
          setState(() => _error = 'Pick an end date in the future.');
          return null;
        }
        return (end: end);
    }
  }

  // Also changes the end of a control already given: the server replaces it
  Future<void> _grant(UserSummary friend) async {
    final choice = await _chooseEnd();
    if (choice == null) return;
    await _run(
      friend,
      () =>
          _devices.grant(widget.deviceId, friend.userId, expiresAt: choice.end),
    );
  }

  Future<void> _revoke(UserSummary friend) =>
      _run(friend, () => _devices.revoke(widget.deviceId, friend.userId));

  Future<void> _run(UserSummary friend, Future<void> Function() action) async {
    setState(() {
      _busy.add(friend.userId);
      _error = null;
    });
    try {
      await action();
      await _refreshGranted();
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(friend.userId));
    }
  }

  String _until(DateTime? end) {
    if (end == null) return 'Until you remove it';
    final l = MaterialLocalizations.of(context);
    final local = end.toLocal();
    return 'Until ${l.formatMediumDate(local)} '
        '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.symmetric(horizontal: Space.screen),
                children: [
                  Text('Share control', style: tt.titleLarge),
                  const SizedBox(height: Space.sm),
                  Text(
                    'On ${_deviceName ?? 'this device'}. The friends you pick can '
                    'play, pause and skip the tracks of your rooms while this device '
                    'plays them. They do not get the sound.',
                    style: tt.bodyMedium,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: Space.sm),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: Space.lg),
                  if (_friendList.isEmpty)
                    const Text('You have no friends yet.'),
                  for (final friend in _friendList)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        child: Text(friend.displayName.characters.first),
                      ),
                      title: Text(friend.displayName),
                      subtitle: _granted.containsKey(friend.userId)
                          ? Text(_until(_granted[friend.userId]))
                          : null,
                      // The tile asks for a duration: to give the control, or to change it
                      onTap: _busy.contains(friend.userId)
                          ? null
                          : () => _grant(friend),
                      trailing: Switch(
                        value: _granted.containsKey(friend.userId),
                        onChanged: _busy.contains(friend.userId)
                            ? null
                            : (on) => on ? _grant(friend) : _revoke(friend),
                      ),
                    ),
                  const SizedBox(height: Space.sm),
                  TextButton.icon(
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Add a friend'),
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onAddFriend();
                    },
                  ),
                ],
              ),
      ),
    );
  }
}
