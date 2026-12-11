import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/ui/widgets/widgets.dart';
import 'package:music_room/ui/theme/tokens.dart';
import 'package:music_room/data/models/room.dart';
import 'package:music_room/core/rooms_service.dart';
import 'package:music_room/core/location_service.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/profile.dart';
import 'package:music_room/profile/profile_service.dart';

class CreateRoomScreen extends StatefulWidget {
  // The service can be swapped in tests; the app uses the shared one
  const CreateRoomScreen({super.key, this.profile});

  final ProfileService? profile;

  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  final _nameForm = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _descritpion = TextEditingController();

  final RoomService _service = roomService;
  RoomVisibility _visibility = .public;
  AccessPolicy _policy = .everyone;
  bool _isLoading = false;

  // place_time only
  final TextEditingController _radius = TextEditingController(text: '100');
  DateTime? _start;
  DateTime? _end;
  Position? _position;
  bool _isLocating = false;
  String? _locationError;

  // Unknown until loaded (or if loading fails): nothing is greyed, the server still refuses
  Plan? _plan;

  bool get _isFree => _plan == Plan.free;

  @override
  void initState() {
    super.initState();
    // The button depends on the radius: rebuild at each keystroke
    _radius.addListener(() => setState(() {}));
    _loadPlan();
  }

