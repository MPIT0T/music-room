import 'package:material_ui/material_ui.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/data/models/device.dart';
import 'package:music_room/devices/devices_service.dart';
import 'package:music_room/ui/format.dart';
import 'package:music_room/ui/theme/tokens.dart';

/// Lets the owner choose which of their devices plays the room. Only a device that is
/// online can be picked: it is the one that makes the sound, the others control it.
Future<void> showPlayDeviceSheet(
  BuildContext context, {
  required String roomId,
  String? activeDeviceId,
  DevicesService? devices,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (_) => _PlayDeviceSheet(
    roomId: roomId,
    activeDeviceId: activeDeviceId,
    devices: devices,
  ),
);

class _PlayDeviceSheet extends StatefulWidget {
  const _PlayDeviceSheet({
    required this.roomId,
    this.activeDeviceId,
    this.devices,
  });

  final String roomId;
  final String? activeDeviceId;
  final DevicesService? devices;

  @override
  State<_PlayDeviceSheet> createState() => _PlayDeviceSheetState();
}

class _PlayDeviceSheetState extends State<_PlayDeviceSheet> {
  DevicesService get _devices => widget.devices ?? devicesService;

  List<Device>? _list;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _devices.list();
      if (mounted) setState(() => _list = list);
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _pick(Device device) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _devices.playOn(widget.roomId, device.id);
      if (mounted) Navigator.of(context).pop();
    } on DevicesFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final list = _list;

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: Space.screen),
        children: [
          Text('Play on', style: tt.titleLarge),
          const SizedBox(height: Space.sm),
          const Text(
            'The device that makes the sound. Your other devices, and the '
            'friends you gave the control to, only control it.',
          ),
          if (_error != null) ...[
            const SizedBox(height: Space.sm),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: Space.md),
          if (list == null && _error == null)
            const Center(child: CircularProgressIndicator()),
          for (final device in list ?? const <Device>[])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(deviceIcon(device.platform)),
              title: Text(device.name),
              subtitle: Text(
                device.id == widget.activeDeviceId
                    ? 'Playing now'
                    : device.online
                    ? 'Online'
                    : 'Offline',
              ),
              enabled: device.online && !_busy,
              trailing: device.id == widget.activeDeviceId
                  ? const Icon(Icons.volume_up)
                  : null,
              onTap: () => _pick(device),
            ),
          const SizedBox(height: Space.lg),
        ],
      ),
    );
  }
}
