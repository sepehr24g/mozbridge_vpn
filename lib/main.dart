import 'package:flutter/material.dart';
import 'core/state/vpn_controller.dart';
import 'ui/home_screen.dart';
import 'ui/mozilla_screen.dart';
import 'ui/servers_screen.dart';
import 'ui/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MozBridgeApp());
}

class MozBridgeApp extends StatefulWidget {
  final VpnController? controller;

  const MozBridgeApp({super.key, this.controller});

  @override
  State<MozBridgeApp> createState() => _MozBridgeAppState();
}

class _MozBridgeAppState extends State<MozBridgeApp> {
  late final VpnController _controller;
  late final bool _ownsController;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? VpnController();
    _controller.init();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sepita VPN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0EA5E9),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF090F1A),
        cardTheme: const CardThemeData(
          color: Color(0xFF131D2E),
          elevation: 0,
        ),
      ),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return Scaffold(
              appBar: AppBar(
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/images/sepita_logo.png',
                        width: 28,
                        height: 28,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text('Sepita VPN'),
                  ],
                ),
                backgroundColor: const Color(0xFF090F1A),
                actions: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Center(
                      child: Text(
                        '${_controller.servers.length} سرور',
                        style: const TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
              body: IndexedStack(
                index: _tabIndex,
                children: [
                  HomeScreen(controller: _controller),
                  ServersScreen(controller: _controller),
                  MozillaScreen(controller: _controller),
                  SettingsScreen(controller: _controller),
                ],
              ),
              bottomNavigationBar: NavigationBar(
                selectedIndex: _tabIndex,
                onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.shield_outlined),
                    selectedIcon: Icon(Icons.shield),
                    label: 'اتصال',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.dns_outlined),
                    selectedIcon: Icon(Icons.dns),
                    label: 'سرورها',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.vpn_key_outlined),
                    selectedIcon: Icon(Icons.vpn_key),
                    label: 'Mozilla VPN',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: 'تنظیمات',
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
