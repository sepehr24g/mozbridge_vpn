import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/mozilla/mozilla_vpn_service.dart';
import '../core/state/vpn_controller.dart';

class MozillaScreen extends StatelessWidget {
  final VpnController controller;

  const MozillaScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'اتصال اکانت رسمی Mozilla VPN',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'برای اتصال به سرورهای Mozilla VPN در ایران، فایل کانفیگ WireGuard (.conf) استخراج‌شده از Mozilla VPN (یا ابزار mozwire) را وارد کنید و در صفحه اصلی حالت «Mozilla + دور زدن فیلتر» را انتخاب نمایید.',
                  style: TextStyle(fontSize: 13, color: Colors.white70),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () => _pickConfFile(context),
                      icon: const Icon(Icons.upload_file),
                      label: const Text('وارد کردن فایل .conf'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showPasteConfDialog(context),
                      icon: const Icon(Icons.paste),
                      label: const Text('چسباندن متن WireGuard'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final pkce = MozillaVpnService.createPkceLogin();
                        final uri = Uri.parse(pkce.loginUrl);
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      },
                      icon: const Icon(Icons.open_in_browser),
                      label: const Text('ورود با اکانت فایرفاکس'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'پروفایل‌های ذخیره‌شده Mozilla VPN',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        const SizedBox(height: 8),
        if (controller.mozillaProfiles.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'هنوز پروفایلی وارد نشده است.',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ),
          )
        else
          ...controller.mozillaProfiles.map((profile) {
            final isSelected = controller.selectedMozillaProfile?.id == profile.id;
            return Card(
              color: isSelected
                  ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.35)
                  : null,
              child: ListTile(
                leading: const Icon(Icons.vpn_lock, color: Color(0xFF38BDF8)),
                title: Text(profile.name),
                subtitle: Text(
                  '${profile.endpointHost}:${profile.endpointPort} • MTU ${profile.mtu}',
                  style: const TextStyle(fontSize: 12, color: Colors.white60),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => controller.removeMozillaProfile(profile.id),
                ),
                onTap: () => controller.selectMozillaProfile(profile),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _pickConfFile(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['conf', 'txt'],
    );
    if (result == null || result.files.single.path == null) return;

    final file = File(result.files.single.path!);
    final content = await file.readAsString();
    final ok = await controller.importMozillaWireGuard(
      content,
      customName: result.files.single.name.replaceAll('.conf', ''),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? 'پروفایل Mozilla VPN اضافه شد' : 'فایل WireGuard معتبر نبود'),
        ),
      );
    }
  }

  Future<void> _showPasteConfDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final confCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('وارد کردن کانفیگ WireGuard'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'نام پروفایل (اختیاری)',
                  hintText: 'مثلاً Mozilla Germany',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confCtrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'متن فایل .conf',
                  hintText: '[Interface]\nPrivateKey = ...\nAddress = ...\n\n[Peer]\nPublicKey = ...\nEndpoint = ...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await controller.importMozillaWireGuard(
                confCtrl.text,
                customName: nameCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'پروفایل ذخیره شد' : 'متن WireGuard معتبر نیست'),
                  ),
                );
              }
            },
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
  }
}
