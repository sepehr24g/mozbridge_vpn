import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../engine/singbox_config_builder.dart';
import '../engine/vpn_engine.dart';
import '../models/mozilla_profile.dart';
import '../models/vpn_server.dart';
import '../mozilla/mozilla_vpn_service.dart';
import '../parser/proxy_uri_parser.dart';
import '../services/latency_tester.dart';
import '../services/subscription_service.dart';

class VpnController extends ChangeNotifier {
  final SubscriptionService _subscriptionService;
  final MozillaVpnService _mozillaService;
  final VpnEngine _engine;

  List<SubscriptionSource> sources = [];
  List<VpnServer> servers = [];
  VpnServer? selectedServer;

  List<MozillaProfile> mozillaProfiles = [];
  MozillaProfile? selectedMozillaProfile;

  ConnectionMode connectionMode = ConnectionMode.freeServer;
  VpnConnectionState connectionState = VpnConnectionState.disconnected;

  bool isFetching = false;
  bool isPinging = false;
  bool isMozillaLoggingIn = false;
  String? mozillaEmail;
  int pingCompleted = 0;
  int pingTotal = 0;
  String? lastError;

  int mixedPort = 10808;
  bool enableTun = false;
  bool bypassIran = true;
  bool coreAvailable = false;
  String corePath = '';

  final List<String> logs = [];
  StreamSubscription<VpnConnectionState>? _stateSub;
  StreamSubscription<String>? _logSub;

  VpnController({
    SubscriptionService? subscriptionService,
    MozillaVpnService? mozillaService,
    VpnEngine? engine,
  })  : _subscriptionService = subscriptionService ?? SubscriptionService(),
        _mozillaService = mozillaService ?? MozillaVpnService(),
        _engine = engine ?? createPlatformVpnEngine() {
    _stateSub = _engine.stateStream.listen((state) {
      connectionState = state;
      notifyListeners();
    });
    _logSub = _engine.logStream.listen((line) {
      logs.add(line);
      if (logs.length > 300) {
        logs.removeAt(0);
      }
      notifyListeners();
    });
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    mixedPort = prefs.getInt('mixed_port') ?? 10808;
    enableTun = prefs.getBool('enable_tun') ?? false;
    bypassIran = prefs.getBool('bypass_iran') ?? true;
    final modeIdx = prefs.getInt('connection_mode') ?? 0;
    if (modeIdx >= 0 && modeIdx < ConnectionMode.values.length) {
      connectionMode = ConnectionMode.values[modeIdx];
    }

    sources = await _subscriptionService.loadSources();
    servers = await _subscriptionService.loadCachedServers();
    if (servers.isNotEmpty) {
      selectedServer = servers.first;
    }

    mozillaProfiles = await _mozillaService.loadProfiles();
    final savedMozId = await _mozillaService.loadSelectedProfileId();
    if (mozillaProfiles.isNotEmpty) {
      selectedMozillaProfile = mozillaProfiles.firstWhere(
        (p) => p.id == savedMozId,
        orElse: () => mozillaProfiles.first,
      );
    }

    await refreshCoreStatus();
    notifyListeners();
  }

  Future<void> refreshCoreStatus() async {
    coreAvailable = await _engine.isCoreAvailable();
    corePath = await _engine.getCorePath();
    notifyListeners();
  }

  Future<void> setConnectionMode(ConnectionMode mode) async {
    connectionMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('connection_mode', mode.index);
    notifyListeners();
  }

