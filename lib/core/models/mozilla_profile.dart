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

  /// Converts this Mozilla VPN WireGuard profile into a sing-box WireGuard outbound.
  /// If [detourTag] is provided, WireGuard UDP/TCP traffic is routed through that outbound
  /// (e.g., an Iran-working VLESS/Trojan relay).
  Map<String, dynamic> toSingBoxOutbound({
    String tag = 'mozilla-vpn',
    String? detourTag,
  }) {
    final outbound = <String, dynamic>{
      'type': 'wireguard',
      'tag': tag,
      'server': endpointHost,
      'server_port': endpointPort,
      'local_address': localAddresses,
      'private_key': privateKey,
      'peer_public_key': peerPublicKey,
      'mtu': mtu,
    };

    if (detourTag != null && detourTag.isNotEmpty) {
      outbound['detour'] = detourTag;
    }

    return outbound;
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
