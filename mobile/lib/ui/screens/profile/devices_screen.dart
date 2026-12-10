import 'package:material_ui/material_ui.dart';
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
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _devices.list();
      if (mounted) {
        setState(() {
          _list = list;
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
                    device.online ? 'Online' : 'Offline',
                  ].join(' · '),
                ),
                trailing: IconButton(
                  tooltip: 'Rename',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _rename(device),
                ),
              ),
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
