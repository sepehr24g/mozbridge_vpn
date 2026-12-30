import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

enum VpnConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error,
}

abstract class VpnEngine {
  Stream<VpnConnectionState> get stateStream;
  Stream<String> get logStream;
  VpnConnectionState get currentState;

  Future<bool> isCoreAvailable();
  Future<String> getCorePath();
  Future<void> start(String singBoxConfigJson, {required int mixedPort, required bool enableTun});
  Future<void> stop();
  void dispose();
}

/// Desktop implementation (Windows first, also works on Linux) using `sing-box` binary.
class DesktopSingBoxEngine implements VpnEngine {
  final _stateController = StreamController<VpnConnectionState>.broadcast();
  final _logController = StreamController<String>.broadcast();

  VpnConnectionState _state = VpnConnectionState.disconnected;
  Process? _process;
  bool _systemProxyApplied = false;

  @override
  Stream<VpnConnectionState> get stateStream => _stateController.stream;

  @override
  Stream<String> get logStream => _logController.stream;

  @override
  VpnConnectionState get currentState => _state;

  void _setState(VpnConnectionState next) {
    _state = next;
    _stateController.add(next);
  }

  void _log(String msg) {
    _logController.add('[${DateTime.now().toIso8601String().substring(11, 19)}] $msg');
  }

  @override
  Future<String> getCorePath() async {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final binaryName = Platform.isWindows ? 'sing-box.exe' : 'sing-box';

    final adjacent = File('$exeDir${Platform.pathSeparator}$binaryName');
    if (await adjacent.exists()) return adjacent.path;

    final supportDir = await getApplicationSupportDirectory();
    final localCore = File('${supportDir.path}${Platform.pathSeparator}$binaryName');
    return localCore.path;
  }

