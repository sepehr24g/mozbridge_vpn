enum VpnProtocol {
  vless,
  vmess,
  trojan,
  shadowsocks,
  hysteria2,
  wireguard,
}

extension VpnProtocolLabel on VpnProtocol {
  String get label {
    switch (this) {
      case VpnProtocol.vless:
        return 'VLESS';
      case VpnProtocol.vmess:
        return 'VMess';
      case VpnProtocol.trojan:
        return 'Trojan';
      case VpnProtocol.shadowsocks:
        return 'SS';
      case VpnProtocol.hysteria2:
        return 'Hysteria2';
      case VpnProtocol.wireguard:
        return 'WireGuard';
    }
  }
}

class VpnServer {
  final String id;
  final String name;
  final VpnProtocol protocol;
  final String host;
  final int port;
  final String rawUri;
  final String? sourceUrl;
  final Map<String, dynamic> singBoxOutbound;

  /// Measured TCP/TLS latency in milliseconds. Null = untested, -1 = unreachable/timeout.
  int? pingMs;

  VpnServer({
    required this.id,
    required this.name,
    required this.protocol,
    required this.host,
    required this.port,
    required this.rawUri,
    required this.singBoxOutbound,
    this.sourceUrl,
    this.pingMs,
  });

  bool get isReachable => pingMs != null && pingMs! > 0;

  Map<String, dynamic> toSingBoxOutbound({String tag = 'proxy', String? detour}) {
    final copy = Map<String, dynamic>.from(singBoxOutbound);
    copy['tag'] = tag;
    if (detour != null && detour.isNotEmpty) {
      copy['detour'] = detour;
    }
    return copy;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'protocol': protocol.name,
        'host': host,
        'port': port,
        'rawUri': rawUri,
        'sourceUrl': sourceUrl,
        'singBoxOutbound': singBoxOutbound,
        'pingMs': pingMs,
      };

  factory VpnServer.fromJson(Map<String, dynamic> json) {
    return VpnServer(
      id: json['id'] as String,
      name: json['name'] as String,
      protocol: VpnProtocol.values.firstWhere(
        (p) => p.name == json['protocol'],
        orElse: () => VpnProtocol.vless,
      ),
      host: json['host'] as String,
      port: json['port'] as int,
      rawUri: json['rawUri'] as String,
      sourceUrl: json['sourceUrl'] as String?,
      singBoxOutbound: Map<String, dynamic>.from(json['singBoxOutbound'] as Map),
      pingMs: json['pingMs'] as int?,
    );
  }
}