  Future<void> updateSettings({
    int? newMixedPort,
    bool? newEnableTun,
    bool? newBypassIran,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (newMixedPort != null) {
      mixedPort = newMixedPort;
      await prefs.setInt('mixed_port', mixedPort);
    }
    if (newEnableTun != null) {
      enableTun = newEnableTun;
      await prefs.setBool('enable_tun', enableTun);
    }
    if (newBypassIran != null) {
      bypassIran = newBypassIran;
      await prefs.setBool('bypass_iran', bypassIran);
    }
    notifyListeners();
  }

  Future<void> fetchSubscriptions({bool autoPing = true}) async {
    isFetching = true;
    lastError = null;
    notifyListeners();

    try {
      final result = await _subscriptionService.fetchAll(sources);
      if (result.servers.isNotEmpty) {
        servers = result.servers;
        selectedServer = servers.first;
      }
      if (result.errors.isNotEmpty) {
        lastError = result.errors.entries.map((e) => '${e.key}: ${e.value}').join('\n');
      }
    } catch (e) {
      lastError = e.toString();
    } finally {
      isFetching = false;
      notifyListeners();
    }

    if (autoPing && servers.isNotEmpty) {
      await pingAllServers();
    }
  }

  Future<void> pingAllServers() async {
    if (servers.isEmpty || isPinging) return;
    isPinging = true;
    pingCompleted = 0;
    pingTotal = servers.length;
    notifyListeners();

    try {
      servers = await LatencyTester.testAll(
        servers,
        onProgress: (completed, total, _) {
          pingCompleted = completed;
          pingTotal = total;
          notifyListeners();
        },
      );
      if (servers.isNotEmpty && servers.first.isReachable) {
        selectedServer = servers.first;
      }
      await _subscriptionService.saveCachedServers(servers);
    } finally {
      isPinging = false;
      notifyListeners();
    }
  }

  void selectServer(VpnServer server) {
    selectedServer = server;
    notifyListeners();
  }

  bool addCustomUri(String uriText) {
    final parsed = ProxyUriParser.parseSubscription(uriText, sourceUrl: 'manual');
    if (parsed.isEmpty) return false;
    servers = [...parsed, ...servers];
    selectedServer = parsed.first;
    _subscriptionService.saveCachedServers(servers);
    notifyListeners();
    return true;
  }

  Future<void> addSource(String name, String url) async {
    sources = [...sources, SubscriptionSource(name: name, url: url)];
    await _subscriptionService.saveSources(sources);
    notifyListeners();
  }

  Future<void> toggleSource(int index, bool enabled) async {
    sources[index].enabled = enabled;
    await _subscriptionService.saveSources(sources);
    notifyListeners();
  }

  Future<void> removeSource(int index) async {
    sources.removeAt(index);
    await _subscriptionService.saveSources(sources);
    notifyListeners();
  }

  Future<bool> importMozillaWireGuard(String confText, {String? customName}) async {
    final profile = _mozillaService.parseWireGuardConfig(confText, customName: customName);
    if (profile == null) return false;

    final existingIdx = mozillaProfiles.indexWhere((p) => p.id == profile.id);
    if (existingIdx >= 0) {
      mozillaProfiles[existingIdx] = profile;
    } else {
      mozillaProfiles = [profile, ...mozillaProfiles];
    }
    selectedMozillaProfile = profile;
    await _mozillaService.saveProfiles(mozillaProfiles);
    await _mozillaService.saveSelectedProfileId(profile.id);
    notifyListeners();
    return true;
  }

  Future<void> selectMozillaProfile(MozillaProfile profile) async {
    selectedMozillaProfile = profile;
    await _mozillaService.saveSelectedProfileId(profile.id);
    notifyListeners();
  }

  Future<void> removeMozillaProfile(String id) async {
    mozillaProfiles.removeWhere((p) => p.id == id);
    if (selectedMozillaProfile?.id == id) {
      selectedMozillaProfile = mozillaProfiles.isNotEmpty ? mozillaProfiles.first : null;
      await _mozillaService.saveSelectedProfileId(selectedMozillaProfile?.id);
    }
    await _mozillaService.saveProfiles(mozillaProfiles);
    notifyListeners();
  }

  Future<void> loginWithMozillaBrowser() async {
    if (isMozillaLoggingIn) return;
    isMozillaLoggingIn = true;
    lastError = null;
    notifyListeners();

    try {
      final core = await _engine.getCorePath();
      final useProxy = connectionState == VpnConnectionState.connected ? mixedPort : null;
      final result = await _mozillaService.loginAndFetchServers(
        singBoxExecutable: core,
        localProxyPort: useProxy,
      );
      mozillaEmail = result.email;
      mozillaProfiles = result.profiles;
      if (mozillaProfiles.isNotEmpty) {
        selectedMozillaProfile = mozillaProfiles.first;
        await _mozillaService.saveSelectedProfileId(selectedMozillaProfile!.id);
      }
      await _mozillaService.saveProfiles(mozillaProfiles);
    } catch (e) {
      lastError = e.toString();
      rethrow;
    } finally {
      isMozillaLoggingIn = false;
      notifyListeners();
    }
  }

  void cancelMozillaLogin() {
    _mozillaService.cancelPendingLogin();
    isMozillaLoggingIn = false;
    notifyListeners();
  }

  String buildCurrentConfigJson() {
    return SingBoxConfigBuilder.buildJson(
      mode: connectionMode,
      freeServer: selectedServer,
      mozillaProfile: selectedMozillaProfile,
      options: SingBoxConfigOptions(
        mixedPort: mixedPort,
        enableTun: enableTun,
        bypassIran: bypassIran,
      ),
    );
  }

  Future<void> toggleConnection() async {
    if (connectionState == VpnConnectionState.connected ||
        connectionState == VpnConnectionState.connecting) {
      await _engine.stop();
      return;
    }

    lastError = null;
    try {
      final configJson = buildCurrentConfigJson();
      await _engine.start(
        configJson,
        mixedPort: mixedPort,
        enableTun: enableTun,
      );
    } catch (e) {
      lastError = e.toString();
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _logSub?.cancel();
    _engine.dispose();
    super.dispose();
  }
}