  @override
  Future<bool> isCoreAvailable() async {
    final path = await getCorePath();
    if (await File(path).exists()) return true;

    // Also check PATH on Windows/Linux.
    try {
      final cmd = Platform.isWindows ? 'where' : 'which';
      final result = await Process.run(cmd, ['sing-box']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> start(
    String singBoxConfigJson, {
    required int mixedPort,
    required bool enableTun,
  }) async {
    if (_process != null) {
      await stop();
    }

    _setState(VpnConnectionState.connecting);
    try {
      final supportDir = await getApplicationSupportDirectory();
      final configFile = File('${supportDir.path}${Platform.pathSeparator}config.json');
      await configFile.writeAsString(singBoxConfigJson);

      String corePath = await getCorePath();
      if (!await File(corePath).exists()) {
        corePath = Platform.isWindows ? 'sing-box.exe' : 'sing-box';
      }

      _log('Starting sing-box ($corePath)...');
      final recentErrors = <String>[];
      int? earlyExitCode;

      _process = await Process.start(
        corePath,
        ['run', '-c', configFile.path],
        runInShell: false,
      );

      _process!.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        _log(line);
      });
      _process!.stderr.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        _log(line);
        if (line.contains('FATAL') || line.contains('ERROR') || line.contains('Access is denied')) {
          recentErrors.add(line);
        }
      });

      _process!.exitCode.then((code) async {
        earlyExitCode = code;
        _log('sing-box exited with code $code');
        if (_systemProxyApplied) {
          await _clearWindowsSystemProxy();
        }
        _process = null;
        if (_state != VpnConnectionState.disconnecting) {
          _setState(code == 0 ? VpnConnectionState.disconnected : VpnConnectionState.error);
        } else {
          _setState(VpnConnectionState.disconnected);
        }
      });

      // Give sing-box a moment to validate config / open TUN or listen port.
      await Future.delayed(const Duration(milliseconds: 650));
      if (earlyExitCode != null && earlyExitCode != 0) {
        final detail = recentErrors.isNotEmpty
            ? recentErrors.join('\n')
            : 'sing-box با کد $earlyExitCode بسته شد.';
        final tunHint = (enableTun && Platform.isWindows)
            ? '\nراهنما: حالت TUN در ویندوز نیاز به اجرای برنامه با Run as administrator دارد. برای اتصال بدون ادمین، در تب تنظیمات «حالت TUN» را خاموش کنید.'
            : '';
        throw Exception('$detail$tunHint');
      }

      if (Platform.isWindows && !enableTun) {
        await _setWindowsSystemProxy('127.0.0.1:$mixedPort');
      }

      _setState(VpnConnectionState.connected);
      _log('Connected! Local proxy listening on 127.0.0.1:$mixedPort');
    } catch (e) {
      _log('Failed to start sing-box: $e');
      _setState(VpnConnectionState.error);
      rethrow;
    }
  }

  @override
  Future<void> stop() async {
    _setState(VpnConnectionState.disconnecting);
    if (_systemProxyApplied) {
      await _clearWindowsSystemProxy();
    }
    if (_process != null) {
      _process!.kill(ProcessSignal.sigterm);
      await Future.delayed(const Duration(milliseconds: 300));
      _process?.kill(ProcessSignal.sigkill);
      _process = null;
    }
    _setState(VpnConnectionState.disconnected);
    _log('Disconnected.');
  }

  Future<void> _setWindowsSystemProxy(String proxyServer) async {
    if (!Platform.isWindows) return;
    try {
      const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      await Process.run('reg', ['add', regPath, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', '1', '/f']);
      await Process.run('reg', ['add', regPath, '/v', 'ProxyServer', '/t', 'REG_SZ', '/d', proxyServer, '/f']);
      await Process.run('reg', ['add', regPath, '/v', 'ProxyOverride', '/t', 'REG_SZ', '/d', 'localhost;127.*;10.*;192.168.*;*.ir;<local>', '/f']);
      _systemProxyApplied = true;
      _log('Windows system proxy set to $proxyServer');
    } catch (e) {
      _log('Warning: Could not set Windows system proxy: $e');
    }
  }

  Future<void> _clearWindowsSystemProxy() async {
    if (!Platform.isWindows) return;
    try {
      const regPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';
      await Process.run('reg', ['add', regPath, '/v', 'ProxyEnable', '/t', 'REG_DWORD', '/d', '0', '/f']);
      _systemProxyApplied = false;
      _log('Windows system proxy cleared.');
    } catch (e) {
      _log('Warning: Could not clear Windows system proxy: $e');
    }
  }

  @override
  void dispose() {
    _stateController.close();
    _logController.close();
  }
}

/// Phase 2 Android VpnService + libbox MethodChannel adapter.
class AndroidVpnEngine implements VpnEngine {
  static const _channel = MethodChannel('com.mozbridge.vpn/engine');
  final _stateController = StreamController<VpnConnectionState>.broadcast();
  final _logController = StreamController<String>.broadcast();
  VpnConnectionState _state = VpnConnectionState.disconnected;

  @override
  Stream<VpnConnectionState> get stateStream => _stateController.stream;

  @override
  Stream<String> get logStream => _logController.stream;

  @override
  VpnConnectionState get currentState => _state;

  @override
  Future<bool> isCoreAvailable() async => true;

  @override
  Future<String> getCorePath() async => 'libbox (Android AAR)';

  @override
  Future<void> start(
    String singBoxConfigJson, {
    required int mixedPort,
    required bool enableTun,
  }) async {
    _state = VpnConnectionState.connecting;
    _stateController.add(_state);
    try {
      await _channel.invokeMethod('startVpn', {'config': singBoxConfigJson});
      _state = VpnConnectionState.connected;
      _stateController.add(_state);
    } on MissingPluginException {
      _logController.add('Android native VpnService bridge not yet wired (Phase 2).');
      _state = VpnConnectionState.error;
      _stateController.add(_state);
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stopVpn');
    } catch (_) {}
    _state = VpnConnectionState.disconnected;
    _stateController.add(_state);
  }

  @override
  void dispose() {
    _stateController.close();
    _logController.close();
  }
}

VpnEngine createPlatformVpnEngine() {
  if (!kIsWeb && Platform.isAndroid) {
    return AndroidVpnEngine();
  }
  return DesktopSingBoxEngine();
}
