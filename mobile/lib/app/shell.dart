import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:music_room/app/messenger.dart';
import 'package:music_room/core/services.dart';
import 'package:music_room/devices/delegation_watcher.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final DelegationWatcher _delegations;

  @override
  void initState() {
    super.initState();
    // Mounted only with a session (see the router's redirect), for every tab
    realtimeService.connect();
    _delegations = DelegationWatcher(
      devices: devicesService,
      events: realtimeService.events,
      onExpired: (d) {
        showAppMessage(
          'Your control of ${d.deviceName} (${d.owner.displayName}) has ended.',
        );
        realtimeService.announce('delegations.changed');
      },
    );
  }

  @override
  void dispose() {
    _delegations.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.explore), label: 'Discover'),
          NavigationDestination(
            icon: Icon(Icons.speaker_group),
            label: 'My rooms',
          ),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}
