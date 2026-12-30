import 'dart:async';
import 'dart:io';
import '../models/vpn_server.dart';

class LatencyTester {
  /// Measures TCP handshake latency to [host]:[port] in milliseconds.
  /// Returns -1 if connection fails or times out.
  static Future<int> pingTcp(
    String host,
    int port, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      stopwatch.stop();
      final ms = stopwatch.elapsedMilliseconds;
      return ms <= 0 ? 1 : ms;
    } catch (_) {
      return -1;
    } finally {
      try {
        socket?.destroy();
      } catch (_) {}
    }
  }

  /// Tests a list of [servers] with bounded concurrency and updates each
  /// server's `pingMs` in-place. Calls [onProgress] as servers complete.
  static Future<List<VpnServer>> testAll(
    List<VpnServer> servers, {
    int concurrency = 12,
    Duration timeout = const Duration(seconds: 3),
    void Function(int completed, int total, VpnServer server)? onProgress,
  }) async {
    int index = 0;
    int completed = 0;
    final total = servers.length;

    Future<void> worker() async {
      while (true) {
        final currentIndex = index;
        if (currentIndex >= total) break;
        index++;

        final server = servers[currentIndex];
        final ms = await pingTcp(server.host, server.port, timeout: timeout);
        server.pingMs = ms;
        completed++;
        onProgress?.call(completed, total, server);
      }
    }

    final workerCount = concurrency < total ? concurrency : total;
    await Future.wait(List.generate(workerCount, (_) => worker()));

    return sortByPing(servers);
  }

  static List<VpnServer> sortByPing(List<VpnServer> servers) {
    final copy = List<VpnServer>.from(servers);
    copy.sort((a, b) {
      final aOk = a.isReachable;
      final bOk = b.isReachable;
      if (aOk && !bOk) return -1;
      if (!aOk && bOk) return 1;
      if (aOk && bOk) return a.pingMs!.compareTo(b.pingMs!);
      final aUntested = a.pingMs == null;
      final bUntested = b.pingMs == null;
      if (aUntested && !bUntested) return -1;
      if (!aUntested && bUntested) return 1;
      return a.name.compareTo(b.name);
    });
    return copy;
  }
}
