import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mozbridge_vpn/core/engine/singbox_config_builder.dart';
import 'package:mozbridge_vpn/core/models/vpn_server.dart';
import 'package:mozbridge_vpn/core/parser/proxy_uri_parser.dart';
import 'package:mozbridge_vpn/core/parser/wireguard_conf_parser.dart';
import 'package:mozbridge_vpn/core/services/latency_tester.dart';

void main() {
  group('ProxyUriParser', () {
    test('parses VLESS Reality URI', () {
      const uri =
          'vless://11111111-1111-1111-1111-111111111111@example.com:443?security=reality&sni=www.google.com&fp=chrome&pbk=abc123&sid=01ab&type=tcp#Germany-Reality';
      final server = ProxyUriParser.parseUri(uri);

      expect(server, isNotNull);
      expect(server!.protocol, VpnProtocol.vless);
      expect(server.host, 'example.com');
      expect(server.port, 443);
      expect(server.name, 'Germany-Reality');
      expect(server.singBoxOutbound['tls']['reality']['enabled'], true);
      expect(server.singBoxOutbound['tls']['reality']['public_key'], 'abc123');
    });

    test('parses VMess base64 JSON URI', () {
      final payload = jsonEncode({
        'v': '2',
        'ps': 'Iran-Relay-VMess',
        'add': 'vmess.example.com',
        'port': '8443',
        'id': '22222222-2222-2222-2222-222222222222',
        'aid': '0',
        'net': 'ws',
        'host': 'cdn.example.com',
        'path': '/ws',
        'tls': 'tls',
      });
      final uri = 'vmess://${base64Encode(utf8.encode(payload))}';
      final server = ProxyUriParser.parseUri(uri);

      expect(server, isNotNull);
      expect(server!.protocol, VpnProtocol.vmess);
      expect(server.name, 'Iran-Relay-VMess');
      expect(server.port, 8443);
      expect(server.singBoxOutbound['transport']['type'], 'ws');
    });

    test('parses base64 subscription with Trojan and Hysteria2', () {
      const raw = '''
trojan://secretpass@tr.example.com:443?sni=tr.example.com#Trojan-NL
hy2://hy2pass@hy.example.com:8443?sni=hy.example.com#Hy2-FI
''';
      final b64 = base64Encode(utf8.encode(raw));
      final servers = ProxyUriParser.parseSubscription(b64);

      expect(servers.length, 2);
      expect(servers[0].protocol, VpnProtocol.trojan);
      expect(servers[1].protocol, VpnProtocol.hysteria2);
    });
  });

  group('WireGuardConfParser', () {
    test('parses Mozilla VPN WireGuard .conf', () {
      const conf = '''
[Interface]
PrivateKey = cHJpdmF0ZWtleQ==
Address = 10.64.1.2/32, fc00:bbbb:bbbb:bb01::1/128
DNS = 10.64.0.1
MTU = 1280

[Peer]
PublicKey = cHVibGlja2V5
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = 185.213.154.68:51820
''';
      final profile = WireGuardConfParser.parse(conf, customName: 'Mozilla SE');
      expect(profile, isNotNull);
      expect(profile!.name, 'Mozilla SE');
      expect(profile.endpointHost, '185.213.154.68');
      expect(profile.endpointPort, 51820);
      expect(profile.mtu, 1280);
      expect(profile.localAddresses.length, 2);
    });
  });

  group('SingBoxConfigBuilder', () {
    test('builds chained detour config for Mozilla VPN over Free Iran Relay', () {
      final freeServer = ProxyUriParser.parseUri(
        'vless://11111111-1111-1111-1111-111111111111@relay.example.com:443?security=tls#Relay',
      )!;
      final mozProfile = WireGuardConfParser.parse('''
[Interface]
PrivateKey = priv123
Address = 10.64.1.2/32
[Peer]
PublicKey = pub123
Endpoint = 185.213.154.68:51820
''')!;

      final config = SingBoxConfigBuilder.build(
        mode: ConnectionMode.mozillaChained,
        freeServer: freeServer,
        mozillaProfile: mozProfile,
        options: const SingBoxConfigOptions(mixedPort: 10808, bypassIran: true),
      );

      final endpoints = config['endpoints'] as List;
      final wgEndpoint = endpoints.first as Map<String, dynamic>;
      final outbounds = config['outbounds'] as List;
      final relayOutbound = outbounds.first as Map<String, dynamic>;
      final dnsServers = (config['dns'] as Map)['servers'] as List;

      expect(wgEndpoint['type'], 'wireguard');
      expect(wgEndpoint['tag'], 'proxy');
      expect(wgEndpoint['detour'], 'relay');
      expect(relayOutbound['type'], 'vless');
      expect(relayOutbound['tag'], 'relay');
      expect((dnsServers.first as Map)['type'], 'https');
    });
  });

  group('LatencyTester', () {
    test('measures local TCP socket latency and sorts reachable first', () async {
      final serverSocket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(serverSocket.close);

      final reachable = ProxyUriParser.parseUri(
        'trojan://pass@127.0.0.1:${serverSocket.port}#Local',
      )!;
      final unreachable = ProxyUriParser.parseUri(
        'trojan://pass@127.0.0.1:1#Dead',
      )!;

      final sorted = await LatencyTester.testAll(
        [unreachable, reachable],
        timeout: const Duration(milliseconds: 500),
      );

      expect(sorted.first.name, 'Local');
      expect(sorted.first.pingMs, greaterThan(0));
      expect(sorted.last.pingMs, -1);
    });
  });
}
