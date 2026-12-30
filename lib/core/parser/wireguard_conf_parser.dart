import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/mozilla_profile.dart';

class WireGuardConfParser {
  /// Parses a standard WireGuard `.conf` text (such as exported from Mozilla VPN / mozwire)
  /// into a [MozillaProfile]. Returns null if required fields are missing.
  static MozillaProfile? parse(String content, {String? customName}) {
    final lines = content.split(RegExp(r'\r?\n'));
    String section = '';

    String? privateKey;
    List<String> addresses = [];
    List<String> dns = [];
    int mtu = 1420;

    String? peerPublicKey;
    String? endpointHost;
    int endpointPort = 51820;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) {
        continue;
      }

      if (line.startsWith('[') && line.endsWith(']')) {
        section = line.substring(1, line.length - 1).trim().toLowerCase();
        continue;
      }

      final eqIdx = line.indexOf('=');
      if (eqIdx <= 0) continue;

      final key = line.substring(0, eqIdx).trim().toLowerCase();
      final value = line.substring(eqIdx + 1).trim();

      if (section == 'interface') {
        switch (key) {
          case 'privatekey':
            privateKey = value;
            break;
          case 'address':
            addresses = value
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            break;
          case 'dns':
            dns = value
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            break;
          case 'mtu':
            mtu = int.tryParse(value) ?? 1420;
            break;
        }
      } else if (section == 'peer') {
        switch (key) {
          case 'publickey':
            peerPublicKey = value;
            break;
          case 'endpoint':
            final parsed = _parseEndpoint(value);
            if (parsed != null) {
              endpointHost = parsed.$1;
              endpointPort = parsed.$2;
            }
            break;
        }
      }
    }

    if (privateKey == null ||
        privateKey.isEmpty ||
        peerPublicKey == null ||
        peerPublicKey.isEmpty ||
        endpointHost == null ||
        endpointHost.isEmpty ||
        addresses.isEmpty) {
      return null;
    }

    final id = sha1
        .convert(utf8.encode('$peerPublicKey@$endpointHost:$endpointPort'))
        .toString()
        .substring(0, 12);

    return MozillaProfile(
      id: id,
      name: customName?.isNotEmpty == true
          ? customName!
          : 'Mozilla VPN ($endpointHost)',
      privateKey: privateKey,
      peerPublicKey: peerPublicKey,
      endpointHost: endpointHost,
      endpointPort: endpointPort,
      localAddresses: addresses,
      dnsServers: dns.isNotEmpty ? dns : const ['10.64.0.1'],
      mtu: mtu,
    );
  }

  static (String, int)? _parseEndpoint(String value) {
    try {
      final uri = Uri.parse('http://$value');
      if (uri.host.isEmpty) return null;
      return (uri.host, uri.hasPort ? uri.port : 51820);
    } catch (_) {
      return null;
    }
  }
}
