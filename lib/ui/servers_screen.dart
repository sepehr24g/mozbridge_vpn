import 'package:flutter/material.dart';
import '../core/models/vpn_server.dart';
import '../core/state/vpn_controller.dart';

class ServersScreen extends StatefulWidget {
  final VpnController controller;

  const ServersScreen({super.key, required this.controller});

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: c.isFetching ? null : () => c.fetchSubscriptions(autoPing: true),
                icon: c.isFetching
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.cloud_download_outlined),
                label: Text(c.isFetching ? 'در حال دریافت...' : 'دریافت از گیت‌هاب و پینگ'),
              ),
              OutlinedButton.icon(
                onPressed: (c.isPinging || c.servers.isEmpty) ? null : c.pingAllServers,
                icon: const Icon(Icons.speed),
                label: Text(
                  c.isPinging
                      ? 'پینگ (${c.pingCompleted}/${c.pingTotal})'
                      : 'تست پینگ همه',
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _showAddUriDialog(context),
                icon: const Icon(Icons.add_link),
                label: const Text('افزودن لینک دستی'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showSourcesDialog(context),
                icon: const Icon(Icons.source_outlined),
                label: const Text('منابع گیت‌هاب'),
              ),
            ],
          ),
        ),
        if (c.isPinging && c.pingTotal > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: LinearProgressIndicator(
              value: c.pingCompleted / c.pingTotal,
            ),
          ),
        Expanded(
          child: c.servers.isEmpty
              ? const Center(
                  child: Text(
                    'هنوز سروری دریافت نشده است.\nروی «دریافت از گیت‌هاب و پینگ» بزنید یا لینک دستی اضافه کنید.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: c.servers.length,
                  itemBuilder: (_, index) {
                    final server = c.servers[index];
                    final isSelected = c.selectedServer?.id == server.id;
                    return Card(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35)
                          : null,
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.white10,
                          child: Text(
                            server.protocol.label.substring(0, 2).toUpperCase(),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                        title: Text(
                          server.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${server.protocol.label} • ${server.host}:${server.port}',
                          style: const TextStyle(fontSize: 12, color: Colors.white60),
                        ),
                        trailing: _PingBadge(pingMs: server.pingMs),
                        onTap: () => c.selectServer(server),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _showAddUriDialog(BuildContext context) async {
    final textCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('افزودن لینک کانفیگ'),
        content: TextField(
          controller: textCtrl,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'vless://... یا vmess://... یا trojan://... یا hy2://...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () {
              final ok = widget.controller.addCustomUri(textCtrl.text);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(ok ? 'سرور اضافه شد' : 'فرمت لینک معتبر نبود'),
                ),
              );
            },
            child: const Text('افزودن'),
          ),
        ],
      ),
    );
  }

  Future<void> _showSourcesDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final sources = widget.controller.sources;
          return AlertDialog(
            title: const Text('منابع سابسکریپشن گیت‌هاب'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: sources.length,
                      itemBuilder: (_, i) {
                        final src = sources[i];
                        return CheckboxListTile(
                          value: src.enabled,
                          title: Text(src.name, style: const TextStyle(fontSize: 13)),
                          subtitle: Text(
                            src.url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          secondary: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () async {
                              await widget.controller.removeSource(i);
                              setDialogState(() {});
                            },
                          ),
                          onChanged: (val) async {
                            await widget.controller.toggleSource(i, val ?? true);
                            setDialogState(() {});
                          },
                        );
                      },
                    ),
                  ),
                  const Divider(),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'نام منبع'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'لینک Raw گیت‌هاب',
                      hintText: 'https://raw.githubusercontent.com/...',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('بستن'),
              ),
              FilledButton(
                onPressed: () async {
                  if (urlCtrl.text.trim().isNotEmpty) {
                    await widget.controller.addSource(
                      nameCtrl.text.trim().isEmpty ? 'Custom GitHub' : nameCtrl.text.trim(),
                      urlCtrl.text.trim(),
                    );
                    nameCtrl.clear();
                    urlCtrl.clear();
                    setDialogState(() {});
                  }
                },
                child: const Text('افزودن منبع'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PingBadge extends StatelessWidget {
  final int? pingMs;

  const _PingBadge({required this.pingMs});

  @override
  Widget build(BuildContext context) {
    if (pingMs == null) {
      return const Text('تست نشده', style: TextStyle(color: Colors.white38, fontSize: 12));
    }
    if (pingMs! < 0) {
      return const Text('Timeout', style: TextStyle(color: Color(0xFFEF4444), fontSize: 12));
    }
    final color = pingMs! < 250
        ? const Color(0xFF22C55E)
        : (pingMs! < 600 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '${pingMs}ms',
        style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12),
      ),
    );
  }
}
