import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/realtime_service.dart';
import 'package:music_room/ui/date_time.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/ui/format.dart';

/// Every device that signed in to my account. A device is a place where the music plays,
/// and the unit I give the control of to my friends: the name tells them apart.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, this.devices});

  final DevicesService? devices;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  DevicesService get _devices => widget.devices ?? devicesService;

  List<Device>? _list;
  List<ControlledDevice> _controllable = [];
  String? _error;
  late final StreamSubscription<RealtimeEvent> _eventsSub;

  @override
  void initState() {
    super.initState();
    _load();
    _eventsSub = realtimeService.events
        .where(
          (e) => e.event == 'delegations.changed' || e.event == 'reconnected',
        )
        .listen((_) => _load());
  }

  @override
  void dispose() {
    _eventsSub.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await _devices.list();
      final controllable = await _devices.controllable();
      if (mounted) {
        setState(() {
          _list = list;
          _controllable = controllable;
          _error = null;
        });
      }
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _rename(Device device) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(device.name),
    );
    if (name == null || name == device.name) return;
    try {
      await _devices.rename(device.id, name);
      await _load();
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _signOut(Device device) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Sign out ${device.name}?'),
        content: const Text('You will have to log in again on that device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _devices.signOut(device.id);
      await _load();
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;

    return Scaffold(
      appBar: AppBar(title: const Text('My devices')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_error != null)
              ListTile(
                title: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (list == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            for (final device in list ?? const <Device>[])
              ListTile(
                leading: Icon(deviceIcon(device.platform)),
                title: Text(device.name),
                subtitle: Text(
                  [
                    if (device.current) 'This device',
                    !device.signedIn
                        ? 'Signed out'
                        : device.online
                        ? 'Online'
                        : 'Offline',
                  ].join(' · '),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Rename',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _rename(device),
                    ),
                    // This device logs out from the settings
                    if (!device.current && device.signedIn)
                      IconButton(
                        tooltip: 'Sign out',
                        icon: const Icon(Icons.logout),
                        onPressed: () => _signOut(device),
                      ),
                  ],
                ),
              ),
            if (_controllable.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                child: Text(
                  'Devices I can control',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              for (final d in _controllable)
                ListTile(
                  leading: const Icon(Icons.settings_remote_outlined),
                  title: Text('${d.deviceName} (${d.owner.displayName})'),
                  subtitle: Text(
                    [
                      d.online ? 'Online' : 'Offline',
                      d.expiresAt == null
                          ? 'Until removed'
                          : 'Until ${formatDateTime(context, d.expiresAt!)}',
                    ].join(' · '),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// A widget of its own so the controller is disposed with the dialog
class _RenameDialog extends StatefulWidget {
  const _RenameDialog(this.name);

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename this device'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLength: 100,
      decoration: const InputDecoration(labelText: 'Name'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () {
          final name = _controller.text.trim();
          if (name.isNotEmpty) Navigator.of(context).pop(name);
        },
        child: const Text('Save'),
      ),
    ],
  );
}