  Future<void> _loadPlan() async {
    try {
      final me = await (widget.profile ?? profileService).me();
      if (!mounted) return;
      setState(() {
        _plan = me.plan;
        // Back to what a free account may host if a premium choice was made meanwhile
        if (_isFree) {
          _visibility = .public;
          _policy = .everyone;
        }
      });
    } on ProfileFailure {
      // Keep everything enabled: a premium choice gets the server's premium_required
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _descritpion.dispose();
    _radius.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current ?? now),
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  String _format(DateTime d) {
    final l = MaterialLocalizations.of(context);
    return '${l.formatMediumDate(d)} ${l.formatTimeOfDay(TimeOfDay.fromDateTime(d))}';
  }

  Future<void> _locate() async {
    setState(() {
      _isLocating = true;
      _locationError = null;
    });
    Position? position;
    String? error;
    try {
      position = await locationService.current();
    } on LocationFailure catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    setState(() {
      _isLocating = false;
      _position = position;
      _locationError = error;
    });
  }

  // Why the button is disabled, or null when the form can be sent
  String? _blockReason() {
    if (_policy != AccessPolicy.placeTime) return null;
    if (_isLocating) return 'Getting your position...';
    if (_position == null) return _locationError ?? 'Your position is needed';
    if (_start == null || _end == null) return 'Pick a start and an end';
    if (!_end!.isAfter(_start!)) return 'The end must be after the start';
    final radius = int.tryParse(_radius.text);
    if (radius == null || radius < 10 || radius > 50000) {
      return 'Radius: 10 to 50000 meters';
    }
    return null;
  }

  void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (!_nameForm.currentState!.validate()) return;
    final isPlaceTime = _policy == AccessPolicy.placeTime;
    try {
      setState(() => _isLoading = true);
      final Room res = await _service.createRoom(
        _name.text,
        _visibility,
        _policy,
        description: _descritpion.text.trim(),
        window: isPlaceTime ? (start: _start!, end: _end!) : null,
        place: isPlaceTime
            ? (
                lat: _position!.latitude,
                lng: _position!.longitude,
                radiusM: int.parse(_radius.text),
              )
            : null,
      );
      if (mounted) context.pushReplacement('/rooms/${res.id}');
    } on RoomFailure catch (e) {
      if (mounted) _showError(context, e.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => context.pop(),
        ),
        title: Text("Create your room", style: tt.titleLarge),
      ),
      body: Column(
        children: [
          // The form scrolls, the button stays at the bottom
          Expanded(
            child: AppScreenBody(
              maxWidth: 480,
              child: Column(
                children: [
                  SegmentedButton(
                    segments: [
                      ButtonSegment(
                        value: RoomVisibility.public,
                        label: Text('Public'),
                        icon: Icon(Icons.public),
                      ),
                      ButtonSegment(
                        value: RoomVisibility.private,
                        label: Text(_isFree ? 'Private · Premium' : 'Private'),
                        icon: Icon(
                          _isFree
                              ? Icons.lock_outline
                              : Icons.private_connectivity,
                        ),
                        enabled: !_isFree,
                      ),
                    ],
                    selected: {_visibility},
                    onSelectionChanged: (s) =>
                        setState(() => _visibility = s.first),
                  ),
                  const SizedBox(height: Space.sm),
                  Form(
                    key: _nameForm,
                    child: AppInput(
                      label: 'Name',
                      controller: _name,
                      maxLength: 100,
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a room name'
                          : null,
                    ),
                  ),
                  const SizedBox(height: Space.lg),
                  AppInput(
                    label: 'Description (optional)',
                    controller: _descritpion,
                    maxLength: 1000,
                  ),
                  const SizedBox(height: Space.lg),
                  RadioGroup(
                    groupValue: _policy,
                    onChanged: (v) {
                      setState(() => _policy = v!);
                      if (v == AccessPolicy.placeTime &&
                          _position == null &&
                          !_isLocating) {
                        _locate();
                      }
                    },
                    child: Column(
                      children: [
                        const RadioListTile(
                          value: AccessPolicy.everyone,
                          title: Text("Everyone"),
                          subtitle: Text(
                            "Anyone who can see the room can vote",
                          ),
                        ),
                        RadioListTile(
                          enabled: !_isFree,
                          value: AccessPolicy.invited,
                          title: Text(
                            _isFree ? "Invited only · Premium" : "Invited only",
                          ),
                          subtitle: const Text(
                            "Others can listen but not vote",
                          ),
                        ),
                        RadioListTile(
                          enabled: !_isFree,
                          value: AccessPolicy.placeTime,
                          title: Text(
                            _isFree
                                ? "Place and Time · Premium"
                                : "Place and Time",
                          ),
                          subtitle: const Text(
                            "Votes count only nearby, during a time window",
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_isFree)
                    TextButton.icon(
                      icon: const Icon(Icons.workspace_premium_outlined),
                      label: const Text(
                        'Private rooms and voting rules need premium',
                      ),
                      // go, not push: pushing a tab route over this screen duplicates the shell
                      onPressed: () => context.go('/profile/settings'),
                    ),
                  if (_policy == AccessPolicy.placeTime) ...[
                    ListTile(
                      leading: const Icon(Icons.event_available),
                      title: const Text('Starts'),
                      subtitle: Text(
                        _start == null ? 'Pick a date' : _format(_start!),
                      ),
                      onTap: () async {
                        final d = await _pickDateTime(_start);
                        if (d != null) setState(() => _start = d);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.event_busy),
                      title: const Text('Ends'),
                      subtitle: Text(
                        _end == null ? 'Pick a date' : _format(_end!),
                      ),
                      onTap: () async {
                        final d = await _pickDateTime(_end ?? _start);
                        if (d != null) setState(() => _end = d);
                      },
                    ),
                    const SizedBox(height: Space.sm),
                    ListTile(
                      leading: _isLocating
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              _position == null
                                  ? Icons.location_off
                                  : Icons.my_location,
                            ),
                      title: const Text('Your position'),
                      subtitle: Text(
                        _isLocating
                            ? 'Locating...'
                            : _position != null
                            ? 'Found (accuracy ${_position!.accuracy.round()} m)'
                            : _locationError ?? 'Not found yet',
                      ),
                      trailing: IconButton(
                        tooltip: 'Locate again',
                        icon: const Icon(Icons.refresh),
                        onPressed: _isLocating ? null : _locate,
                      ),
                    ),
                    const SizedBox(height: Space.sm),
                    AppInput(
                      label: 'Radius (meters)',
                      controller: _radius,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Space.screen,
                    0,
                    Space.screen,
                    Space.lg,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_blockReason() != null) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 18,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            const SizedBox(width: Space.xs),
                            Flexible(
                              child: Text(
                                _blockReason()!,
                                style: tt.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.sm),
                      ],
                      AppButton(
                        label: 'Create room',
                        isLoading: _isLoading,
                        onPressed: _blockReason() == null ? _submit : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
