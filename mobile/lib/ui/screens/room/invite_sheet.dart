import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/members_service.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/friends/friends_service.dart';
import 'package:music_room/ui/theme/tokens.dart';

/// Lets the owner invite people to the room and remove them. Anyone can be invited, friend
/// or not: the friends are suggested, the others are found by name. The invited people see
/// a private room, and vote when the room is limited to the invited.
Future<void> showInviteSheet(
  BuildContext context, {
  required String roomId,
  MembersService? members,
  FriendsService? friends,
  Stream<RealtimeEvent>? events,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _InviteSheet(
    roomId: roomId,
    members: members,
    friends: friends,
    events: events,
  ),
);

class _InviteSheet extends StatefulWidget {
  const _InviteSheet({
    required this.roomId,
    this.members,
    this.friends,
    this.events,
  });

  final String roomId;
  final MembersService? members;
  final FriendsService? friends;
  final Stream<RealtimeEvent>? events;

  @override
  State<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends State<_InviteSheet> {
  MembersService get _members => widget.members ?? membersService;
  FriendsService get _friends => widget.friends ?? friendsService;

  late final StreamSubscription<RealtimeEvent> _eventsSub;
  final _query = TextEditingController();
  Timer? _debounce;
  int _searchId = 0;

  List<UserSummary> _invited = [];
  List<UserSummary> _friendList = [];
  List<SearchResult> _results = [];
  final _busy = <String>{}; // people whose button was just pressed
  bool _loading = true;
  bool _searching = false; // a search is typed or on its way
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    // An invitation or a removal, from here or from another device of mine
    _eventsSub = (widget.events ?? realtimeService.events)
        .where(
          (e) =>
              (e.event == 'room.changed' && e.roomId == widget.roomId) ||
              e.event == 'reconnected',
        )
        .listen((_) => _refreshInvited());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _eventsSub.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // One after the other: a failure then reaches the catch below as itself
      final invited = await _members.members(widget.roomId);
      final friends = await _friends.list();
      if (!mounted) return;
      setState(() {
        _invited = invited;
        _friendList = friends;
        _error = null;
      });
    } on MembersFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FriendsFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refreshInvited() async {
    try {
      final invited = await _members.members(widget.roomId);
      if (mounted) setState(() => _invited = invited);
    } on MembersFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  // The search route allows 30 calls a minute: wait for a pause in typing
  void _onQueryChanged(String text) {
    _debounce?.cancel();
    _searchId++; // an answer still on its way is for an older text
    if (text.trim().isEmpty) {
      setState(() {
        _results = [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 400), _search);
  }

  Future<void> _search() async {
    final id = _searchId;
    try {
      final results = await _friends.search(_query.text.trim());
      if (mounted && id == _searchId) {
        setState(() {
          _results = results;
          _searching = false;
        });
      }
    } on FriendsFailure catch (e) {
      if (mounted && id == _searchId) {
        setState(() {
          _error = e.message;
          _searching = false;
        });
      }
    }
  }

  Future<void> _run(UserSummary user, Future<void> Function() action) async {
    setState(() {
      _busy.add(user.userId);
      _error = null;
    });
    try {
      await action();
      await _refreshInvited();
    } on MembersFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy.remove(user.userId));
    }
  }

  Widget _avatar(UserSummary user) =>
      CircleAvatar(child: Text(user.displayName.characters.first));

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final query = _query.text.trim();
    // Someone already invited is in the first list only, never offered again
    final invitedIds = _invited.map((u) => u.userId).toSet();
    final candidates = [
      for (final user
          in query.isEmpty ? _friendList : _results.map((r) => r.user))
        if (!invitedIds.contains(user.userId)) user,
    ];

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.symmetric(horizontal: Space.screen),
                children: [
                  Text('Invite people', style: tt.titleLarge),
                  const SizedBox(height: Space.sm),
                  Text(
                    'Invited people can see this room even when it is private, '
                    'and vote when voting is limited to the invited.',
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
                  Text('Invited - ${_invited.length}', style: tt.titleMedium),
                  if (_invited.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: Space.sm),
                      child: Text('Nobody invited yet.'),
                    ),
                  for (final user in _invited)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _avatar(user),
                      title: Text(user.displayName),
                      trailing: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close),
                        onPressed: _busy.contains(user.userId)
                            ? null
                            : () => _run(
                                user,
                                () =>
                                    _members.remove(widget.roomId, user.userId),
                              ),
                      ),
                    ),
                  const SizedBox(height: Space.lg),
                  TextField(
                    controller: _query,
                    onChanged: _onQueryChanged,
                    decoration: const InputDecoration(
                      hintText: 'Search people by name',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                  const SizedBox(height: Space.sm),
                  Text(
                    query.isEmpty ? 'Your friends' : 'Results',
                    style: tt.titleMedium,
                  ),
                  if (_searching) const LinearProgressIndicator(),
                  if (!_searching && candidates.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Text(
                        query.isNotEmpty
                            ? 'No one found'
                            : _friendList.isEmpty
                            ? 'No friends yet: search people by name.'
                            : 'All your friends are invited.',
                      ),
                    ),
                  for (final user in candidates)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: _avatar(user),
                      title: Text(user.displayName),
                      trailing: TextButton(
                        onPressed: _busy.contains(user.userId)
                            ? null
                            : () => _run(
                                user,
                                () =>
                                    _members.invite(widget.roomId, user.userId),
                              ),
                        child: const Text('Invite'),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
