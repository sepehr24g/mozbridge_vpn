import 'dart:convert';
import '../models/mozilla_profile.dart';
import '../models/vpn_server.dart';

enum ConnectionMode {
  /// Connect directly using a free Iran-working server (VLESS/VMess/Trojan/Hysteria2/SS).
  freeServer,

  /// Connect directly to Mozilla VPN (WireGuard).
  mozillaDirect,

  /// Tunnel Mozilla VPN (WireGuard) through a free Iran-working relay server (detour).
  mozillaChained,
}

class SingBoxConfigOptions {
  final int mixedPort;
  final bool enableTun;
  final bool bypassIran;
  final String logLevel;

  const SingBoxConfigOptions({
    this.mixedPort = 10808,
    this.enableTun = false,
    this.bypassIran = true,
    this.logLevel = 'info',
  });
}

class SingBoxConfigBuilder {
  static Map<String, dynamic> build({
    required ConnectionMode mode,
    VpnServer? freeServer,
    MozillaProfile? mozillaProfile,
    SingBoxConfigOptions options = const SingBoxConfigOptions(),
  }) {
    final endpoints = <Map<String, dynamic>>[];
    final outbounds = <Map<String, dynamic>>[];

    switch (mode) {
      case ConnectionMode.freeServer:
        if (freeServer == null) {
          throw ArgumentError('freeServer is required for ConnectionMode.freeServer');
        }
        outbounds.add(freeServer.toSingBoxOutbound(tag: 'proxy'));
        break;

      case ConnectionMode.mozillaDirect:
        if (mozillaProfile == null) {
          throw ArgumentError('mozillaProfile is required for ConnectionMode.mozillaDirect');
        }
        endpoints.add(mozillaProfile.toSingBoxEndpoint(tag: 'proxy'));
        break;

      case ConnectionMode.mozillaChained:
        if (freeServer == null || mozillaProfile == null) {
          throw ArgumentError(
            'Both freeServer and mozillaProfile are required for ConnectionMode.mozillaChained',
          );
        }
        // Mozilla VPN WireGuard endpoint routes through 'relay' (the Iran-working free server).
        endpoints.add(
          mozillaProfile.toSingBoxEndpoint(tag: 'proxy', detourTag: 'relay'),
        );
        outbounds.add(freeServer.toSingBoxOutbound(tag: 'relay'));
        break;
    }

    outbounds.add({'type': 'direct', 'tag': 'direct'});

    final inbounds = <Map<String, dynamic>>[
      {
        'type': 'mixed',
        'tag': 'mixed-in',
        'listen': '127.0.0.1',
        'listen_port': options.mixedPort,
      },
    ];

    if (options.enableTun) {
      inbounds.add({
        'type': 'tun',
        'tag': 'tun-in',
        'interface_name': 'mozbridge-tun',
        'address': ['172.19.0.1/30'],
        'mtu': 1420,
        'auto_route': true,
        'strict_route': true,
      });
    }

    final routeRules = <Map<String, dynamic>>[
      {'action': 'sniff'},
      {'protocol': 'dns', 'action': 'hijack-dns'},
      {'ip_is_private': true, 'outbound': 'direct'},
    ];

    if (options.bypassIran) {
      routeRules.add({
        'domain_suffix': ['.ir'],
        'outbound': 'direct',
      });
    }

    final config = <String, dynamic>{
      'log': {
        'level': options.logLevel,
        'timestamp': true,
      },
      'dns': {
        'servers': [
          {
            'type': 'https',
            'tag': 'dns-remote',
            'server': '1.1.1.1',
            'detour': 'proxy',
          },
          {
            'type': 'udp',
            'tag': 'dns-direct',
            'server': '223.5.5.5',
          },
        ],
        'rules': [
          if (options.bypassIran)
            {
              'domain_suffix': ['.ir'],
              'server': 'dns-direct',
            },
        ],
        'final': 'dns-remote',
      },
      'inbounds': inbounds,
      if (endpoints.isNotEmpty) 'endpoints': endpoints,
      'outbounds': outbounds,
      'route': {
        'rules': routeRules,
        'final': 'proxy',
        'auto_detect_interface': true,
        'default_domain_resolver': 'dns-direct',
      },
    };

    return config;
  }

  static String buildJson({
    required ConnectionMode mode,
    VpnServer? freeServer,
    MozillaProfile? mozillaProfile,
    SingBoxConfigOptions options = const SingBoxConfigOptions(),
  }) {
    final map = build(
      mode: mode,
      freeServer: freeServer,
      mozillaProfile: mozillaProfile,
      options: options,
    );
    return const JsonEncoder.withIndent('  ').convert(map);
  }
}
