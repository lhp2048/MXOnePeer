import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<String?> probeDirect(List<String> localIPs) async {
  final ips = localIPs.where((ip) => ip.trim().isNotEmpty).toList();
  if (ips.isEmpty) {
    return null;
  }
  final done = Completer<String?>();
  var left = ips.length;
  for (final ip in ips) {
    () async {
      final ok = await probeDirectIP(ip);
      if (ok && !done.isCompleted) {
        done.complete(ip);
      }
      left -= 1;
      if (left == 0 && !done.isCompleted) {
        done.complete(null);
      }
    }();
  }
  return done.future;
}

Future<bool> probeDirectIP(String ip) async {
  final client = HttpClient();
  try {
    client.connectionTimeout = const Duration(seconds: 2);
    final host = ip.contains(':') ? '[$ip]' : ip;
    final request = await client.getUrl(Uri.parse('http://$host:18021/'));
    final response = await request.close().timeout(const Duration(seconds: 2));
    final bytes = await response.fold<List<int>>(<int>[], (buf, chunk) {
      if (buf.length < 256) {
        buf.addAll(chunk);
      }
      return buf;
    }).timeout(const Duration(seconds: 2));
    final text = utf8.decode(bytes, allowMalformed: true);
    return response.statusCode == 400 && text.contains('端口不正确');
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
