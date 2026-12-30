import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/mozilla_profile.dart';
import '../parser/wireguard_conf_parser.dart';

class MozillaLoginResult {
  final String email;
  final List<MozillaProfile> profiles;

  MozillaLoginResult({
    required this.email,
    required this.profiles,
  });
}

class MozillaVpnService {
  static const _profilesKey = 'mozilla_vpn_profiles_v1';
  static const _selectedProfileIdKey = 'mozilla_vpn_selected_id_v1';

  /// Official Mozilla Guardian / VPN OAuth endpoint.
  static const guardianBaseUrl = 'https://vpn.mozilla.org';

  HttpServer? _activeCallbackServer;

  Future<List<MozillaProfile>> loadProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => MozillaProfile.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveProfiles(List<MozillaProfile> profiles) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _profilesKey,
      jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  Future<String?> loadSelectedProfileId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_selectedProfileIdKey);
  }

  Future<void> saveSelectedProfileId(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove(_selectedProfileIdKey);
    } else {
      await prefs.setString(_selectedProfileIdKey, id);
    }
  }

  /// Imports a WireGuard `.conf` exported from Mozilla VPN / mozwire.
  MozillaProfile? parseWireGuardConfig(String confText, {String? customName}) {
    return WireGuardConfParser.parse(confText, customName: customName);
  }

  /// Generates a PKCE code_verifier & code_challenge for Mozilla Guardian login.
  static ({String verifier, String challenge, String loginUrl}) createPkceLogin({
    int redirectPort = 0,
  }) {
    final rand = Random.secure();
    final bytes = List<int>.generate(32, (_) => rand.nextInt(256));
    final verifier = base64UrlEncode(bytes).replaceAll('=', '');
    final digest = sha256.convert(utf8.encode(verifier));
    final challenge = base64UrlEncode(digest.bytes).replaceAll('=', '');

    final uri = Uri.parse('$guardianBaseUrl/api/v2/vpn/login/linux').replace(
      queryParameters: {
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        if (redirectPort > 0) 'port': redirectPort.toString(),
      },
    );

    return (
      verifier: verifier,
      challenge: challenge,
      loginUrl: uri.toString(),
    );
  }

  void cancelPendingLogin() {
    _activeCallbackServer?.close(force: true);
    _activeCallbackServer = null;
  }

  /// Runs the full Mozilla VPN OAuth2 PKCE flow:
  /// 1. Starts a local loopback HTTP callback server
  /// 2. Opens Firefox Account login in browser
  /// 3. Exchanges code for Guardian token
  /// 4. Generates WireGuard keypair using sing-box
  /// 5. Registers device & fetches Mozilla VPN WireGuard servers
  Future<MozillaLoginResult> loginAndFetchServers({
    required String singBoxExecutable,
    int? localProxyPort,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    cancelPendingLogin();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _activeCallbackServer = server;

    final pkce = createPkceLogin(redirectPort: server.port);
    final launched = await launchUrl(
      Uri.parse(pkce.loginUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      cancelPendingLogin();
      throw Exception('امکان باز کردن مرورگر برای ورود به اکانت فایرفاکس وجود نداشت.');
    }

    String? authCode;
    try {
      await for (final request in server.timeout(timeout)) {
        final code = request.uri.queryParameters['code'];
        if (code != null && code.isNotEmpty) {
          authCode = code;
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.html
            ..write('''
<!DOCTYPE html>
<html lang="fa" dir="rtl">
<head><meta charset="utf-8"><title>MozBridge VPN</title></head>
<body style="font-family:sans-serif;background:#0f172a;color:#f8fafc;text-align:center;padding-top:60px;">
  <h2>ورود به Mozilla VPN با موفقیت انجام شد!</h2>
  <p>این صفحه را ببندید و به برنامه MozBridge VPN برگردید.</p>
</body>
</html>
''');
          await request.response.close();
          break;
        } else {
          request.response
            ..statusCode = 400
            ..write('Missing code');
          await request.response.close();
        }
      }
    } finally {
      cancelPendingLogin();
    }

    if (authCode == null || authCode.isEmpty) {
      throw Exception('کد تایید از مرورگر دریافت نشد (لغو یا اتمام زمان).');
    }

    final client = HttpClient();
    if (localProxyPort != null && localProxyPort > 0) {
      client.findProxy = (_) => 'PROXY 127.0.0.1:$localProxyPort';
    }

    try {
      // 1. Exchange PKCE code for Guardian token
      final verifyRes = await _postJson(
        client,
        '$guardianBaseUrl/api/v2/vpn/login/verify',
        {'code': authCode, 'code_verifier': pkce.verifier},
      );
      final token = verifyRes['token'] as String?;
      final userMap = verifyRes['user'] as Map<String, dynamic>?;
      final email = (userMap?['email'] as String?) ?? 'Mozilla User';
      if (token == null || token.isEmpty) {
        throw Exception('توکن Mozilla VPN دریافت نشد. مطمئن شوید اشتراک فعال Mozilla VPN دارید.');
      }

      // 2. Generate WireGuard keypair using sing-box
      final keypair = await _generateWireGuardKeypair(singBoxExecutable);

      // 3. Register device
      final deviceRes = await _postJson(
        client,
        '$guardianBaseUrl/api/v1/vpn/device',
        {
          'name': 'MozBridge-${Platform.operatingSystem}',
          'pubkey': keypair.publicKey,
        },
        bearerToken: token,
      );

      final ipv4 = (deviceRes['ipv4_address'] as String?) ?? '';
      final ipv6 = (deviceRes['ipv6_address'] as String?) ?? '';
      final localAddresses = [
        if (ipv4.isNotEmpty) ipv4,
        if (ipv6.isNotEmpty) ipv6,
      ];
      if (localAddresses.isEmpty) {
        throw Exception('آدرس داخلی WireGuard از سرور موزیلا دریافت نشد.');
      }

      // 4. Fetch server list
      final serversRes = await _getJson(
        client,
        '$guardianBaseUrl/api/v1/vpn/servers',
        bearerToken: token,
      );

      final countries = (serversRes['countries'] as List?) ?? [];
      final profiles = <MozillaProfile>[];

      for (final country in countries) {
        final cMap = country as Map<String, dynamic>;
        final countryName = (cMap['name'] as String?) ?? '';
        final countryCode = (cMap['code'] as String?) ?? '';
        final cities = (cMap['cities'] as List?) ?? [];

        for (final city in cities) {
          final cityMap = city as Map<String, dynamic>;
          final cityName = (cityMap['name'] as String?) ?? '';
          final servers = (cityMap['servers'] as List?) ?? [];
          if (servers.isEmpty) continue;

          final srv = servers.first as Map<String, dynamic>;
          final host = (srv['ipv4_addr_in'] as String?) ?? '';
          final pubKey = (srv['public_key'] as String?) ?? '';
          final portRanges = (srv['port_ranges'] as List?) ?? [];
          int port = 51820;
          if (portRanges.isNotEmpty && portRanges.first is List) {
            final firstRange = portRanges.first as List;
            if (firstRange.isNotEmpty && firstRange.first is int) {
              port = firstRange.first as int;
            }
          }

          if (host.isEmpty || pubKey.isEmpty) continue;

          final id = sha1
              .convert(utf8.encode('$pubKey@$host:$port'))
              .toString()
              .substring(0, 12);

          profiles.add(
            MozillaProfile(
              id: id,
              name: '$countryName - $cityName',
              privateKey: keypair.privateKey,
              peerPublicKey: pubKey,
              endpointHost: host,
              endpointPort: port,
              localAddresses: localAddresses,
              countryCode: countryCode,
              cityName: cityName,
            ),
          );
        }
      }

      if (profiles.isEmpty) {
        throw Exception('هیچ سروری از حساب Mozilla VPN دریافت نشد.');
      }

      return MozillaLoginResult(email: email, profiles: profiles);
    } finally {
      client.close(force: true);
    }
  }

  Future<({String privateKey, String publicKey})> _generateWireGuardKeypair(
    String singBoxExecutable,
  ) async {
    final result = await Process.run(
      singBoxExecutable,
      ['generate', 'wg-keypair'],
      runInShell: false,
    );
    if (result.exitCode != 0) {
      throw Exception('برای ساخت کلید WireGuard فایل sing-box نیاز است: ${result.stderr}');
    }
    final out = result.stdout.toString();
    String? priv;
    String? pub;
    for (final line in out.split('\n')) {
      if (line.startsWith('PrivateKey:')) {
        priv = line.substring('PrivateKey:'.length).trim();
      } else if (line.startsWith('PublicKey:')) {
        pub = line.substring('PublicKey:'.length).trim();
      }
    }
    if (priv == null || pub == null) {
      throw Exception('خطا در خواندن خروجی wg-keypair از sing-box');
    }
    return (privateKey: priv, publicKey: pub);
  }

  Future<Map<String, dynamic>> _postJson(
    HttpClient client,
    String url,
    Map<String, dynamic> body, {
    String? bearerToken,
  }) async {
    final req = await client.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType.json;
    if (bearerToken != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
    }
    req.write(jsonEncode(body));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Mozilla API HTTP ${res.statusCode}: $text');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _getJson(
    HttpClient client,
    String url, {
    String? bearerToken,
  }) async {
    final req = await client.getUrl(Uri.parse(url));
    if (bearerToken != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $bearerToken');
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Mozilla API HTTP ${res.statusCode}: $text');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }
}
