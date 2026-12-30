import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../models/vpn_server.dart';

class ProxyUriParser {
  /// Parses a subscription payload (either base64-encoded or plain text lines)
  /// into a deduplicated list of [VpnServer] entries.
  static List<VpnServer> parseSubscription(String rawBody, {String? sourceUrl}) {
    final decoded = _tryDecodeBase64Subscription(rawBody.trim());
    final lines = decoded
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.startsWith('#') && !e.startsWith('//'));

    final servers = <VpnServer>[];
    final seenIds = <String>{};

    for (final line in lines) {
      final server = parseUri(line, sourceUrl: sourceUrl);
      if (server != null && seenIds.add(server.id)) {
        servers.add(server);
      }
    }
    return servers;
  }

  static String _tryDecodeBase64Subscription(String input) {
    if (input.contains('://')) {
      return input;
    }
    try {
      final normalized = base64.normalize(input.replaceAll(RegExp(r'\s+'), ''));
      final bytes = base64.decode(normalized);
      final text = utf8.decode(bytes, allowMalformed: true);
      if (text.contains('://')) {
        return text;
      }
    } catch (_) {
      // Not base64, return original text.
    }
    return input;
  }

  static VpnServer? parseUri(String rawUri, {String? sourceUrl}) {
    final trimmed = rawUri.trim();
    if (trimmed.startsWith('vless://')) {
      return _parseVless(trimmed, sourceUrl: sourceUrl);
    } else if (trimmed.startsWith('vmess://')) {
      return _parseVmess(trimmed, sourceUrl: sourceUrl);
    } else if (trimmed.startsWith('trojan://')) {
      return _parseTrojan(trimmed, sourceUrl: sourceUrl);
    } else if (trimmed.startsWith('ss://')) {
      return _parseShadowsocks(trimmed, sourceUrl: sourceUrl);
    } else if (trimmed.startsWith('hy2://') || trimmed.startsWith('hysteria2://')) {
      return _parseHysteria2(trimmed, sourceUrl: sourceUrl);
    }
    return null;
  }

  static String _stableId(String rawUri) {
    return sha1.convert(utf8.encode(rawUri)).toString().substring(0, 12);
  }

  static String _decodeFragment(Uri uri, String fallback) {
    if (uri.fragment.isEmpty) return fallback;
    try {
      return Uri.decodeComponent(uri.fragment).trim();
    } catch (_) {
      return uri.fragment.trim();
    }
  }

  static VpnServer? _parseVless(String rawUri, {String? sourceUrl}) {
    try {
      final uri = Uri.parse(rawUri);
      final host = uri.host;
      final port = uri.hasPort ? uri.port : 443;
      final uuid = Uri.decodeComponent(uri.userInfo);
      if (host.isEmpty || uuid.isEmpty) return null;

      final q = uri.queryParameters;
      final name = _decodeFragment(uri, 'VLESS $host:$port');
      final security = q['security'] ?? 'none';
      final network = q['type'] ?? 'tcp';
      final flow = q['flow'] ?? '';

      final outbound = <String, dynamic>{
        'type': 'vless',
        'server': host,
        'server_port': port,
        'uuid': uuid,
      };

      if (flow.isNotEmpty) {
        outbound['flow'] = flow;
      }

      if (security == 'tls' || security == 'reality') {
        final tls = <String, dynamic>{
          'enabled': true,
          'server_name': q['sni']?.isNotEmpty == true ? q['sni'] : host,
          if (q['allowInsecure'] == '1' || q['insecure'] == '1') 'insecure': true,
        };
        if (q['fp']?.isNotEmpty == true) {
          tls['utls'] = {'enabled': true, 'fingerprint': q['fp']};
        }
        if (q['alpn']?.isNotEmpty == true) {
          tls['alpn'] = q['alpn']!.split(',').map((e) => e.trim()).toList();
        }
        if (security == 'reality') {
          tls['reality'] = {
            'enabled': true,
            'public_key': q['pbk'] ?? '',
            'short_id': q['sid'] ?? '',
          };
        }
        outbound['tls'] = tls;
      }

      final transport = _buildTransport(network, q, host);
      if (transport != null) {
        outbound['transport'] = transport;
      }

      return VpnServer(
        id: _stableId(rawUri),
        name: name,
        protocol: VpnProtocol.vless,
        host: host,
        port: port,
        rawUri: rawUri,
        sourceUrl: sourceUrl,
        singBoxOutbound: outbound,
      );
    } catch (_) {
      return null;
    }
  }

  static VpnServer? _parseVmess(String rawUri, {String? sourceUrl}) {
    try {
      final b64 = rawUri.substring('vmess://'.length).trim();
      final jsonStr = utf8.decode(base64.decode(base64.normalize(b64)));
      final map = jsonDecode(jsonStr) as Map<String, dynamic>;

      final host = (map['add'] ?? '').toString().trim();
      final port = int.tryParse((map['port'] ?? '').toString()) ?? 443;
      final uuid = (map['id'] ?? '').toString().trim();
      if (host.isEmpty || uuid.isEmpty) return null;

      final name = (map['ps'] ?? '').toString().trim().isNotEmpty
          ? map['ps'].toString().trim()
          : 'VMess $host:$port';
      final alterId = int.tryParse((map['aid'] ?? '0').toString()) ?? 0;
      final security = (map['scy'] ?? 'auto').toString();
      final net = (map['net'] ?? 'tcp').toString();
      final tlsMode = (map['tls'] ?? '').toString();

      final outbound = <String, dynamic>{
        'type': 'vmess',
        'server': host,
        'server_port': port,
        'uuid': uuid,
        'alter_id': alterId,
        'security': security.isEmpty ? 'auto' : security,
      };

      if (tlsMode == 'tls') {
        final sni = (map['sni'] ?? '').toString().trim();
        final hostHeader = (map['host'] ?? '').toString().trim();
        outbound['tls'] = {
          'enabled': true,
          'server_name': sni.isNotEmpty ? sni : (hostHeader.isNotEmpty ? hostHeader : host),
          if ((map['fp'] ?? '').toString().isNotEmpty)
            'utls': {'enabled': true, 'fingerprint': map['fp'].toString()},
        };
      }

      final transport = _buildTransport(net, {
        'path': (map['path'] ?? '').toString(),
        'host': (map['host'] ?? '').toString(),
        'serviceName': (map['path'] ?? '').toString(),
      }, host);
      if (transport != null) {
        outbound['transport'] = transport;
      }

      return VpnServer(
        id: _stableId(rawUri),
        name: name,
        protocol: VpnProtocol.vmess,
        host: host,
        port: port,
        rawUri: rawUri,
        sourceUrl: sourceUrl,
        singBoxOutbound: outbound,
      );
    } catch (_) {
      return null;
    }
  }

  static VpnServer? _parseTrojan(String rawUri, {String? sourceUrl}) {
    try {
      final uri = Uri.parse(rawUri);
      final host = uri.host;
      final port = uri.hasPort ? uri.port : 443;
      final password = Uri.decodeComponent(uri.userInfo);
      if (host.isEmpty || password.isEmpty) return null;

      final q = uri.queryParameters;
      final name = _decodeFragment(uri, 'Trojan $host:$port');
      final network = q['type'] ?? 'tcp';

      final outbound = <String, dynamic>{
        'type': 'trojan',
        'server': host,
        'server_port': port,
        'password': password,
        'tls': {
          'enabled': true,
          'server_name': q['sni']?.isNotEmpty == true ? q['sni'] : host,
          if (q['fp']?.isNotEmpty == true)
            'utls': {'enabled': true, 'fingerprint': q['fp']},
          if (q['allowInsecure'] == '1' || q['insecure'] == '1') 'insecure': true,
        },
      };

      final transport = _buildTransport(network, q, host);
      if (transport != null) {
        outbound['transport'] = transport;
      }

      return VpnServer(
        id: _stableId(rawUri),
        name: name,
        protocol: VpnProtocol.trojan,
        host: host,
        port: port,
        rawUri: rawUri,
        sourceUrl: sourceUrl,
        singBoxOutbound: outbound,
      );
    } catch (_) {
      return null;
    }
  }

  static VpnServer? _parseShadowsocks(String rawUri, {String? sourceUrl}) {
    try {
      final withoutScheme = rawUri.substring('ss://'.length);
      final hashIndex = withoutScheme.indexOf('#');
      final mainPart = hashIndex >= 0 ? withoutScheme.substring(0, hashIndex) : withoutScheme;
      final fragment = hashIndex >= 0 ? Uri.decodeComponent(withoutScheme.substring(hashIndex + 1)) : '';

      final queryIndex = mainPart.indexOf('?');
      final corePart = queryIndex >= 0 ? mainPart.substring(0, queryIndex) : mainPart;

      String method;
      String password;
      String host;
      int port;

      if (corePart.contains('@')) {
        // SIP002: base64(method:password)@host:port or method:password@host:port
        final atIndex = corePart.lastIndexOf('@');
        final userInfo = corePart.substring(0, atIndex);
        final hostPort = corePart.substring(atIndex + 1);
        final decodedUser = userInfo.contains(':')
            ? userInfo
            : utf8.decode(base64.decode(base64.normalize(userInfo)));
        final colonIdx = decodedUser.indexOf(':');
        if (colonIdx < 0) return null;
        method = decodedUser.substring(0, colonIdx);
        password = decodedUser.substring(colonIdx + 1);

        final parsedHostPort = Uri.parse('http://$hostPort');
        host = parsedHostPort.host;
        port = parsedHostPort.port;
      } else {
        // Legacy: base64(method:password@host:port)
        final decoded = utf8.decode(base64.decode(base64.normalize(corePart)));
        final atIndex = decoded.lastIndexOf('@');
        if (atIndex < 0) return null;
        final userInfo = decoded.substring(0, atIndex);
        final hostPort = decoded.substring(atIndex + 1);
        final colonIdx = userInfo.indexOf(':');
        if (colonIdx < 0) return null;
        method = userInfo.substring(0, colonIdx);
        password = userInfo.substring(colonIdx + 1);
        final parsedHostPort = Uri.parse('http://$hostPort');
        host = parsedHostPort.host;
        port = parsedHostPort.port;
      }

      if (host.isEmpty || port <= 0) return null;

      return VpnServer(
        id: _stableId(rawUri),
        name: fragment.isNotEmpty ? fragment : 'SS $host:$port',
        protocol: VpnProtocol.shadowsocks,
        host: host,
        port: port,
        rawUri: rawUri,
        sourceUrl: sourceUrl,
        singBoxOutbound: {
          'type': 'shadowsocks',
          'server': host,
          'server_port': port,
          'method': method,
          'password': password,
        },
      );
    } catch (_) {
      return null;
    }
  }

  static VpnServer? _parseHysteria2(String rawUri, {String? sourceUrl}) {
    try {
      final normalized = rawUri.replaceFirst('hy2://', 'hysteria2://');
      final uri = Uri.parse(normalized);
      final host = uri.host;
      final port = uri.hasPort ? uri.port : 443;
      final password = Uri.decodeComponent(uri.userInfo);
      if (host.isEmpty || password.isEmpty) return null;

      final q = uri.queryParameters;
      final name = _decodeFragment(uri, 'Hysteria2 $host:$port');

      final outbound = <String, dynamic>{
        'type': 'hysteria2',
        'server': host,
        'server_port': port,
        'password': password,
        'tls': {
          'enabled': true,
          'server_name': q['sni']?.isNotEmpty == true ? q['sni'] : host,
          if (q['insecure'] == '1') 'insecure': true,
        },
      };

      if (q['obfs']?.isNotEmpty == true) {
        outbound['obfs'] = {
          'type': q['obfs'],
          if (q['obfs-password']?.isNotEmpty == true) 'password': q['obfs-password'],
        };
      }

      return VpnServer(
        id: _stableId(rawUri),
        name: name,
        protocol: VpnProtocol.hysteria2,
        host: host,
        port: port,
        rawUri: rawUri,
        sourceUrl: sourceUrl,
        singBoxOutbound: outbound,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic>? _buildTransport(
    String network,
    Map<String, String> q,
    String defaultHost,
  ) {
    switch (network) {
      case 'ws':
        final hostHeader = q['host']?.isNotEmpty == true ? q['host']! : defaultHost;
        final path = q['path']?.isNotEmpty == true ? q['path']! : '/';
        return {
          'type': 'ws',
          'path': path,
          'headers': {'Host': hostHeader},
        };
      case 'grpc':
        final serviceName = q['serviceName']?.isNotEmpty == true ? q['serviceName']! : 'grpc';
        return {
          'type': 'grpc',
          'service_name': serviceName,
        };
      case 'http':
      case 'h2':
        return {
          'type': 'http',
          if (q['host']?.isNotEmpty == true) 'host': [q['host']],
          if (q['path']?.isNotEmpty == true) 'path': q['path'],
        };
      default:
        return null;
    }
  }
}
