import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/data/models/friend.dart';
import 'package:music_room/friends/friends_service.dart';
import 'package:music_room/ui/theme/tokens.dart';

class FriendsScreen extends StatefulWidget {
  // The service can be swapped in tests; the app uses the shared one
  const FriendsScreen({super.key, this.service});

  final FriendsService? service;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  FriendsService get _service => widget.service ?? friendsService;

  List<UserSummary> _friends = [];
  List<FriendRequest> _incoming = [];
  List<FriendRequest> _outgoing = [];
  bool _loading = true;
  String? _error;

  final _searchField = TextEditingController();
  late final StreamSubscription<RealtimeEvent> _eventsSub;
  List<SearchResult> _results = [];
  Timer? _debounce;
  int _searchId = 0;
  bool _loadingResults = false;

  @override
  void initState() {
    super.initState();
    _load();
    _eventsSub = realtimeService.events
        .where((e) => e.event == 'friends.changed' || e.event == 'reconnected')
        .listen((_) => _load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchField.dispose();
    _eventsSub.cancel();
    super.dispose();
  }

  // The search route allows 30 calls a minute: wait for a pause in typing
  void _onSearchChanged(String text) {
    _debounce?.cancel();
    if (text.trim().isEmpty) return _clearSearch();
    // The results panel opens at once; the call itself waits for the pause
    setState(() => _loadingResults = true);
    _debounce = Timer(const Duration(milliseconds: 400), _search);
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchId++; // an answer still on its way is for a text that is gone
    _searchField.clear();
    setState(() {
      _results = [];
      _loadingResults = false;
    });
  }

  Future<void> _search() async {
    final query = _searchField.text.trim();
    // Each search gets a number: an answer that arrives after a newer search is dropped
    final id = ++_searchId;
    if (query.isEmpty) return _clearSearch();
    setState(() => _loadingResults = true);
    try {
      final results = await _service.search(query);
      if (mounted && id == _searchId) {
        setState(() {
          _results = results;
          _loadingResults = false;
        });
      }
    } on FriendsFailure catch (e) {
      if (!mounted) return;
      if (id == _searchId) setState(() => _loadingResults = false);
      _showError(e);
    }
  }

  void _showError(FriendsFailure e) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message)));

  Future<void> _load() async {
    try {
      // Both calls run at the same time. Not a record .wait: it wraps a failure in a
      // ParallelWaitError, which would not be caught below
      final requestsCall = _service.requests()..ignore();
      final friends = await _service.list();
      final requests = await requestsCall;
      if (!mounted) return;
      setState(() {
        _friends = friends;
        _incoming = requests.incoming;
        _outgoing = requests.outgoing;
        _error = null;
      });
    } on FriendsFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Runs an action (accept, refuse, cancel, remove), then reloads the lists.
  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
      await _reload();
    } on FriendsFailure catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _reload() async {
    await _load();
    if (_results.isNotEmpty) await _search();
  }

  // The friendship can change on the profile page: the lists are reloaded on return
  Future<void> _openProfile(UserSummary user) async {
    await context.push('/profile/friends/${user.userId}');
    if (mounted) await _reload();
  }

  Future<void> _confirmRemove(UserSummary friend) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${friend.displayName}?'),
        content: const Text('You will no longer control each other\'s music.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _act(() => _service.remove(friend.userId));
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final searching = _searchField.text.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text('Friends', style: tt.titleLarge)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(Space.screen),
                children: [
                  TextField(
                    controller: _searchField,
                    onChanged: _onSearchChanged,
                    decoration: InputDecoration(
                      hintText: 'Search people by name',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: searching
                          ? IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close),
                              onPressed: _clearSearch,
                            )
                          : null,
                    ),
                  ),
                  // While searching, the panel replaces the lists: a person who is already
                  // a friend or has a pending request then appears once, with its status
                  if (searching)
                    _resultsPanel()
                  else ...[
                    const SizedBox(height: Space.section),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                      const SizedBox(height: Space.section),
                    ],
                    if (_incoming.isNotEmpty) ...[
                      Text('Requests received', style: tt.titleMedium),
                      for (final r in _incoming)
                        ListTile(
                          leading: _avatar(r.user),
                          title: Text(r.user.displayName),
                          onTap: () => _openProfile(r.user),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Decline',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    _act(() => _service.remove(r.user.userId)),
                              ),
                              IconButton(
                                tooltip: 'Accept',
                                icon: const Icon(Icons.check),
                                onPressed: () =>
                                    _act(() => _service.add(r.user.userId)),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: Space.section),
                    ],
                    if (_outgoing.isNotEmpty) ...[
                      Text('Requests sent', style: tt.titleMedium),
                      for (final r in _outgoing)
                        ListTile(
                          leading: _avatar(r.user),
                          title: Text(r.user.displayName),
                          onTap: () => _openProfile(r.user),
                          trailing: TextButton(
                            onPressed: () =>
                                _act(() => _service.remove(r.user.userId)),
                            child: const Text('Cancel'),
                          ),
                        ),
                      const SizedBox(height: Space.section),
                    ],
                    // Not loaded is not the same as no friend: say nothing then
                    if (_error == null || _friends.isNotEmpty)
                      Text(
                        'Your friends - ${_friends.length}',
                        style: tt.titleMedium,
                      ),
                    if (_error == null && _friends.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: Space.lg),
                        child: Text('No friends yet.'),
                      ),
                    for (final f in _friends)
                      ListTile(
                        leading: _avatar(f),
                        title: Text(f.displayName),
                        onTap: () => _openProfile(f),
                        trailing: IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.person_remove_outlined),
                          onPressed: () => _confirmRemove(f),
                        ),
                      ),
                  ],
                ],
              ),
            ),
    );
  }

  // A card under the field, so the results read as a dropdown of the search
  Widget _resultsPanel() => Card(
    margin: const EdgeInsets.only(top: Space.xs),
    elevation: 4,
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        if (_loadingResults) const LinearProgressIndicator(),
        if (!_loadingResults && _results.isEmpty)
          const ListTile(title: Text('No one found')),
        for (final r in _results)
          ListTile(
            leading: _avatar(r.user),
            title: Text(r.user.displayName),
            onTap: () => _openProfile(r.user),
            trailing: _searchAction(r),
          ),
      ],
    ),
  );

  Widget _searchAction(SearchResult r) {
    final id = r.user.userId;
    return switch (r.friendship) {
      Friendship.none => TextButton(
        onPressed: () => _act(() => _service.add(id)),
        child: const Text('Add'),
      ),
      Friendship.incoming => TextButton(
        onPressed: () => _act(() => _service.add(id)),
        child: const Text('Accept'),
      ),
      Friendship.outgoing => TextButton(
        onPressed: () => _act(() => _service.remove(id)),
        child: const Text('Cancel'),
      ),
      Friendship.accepted => const Text('Friend'),
    };
  }

  // First letter of the name until avatars are served by the API
  Widget _avatar(UserSummary user) =>
      CircleAvatar(child: Text(user.displayName.characters.first));
}
