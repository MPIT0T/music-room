import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/profile/profile_service.dart';
import 'package:music_room/ui/theme/tokens.dart';

/// Lets the owner rename the room, change who sees it and who votes, or delete it.
/// True when the room was deleted: the screen showing it has nothing left to show.
/// The place and time rules are set at creation and are not edited here.
Future<bool> showRoomSettingsSheet(
  BuildContext context, {
  required Room room,
  RoomService? service,
  ProfileService? profile,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _RoomSettingsSheet(room: room, service: service, profile: profile),
    ) ??
    false;

class _RoomSettingsSheet extends StatefulWidget {
  const _RoomSettingsSheet({required this.room, this.service, this.profile});

  final Room room;
  final RoomService? service;
  final ProfileService? profile;

  @override
  State<_RoomSettingsSheet> createState() => _RoomSettingsSheetState();
}

class _RoomSettingsSheetState extends State<_RoomSettingsSheet> {
  RoomService get _service => widget.service ?? roomService;
  Room get _room => widget.room;

  late final _name = TextEditingController(text: _room.name);
  late final _description = TextEditingController(
    text: _room.description ?? '',
  );
  late String _visibility = _room.visibility;
  late String _policy = _room.accessPolicy;
  bool _busy = false;
  String? _error;
  String? _nameError;

  // Unknown until loaded (or if loading fails): nothing is greyed, the server still refuses
  Plan? _plan;

  bool get _isFree => _plan == Plan.free;

  // A free account keeps the premium values its room already has, but cannot add new ones
  bool get _privateLocked => _isFree && _room.visibility != 'private';
  bool get _invitedLocked => _isFree && _room.accessPolicy != 'invited';

  bool get _placeTime => _room.accessPolicy == AccessPolicy.placeTime.apiValue;

  @override
  void initState() {
    super.initState();
    // The save button follows the name
    _name.addListener(() => setState(() {}));
    _loadPlan();
  }

  Future<void> _loadPlan() async {
    try {
      final me = await (widget.profile ?? profileService).me();
      if (!mounted) return;
      setState(() {
        _plan = me.plan;
        // Undo a premium choice made while the plan was loading
        if (_privateLocked) _visibility = _room.visibility;
        if (_invitedLocked) _policy = _room.accessPolicy;
      });
    } on ProfileFailure {
      // Keep everything enabled: a premium choice gets the server's premium_required
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  /// Only what differs from the room: the API changes just those fields
  Map<String, Object?> _changes() {
    final description = _description.text.trim();
    return {
      if (_name.text.trim() != _room.name) 'name': _name.text.trim(),
      if (description != (_room.description ?? ''))
        'description': description.isEmpty ? null : description,
      if (_visibility != _room.visibility) 'visibility': _visibility,
      if (_policy != _room.accessPolicy) 'accessPolicy': _policy,
    };
  }

  Future<void> _run(Future<void> Function() action, {bool? popWith}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted && popWith != null) Navigator.of(context).pop(popWith);
    } on RoomFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() {
    final nameError = _name.text.trim().isEmpty ? 'Enter a room name' : null;
    setState(() => _nameError = nameError);
    if (nameError != null) return Future.value();
    final changes = _changes();
    if (changes.isEmpty) {
      Navigator.of(context).pop(false);
      return Future.value();
    }
    return _run(() => _service.updateRoom(_room, changes), popWith: false);
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this room?'),
        content: const Text(
          'Its queue and votes are deleted too. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() => _service.deleteRoom(_room.id), popWith: true);
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: Space.screen),
        children: [
          Text('Room settings', style: tt.titleLarge),
          const SizedBox(height: Space.lg),
          TextField(
            controller: _name,
            maxLength: 100,
            decoration: InputDecoration(
              labelText: 'Name',
              errorText: _nameError,
            ),
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: _description,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: Space.lg),
          SegmentedButton<String>(
            segments: [
              const ButtonSegment(
                value: 'public',
                label: Text('Public'),
                icon: Icon(Icons.public),
              ),
              ButtonSegment(
                value: 'private',
                label: Text(_privateLocked ? 'Private · Premium' : 'Private'),
                icon: const Icon(Icons.lock_outline),
                enabled: !_privateLocked,
              ),
            ],
            selected: {_visibility},
            onSelectionChanged: (s) => setState(() => _visibility = s.first),
          ),
          const SizedBox(height: Space.md),
          if (_placeTime)
            const Text(
              'Votes count only nearby, during a time window. '
              'These rules are set when the room is created.',
            )
          else
            SegmentedButton<String>(
              segments: [
                const ButtonSegment(
                  value: 'everyone',
                  label: Text('Everyone votes'),
                ),
                ButtonSegment(
                  value: 'invited',
                  label: Text(
                    _invitedLocked ? 'Invited vote · Premium' : 'Invited vote',
                  ),
                  enabled: !_invitedLocked,
                ),
              ],
              selected: {_policy},
              onSelectionChanged: (s) => setState(() => _policy = s.first),
            ),
          if (_error != null) ...[
            const SizedBox(height: Space.md),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: Space.lg),
          FilledButton(
            onPressed: _busy || _name.text.trim().isEmpty ? null : _save,
            child: const Text('Save'),
          ),
          const SizedBox(height: Space.sm),
          TextButton.icon(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete room'),
          ),
          const SizedBox(height: Space.lg),
        ],
      ),
    );
  }
}
