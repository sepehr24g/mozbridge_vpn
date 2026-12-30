import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/vpn_server.dart';
import '../parser/proxy_uri_parser.dart';

class SubscriptionSource {
  final String name;
  final String url;
  bool enabled;

  SubscriptionSource({
    required this.name,
    required this.url,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'url': url,
        'enabled': enabled,
      };

  factory SubscriptionSource.fromJson(Map<String, dynamic> json) {
    return SubscriptionSource(
      name: json['name'] as String,
      url: json['url'] as String,
      enabled: (json['enabled'] as bool?) ?? true,
    );
  }
}

class SubscriptionFetchResult {
  final List<VpnServer> servers;
  final Map<String, String> errors;

  SubscriptionFetchResult({
    required this.servers,
    required this.errors,
  });
}

class SubscriptionService {
  static const _sourcesKey = 'subscription_sources_v1';
  static const _cachedServersKey = 'cached_servers_v1';

  /// Default public GitHub subscription sources (users can edit, disable, or add their own).
  static List<SubscriptionSource> defaultSources() => [
        SubscriptionSource(
          name: 'BarBaari / V2Ray-Config (GitHub)',
          url: 'https://raw.githubusercontent.com/barry-far/V2ray-Config/main/Sub1.txt',
          enabled: true,
        ),
        SubscriptionSource(
          name: 'Epodonios / v2ray-configs (GitHub)',
          url: 'https://raw.githubusercontent.com/Epodonios/v2ray-configs/main/Sub1.txt',
          enabled: true,
        ),
        SubscriptionSource(
          name: 'Mahdibland / V2RayAggregator (GitHub)',
          url: 'https://raw.githubusercontent.com/mahdibland/V2RayAggregator/master/sub/sub_merge.txt',
          enabled: false,
        ),
      ];

  final http.Client _client;

  SubscriptionService({http.Client? client}) : _client = client ?? http.Client();

  Future<List<SubscriptionSource>> loadSources() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sourcesKey);
    if (raw == null || raw.isEmpty) {
      final defaults = defaultSources();
      await saveSources(defaults);
      return defaults;
    }
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => SubscriptionSource.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return defaultSources();
    }
  }

  Future<void> saveSources(List<SubscriptionSource> sources) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _sourcesKey,
      jsonEncode(sources.map((s) => s.toJson()).toList()),
    );
  }

  Future<List<VpnServer>> loadCachedServers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cachedServersKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => VpnServer.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedServers(List<VpnServer> servers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cachedServersKey,
      jsonEncode(servers.map((s) => s.toJson()).toList()),
    );
  }

  Future<SubscriptionFetchResult> fetchAll(
    List<SubscriptionSource> sources, {
    int maxServersPerSource = 80,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final allServers = <VpnServer>[];
    final seenIds = <String>{};
    final errors = <String, String>{};

    for (final source in sources.where((s) => s.enabled)) {
      try {
        final response = await _client
            .get(Uri.parse(source.url))
            .timeout(timeout);
        if (response.statusCode == 200) {
          final parsed = ProxyUriParser.parseSubscription(
            response.body,
            sourceUrl: source.url,
          );
          int count = 0;
          for (final server in parsed) {
            if (seenIds.add(server.id)) {
              allServers.add(server);
              count++;
              if (count >= maxServersPerSource) break;
            }
          }
        } else {
          errors[source.name] = 'HTTP ${response.statusCode}';
        }
      } catch (e) {
        errors[source.name] = e.toString();
      }
    }

    if (allServers.isNotEmpty) {
      await saveCachedServers(allServers);
    }

    return SubscriptionFetchResult(servers: allServers, errors: errors);
  }
}
