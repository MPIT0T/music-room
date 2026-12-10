import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/queue_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/queue_item.dart';
import 'package:music_room/ui/format.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/ui/widgets/widgets.dart';

/// Search the catalog and add a track to the room. [onAdd] adds it and reports any
/// error itself; it returns true when the track was added.
/// The search starts by itself when the user stops typing (see [_AddTrackSheetState]).
Future<void> showAddTrackSheet(
  BuildContext context, {
  required Future<bool> Function(QueueTrack track) onAdd,
  Set<String> Function()? inRoom,
  Future<List<QueueTrack>> Function(String query)? search,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _AddTrackSheet(
    onAdd: onAdd,
    inRoom: inRoom ?? () => const {},
    search: search ?? queueService.search,
  ),
);

class _AddTrackSheet extends StatefulWidget {
  const _AddTrackSheet({
    required this.onAdd,
    required this.inRoom,
    required this.search,
  });

  final Future<bool> Function(QueueTrack track) onAdd;

  /// Ids of the tracks already in the room (playing or queued), read at each build
  final Set<String> Function() inRoom;
  final Future<List<QueueTrack>> Function(String query) search;

  @override
  State<_AddTrackSheet> createState() => _AddTrackSheetState();
}

class _AddTrackSheetState extends State<_AddTrackSheet> {
  // Each search is a Jamendo call, and the server accepts 30 per minute and per user.
  // So: wait for a pause in the typing, ignore tiny queries, never ask twice for the
  // same text, and drop an answer that is not for the current text any more.
  static const _pause = Duration(milliseconds: 500);
  static const _minLength = 2;

  final _query = TextEditingController();
  final _added = <String>{};
  final _cache = <String, List<QueueTrack>>{};
  Timer? _timer;
  int _searchId = 0;
  List<QueueTrack>? _results;
  String? _error;
  bool _isSearching = false;

  @override
  void dispose() {
    _timer?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _timer?.cancel();
    _searchId++; // an answer still on its way is for an older text
    if (text.trim().length < _minLength) {
      setState(() {
        _results = null;
        _error = null;
        _isSearching = false;
      });
      return;
    }
    setState(() => _isSearching = true); // shown during the pause too
    _timer = Timer(_pause, _search);
  }

  Future<void> _search() async {
    _timer?.cancel();
    final q = _query.text.trim();
    if (q.length < _minLength) return;
    final key = q.toLowerCase();
    final cached = _cache[key];
    if (cached != null) {
      setState(() {
        _results = cached;
        _error = null;
        _isSearching = false;
      });
      return;
    }
    final id = ++_searchId;
    setState(() {
      _isSearching = true;
      _error = null;
    });
    try {
      final results = await widget.search(q);
      _cache[key] = results;
      if (mounted && id == _searchId) setState(() => _results = results);
    } on QueueFailure catch (e) {
      if (mounted && id == _searchId) {
        setState(() {
          _results = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted && id == _searchId) setState(() => _isSearching = false);
    }
  }

  Future<void> _add(QueueTrack track) async {
    if (await widget.onAdd(track) && mounted) {
      setState(() => _added.add(track.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Padding(
      // Keeps the field above the keyboard
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.screen),
              child: TextField(
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.search,
                maxLength: 100, // the server refuses a longer query
                onChanged: _onChanged,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Search a track or an artist',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    tooltip: 'Search',
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: _search,
                  ),
                ),
              ),
            ),
            if (_isSearching) const LinearProgressIndicator(),
            Expanded(
              child: _error != null
                  ? Center(child: Text(_error!))
                  : results == null
                  ? const Center(child: Text('Search the catalog'))
                  : results.isEmpty
                  ? const Center(child: Text('No result'))
                  : ListView.builder(
                      itemCount: results.length,
                      itemBuilder: (context, i) {
                        final track = results[i];
                        final inRoom = widget.inRoom();
                        final added =
                            _added.contains(track.id) ||
                            inRoom.contains(track.id);
                        final duration = track.durationMs;
                        return ListTile(
                          leading: SizedBox(
                            width: 48,
                            child: AppTrackCover(
                              imageUrl: track.coverUrl,
                              iconSize: 24,
                            ),
                          ),
                          title: Text(track.title),
                          subtitle: Text(
                            duration == null
                                ? track.artist
                                : '${track.artist} · '
                                      '${formatDuration(Duration(milliseconds: duration))}',
                          ),
                          trailing: added
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.check,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                    const SizedBox(width: Space.xs),
                                    const Text('In the room'),
                                  ],
                                )
                              : const Icon(Icons.add),
                          onTap: added ? null : () => _add(track),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
