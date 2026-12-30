import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/mozilla_profile.dart';
import '../parser/wireguard_conf_parser.dart';

class MozillaVpnService {
  static const _profilesKey = 'mozilla_vpn_profiles_v1';
  static const _selectedProfileIdKey = 'mozilla_vpn_selected_id_v1';

  /// Official Mozilla Guardian / VPN OAuth login endpoint (uses PKCE).
  static const guardianBaseUrl = 'https://vpn.mozilla.org';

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
}
