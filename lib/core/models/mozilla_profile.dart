class MozillaProfile {
  final String id;
  final String name;
  final String privateKey;
  final String peerPublicKey;
  final String endpointHost;
  final int endpointPort;
  final List<String> localAddresses;
  final List<String> dnsServers;
  final int mtu;
  final String? reserved;
  final String? countryCode;
  final String? cityName;

  const MozillaProfile({
    required this.id,
    required this.name,
    required this.privateKey,
    required this.peerPublicKey,
    required this.endpointHost,
    required this.endpointPort,
    required this.localAddresses,
    this.dnsServers = const ['10.64.0.1'],
    this.mtu = 1420,
    this.reserved,
    this.countryCode,
    this.cityName,
  });

  /// Converts this Mozilla VPN WireGuard profile into a sing-box 1.11+/1.14+
  /// `wireguard` endpoint object.
  /// If [detourTag] is provided, WireGuard traffic is routed through that outbound
  /// (e.g., an Iran-working VLESS/Trojan/SS relay).
  Map<String, dynamic> toSingBoxEndpoint({
    String tag = 'proxy',
    String? detourTag,
  }) {
    final endpoint = <String, dynamic>{
      'type': 'wireguard',
      'tag': tag,
      'address': localAddresses,
      'private_key': privateKey,
      'mtu': mtu,
      'peers': [
        {
          'address': endpointHost,
          'port': endpointPort,
          'public_key': peerPublicKey,
          'allowed_ips': ['0.0.0.0/0', '::/0'],
        },
      ],
    };

    if (detourTag != null && detourTag.isNotEmpty) {
      endpoint['detour'] = detourTag;
    }

    return endpoint;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'privateKey': privateKey,
        'peerPublicKey': peerPublicKey,
        'endpointHost': endpointHost,
        'endpointPort': endpointPort,
        'localAddresses': localAddresses,
        'dnsServers': dnsServers,
        'mtu': mtu,
        'reserved': reserved,
        'countryCode': countryCode,
        'cityName': cityName,
      };

  factory MozillaProfile.fromJson(Map<String, dynamic> json) {
    return MozillaProfile(
      id: json['id'] as String,
      name: json['name'] as String,
      privateKey: json['privateKey'] as String,
      peerPublicKey: json['peerPublicKey'] as String,
      endpointHost: json['endpointHost'] as String,
      endpointPort: json['endpointPort'] as int,
      localAddresses: List<String>.from(json['localAddresses'] as List),
      dnsServers: json['dnsServers'] != null
          ? List<String>.from(json['dnsServers'] as List)
          : const ['10.64.0.1'],
      mtu: (json['mtu'] as int?) ?? 1420,
      reserved: json['reserved'] as String?,
      countryCode: json['countryCode'] as String?,
      cityName: json['cityName'] as String?,
    );
  }
}
