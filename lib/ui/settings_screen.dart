import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/state/vpn_controller.dart';

class SettingsScreen extends StatefulWidget {
  final VpnController controller;

  const SettingsScreen({super.key, required this.controller});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _portCtrl;

  @override
  void initState() {
    super.initState();
    _portCtrl = TextEditingController(text: widget.controller.mixedPort.toString());
  }

  @override
  void dispose() {
    _portCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('دور زدن سایت‌های ایرانی (Bypass Iran)'),
                subtitle: const Text('دامنه‌های .ir و آی‌پی‌های محلی بدون VPN باز می‌شوند'),
                value: c.bypassIran,
                onChanged: (val) => c.updateSettings(newBypassIran: val),
              ),
              const Divider(height: 1),
              SwitchListTile(
                title: const Text('حالت TUN (تمام ترافیک سیستم)'),
                subtitle: const Text('نیاز به اجرای برنامه با دسترسی Administrator در ویندوز دارد'),
                value: c.enableTun,
                onChanged: (val) => c.updateSettings(newEnableTun: val),
              ),
              const Divider(height: 1),
              ListTile(
                title: const Text('پورت محلی Mixed (HTTP + SOCKS5)'),
                subtitle: const Text('در حالت غیر-TUN به صورت خودکار روی پروکسی ویندوز تنظیم می‌شود'),
                trailing: SizedBox(
                  width: 100,
                  child: TextField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (val) {
                      final parsed = int.tryParse(val);
                      if (parsed != null && parsed > 1024 && parsed < 65535) {
                        c.updateSettings(newMixedPort: parsed);
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      c.coreAvailable ? Icons.check_circle : Icons.error_outline,
                      color: c.coreAvailable ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      c.coreAvailable ? 'هسته sing-box آماده است' : 'هسته sing-box نصب نیست',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'مسیر مورد انتظار: ${c.corePath}',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: c.refreshCoreStatus,
                      icon: const Icon(Icons.refresh),
                      label: const Text('بررسی مجدد'),
                    ),
                    FilledButton.icon(
                      onPressed: () {
                        launchUrl(
                          Uri.parse('https://github.com/SagerNet/sing-box/releases'),
                          mode: LaunchMode.externalApplication,
                        );
                      },
                      icon: const Icon(Icons.download),
                      label: const Text('دانلود sing-box از گیت‌هاب'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
