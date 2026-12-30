import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/engine/singbox_config_builder.dart';
import '../core/engine/vpn_engine.dart';
import '../core/models/vpn_server.dart';
import '../core/state/vpn_controller.dart';

class HomeScreen extends StatelessWidget {
  final VpnController controller;

  const HomeScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final state = controller.connectionState;
    final isConnected = state == VpnConnectionState.connected;
    final isBusy = state == VpnConnectionState.connecting ||
        state == VpnConnectionState.disconnecting;

    final statusColor = switch (state) {
      VpnConnectionState.connected => const Color(0xFF22C55E),
      VpnConnectionState.connecting || VpnConnectionState.disconnecting => const Color(0xFFF59E0B),
      VpnConnectionState.error => const Color(0xFFEF4444),
      VpnConnectionState.disconnected => const Color(0xFF64748B),
    };

    final statusText = switch (state) {
      VpnConnectionState.connected => 'متصل شد (Connected)',
      VpnConnectionState.connecting => 'در حال اتصال...',
      VpnConnectionState.disconnecting => 'در حال قطع اتصال...',
      VpnConnectionState.error => 'خطا در اتصال',
      VpnConnectionState.disconnected => 'قطع است (Disconnected)',
    };

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!controller.coreAvailable)
            Card(
              color: const Color(0xFF451A03),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, color: Color(0xFFFBBF24)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'فایل هسته sing-box یافت نشد. برای اتصال واقعی در ویندوز، فایل sing-box.exe را در مسیر زیر قرار دهید:\n${controller.corePath}',
                        style: const TextStyle(fontSize: 12.5, color: Color(0xFFFEF3C7)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
              child: Column(
                children: [
                  GestureDetector(
                    onTap: isBusy ? null : () => _onToggle(context),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor.withValues(alpha: 0.14),
                        border: Border.all(color: statusColor, width: 3.5),
                        boxShadow: isConnected
                            ? [
                                BoxShadow(
                                  color: statusColor.withValues(alpha: 0.35),
                                  blurRadius: 24,
                                  spreadRadius: 2,
                                ),
                              ]
                            : [],
                      ),
                      child: Icon(
                        isConnected ? Icons.shield_rounded : Icons.power_settings_new_rounded,
                        size: 56,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    statusText,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: statusColor,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'پورت محلی SOCKS/HTTP: 127.0.0.1:${controller.mixedPort}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Colors.white70,
                        ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'حالت اتصال (Connection Mode)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 12),
                  SegmentedButton<ConnectionMode>(
                    segments: const [
                      ButtonSegment(
                        value: ConnectionMode.freeServer,
                        label: Text('سرور رایگان'),
                        icon: Icon(Icons.public, size: 18),
                      ),
                      ButtonSegment(
                        value: ConnectionMode.mozillaDirect,
                        label: Text('Mozilla مستقیم'),
                        icon: Icon(Icons.vpn_key, size: 18),
                      ),
                      ButtonSegment(
                        value: ConnectionMode.mozillaChained,
                        label: Text('Mozilla + دور زدن فیلتر'),
                        icon: Icon(Icons.route, size: 18),
                      ),
                    ],
                    selected: {controller.connectionMode},
                    onSelectionChanged: (set) {
                      controller.setConnectionMode(set.first);
                    },
                  ),
                  const SizedBox(height: 14),
                  _ModeSummary(controller: controller),
                ],
              ),
            ),
          ),
          if (controller.lastError != null) ...[
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFF450A0A),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  controller.lastError!,
                  style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'لاگ هسته sing-box',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Row(
                        children: [
                          TextButton.icon(
                            onPressed: controller.logs.isEmpty
                                ? null
                                : () {
                                    Clipboard.setData(
                                      ClipboardData(text: controller.logs.join('\n')),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('لاگ‌ها کپی شدند')),
                                    );
                                  },
                            icon: const Icon(Icons.article_outlined, size: 16),
                            label: const Text('کپی لاگ'),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              try {
                                final json = controller.buildCurrentConfigJson();
                                Clipboard.setData(ClipboardData(text: json));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('کانفیگ sing-box کپی شد')),
                                );
                              } catch (e) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('خطا: $e')),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy, size: 16),
                            label: const Text('کپی کانفیگ JSON'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 140,
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF090D16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: controller.logs.isEmpty
                        ? const Text(
                            'هنوز لاگی ثبت نشده است...',
                            style: TextStyle(color: Colors.white38, fontSize: 12),
                          )
                        : ListView.builder(
                            itemCount: controller.logs.length,
                            itemBuilder: (_, i) => Text(
                              controller.logs[i],
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onToggle(BuildContext context) async {
    try {
      await controller.toggleConnection();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطا در اتصال: $e')),
        );
      }
    }
  }
}

class _ModeSummary extends StatelessWidget {
  final VpnController controller;

  const _ModeSummary({required this.controller});

  @override
  Widget build(BuildContext context) {
    final server = controller.selectedServer;
    final moz = controller.selectedMozillaProfile;

    switch (controller.connectionMode) {
      case ConnectionMode.freeServer:
        return Text(
          server != null
              ? 'سرور انتخاب‌شده: ${server.name} (${server.protocol.label})'
              : 'هیچ سرور رایگانی انتخاب نشده است. از تب سرورها دریافت و تست پینگ بگیرید.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        );
      case ConnectionMode.mozillaDirect:
        return Text(
          moz != null
              ? 'پروفایل Mozilla VPN: ${moz.name} (${moz.endpointHost}:${moz.endpointPort})'
              : 'پروفایل Mozilla VPN وارد نشده است. از تب Mozilla VPN فایل .conf را وارد کنید.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        );
      case ConnectionMode.mozillaChained:
        return Text(
          'ترافیک Mozilla VPN (${moz?.name ?? "انتخاب نشده"}) از طریق سرور رایگان ایران (${server?.name ?? "انتخاب نشده"}) تونل می‌شود تا محدودیت WireGuard در ایران دور زده شود.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        );
    }
  }
}
