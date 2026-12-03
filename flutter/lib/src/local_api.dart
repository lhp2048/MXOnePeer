import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'maintenance.dart';
import 'node.dart';
import 'service.dart';
import 'session.dart';

class LocalApiException implements Exception {
  LocalApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class HealthCheck {
  const HealthCheck({this.statusCode, this.name, this.version});

  final int? statusCode;
  final String? name;
  final String? version;
}

class LocalApi {
  LocalApi({
    HttpClient? client,
    this.baseUrl = 'http://127.0.0.1:19020',
  }) : _client = client ?? HttpClient() {
    _client.connectionTimeout = const Duration(seconds: 2);
  }

  final HttpClient _client;
  final String baseUrl;

  Future<HealthCheck> checkHealth() async {
    try {
      final response = await _send('GET', '/health');
      return HealthCheck(
        statusCode: response.statusCode,
        name: _healthField(response.body, 'name'),
        version: _healthField(response.body, 'version'),
      );
    } catch (_) {
      return const HealthCheck();
    }
  }

  Future<ClientSession> getSession() async {
    final response = await _send('GET', '/session');
    if (response.statusCode != 200) {
      throw LocalApiException(response.body);
    }
    return ClientSession.fromJson(_object(response.body));
  }

  Future<List<TailNode>> getNodes() async {
    final response = await _send('GET', '/nodes');
    if (response.statusCode != 200) {
      throw LocalApiException(response.body);
    }
    final raw = _object(response.body)['nodes'];
    if (raw is! List) {
      return const [];
    }
    return pinSelfFirst(
      raw.map((item) {
        return TailNode.fromJson(Map<String, dynamic>.from(item as Map));
      }).toList(),
    );
  }

  Future<void> saveAuthKey(String key) async {
    final response = await _send(
      'POST',
      '/authkey',
      body: jsonEncode({'authKey': key}),
    );
    if (response.statusCode == 400) {
      throw LocalApiException(response.body);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LocalApiException(response.body);
    }
  }

  Future<void> startLogin() async {
    final response = await _send('POST', '/login');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LocalApiException(response.body);
    }
  }

  Future<void> logout() async {
    final response = await _send('POST', '/logout');
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw LocalApiException('登出失败');
    }
  }

  Future<String> openBrowse(String ip, int port, String path, {String via = ''}) async {
    final response = await _send(
      'POST',
      '/browse',
      body: jsonEncode({
        'ip': ip,
        'port': port,
        'path': path,
        if (via.isNotEmpty) 'via': via,
      }),
    );
    if (response.statusCode != 200) {
      throw LocalApiException(response.body.trim());
    }
    final url = _object(response.body)['url'];
    if (url is! String || url.isEmpty) {
      throw LocalApiException('打不开这个端口');
    }
    return url;
  }

  Future<NodeStatus> nodeStatus(String ip) async {
    final response = await _send(
      'GET',
      '/node-status?ip=${Uri.encodeQueryComponent(ip)}',
    );
    if (response.statusCode != 200) {
      throw LocalApiException('读不到状态');
    }
    return NodeStatus.fromJson(_object(response.body));
  }

  Future<void> uploadPackage(
    String ip,
    String runtime,
    String filename,
    List<int> bytes,
  ) async {
    const boundary = 'mxonepeer-upgrade';
    final _HttpBody response;
    try {
      response = await _send(
        'POST',
        '/upgrade',
        bytes: _upgradeBody(boundary, ip, runtime, filename, bytes),
        contentType: ContentType(
          'multipart',
          'form-data',
          parameters: {'boundary': boundary},
        ),
        timeout: const Duration(seconds: 180),
      );
    } on TimeoutException {
      throw LocalApiException('连接中断，请刷新查看是否已更新');
    } on SocketException {
      throw LocalApiException('连接中断，请刷新查看是否已更新');
    } on IOException {
      throw LocalApiException('连接中断，请刷新查看是否已更新');
    }
    if (response.statusCode == 204) {
      return;
    }
    if (response.statusCode == 400 ||
        response.statusCode == 500 ||
        response.statusCode == 502) {
      throw LocalApiException(_errorField(response.body));
    }
    throw LocalApiException('传不上去');
  }

  Future<List<InstalledService>> services(String ip, String runtime) async {
    final response = await _send(
      'GET',
      '/services?ip=${Uri.encodeQueryComponent(ip)}&runtime=${Uri.encodeQueryComponent(runtime)}',
      timeout: const Duration(seconds: 10),
    );
    if (response.statusCode != 200) {
      throw LocalApiException(_errorField(response.body));
    }
    final raw = _object(response.body)['services'];
    if (raw is! List) {
      return const [];
    }
    return [
      for (final item in raw)
        if (item is Map<String, dynamic>) InstalledService.fromJson(item),
    ];
  }

  Stream<MaintenanceEvent> applyService(
    String ip,
    String runtime,
    String action,
    String filename,
    List<int> bytes,
  ) async* {
    const boundary = 'mxonepeer-service';
    yield const MaintenanceEvent(stage: '正在上传');
    yield* _events(
      'POST',
      '/services',
      bytes: _serviceBody(boundary, ip, runtime, action, filename, bytes),
      contentType: ContentType(
        'multipart',
        'form-data',
        parameters: {'boundary': boundary},
      ),
      timeout: const Duration(minutes: 10),
    );
  }

  Stream<MaintenanceEvent> uninstallService(String ip, String runtime, String id) async* {
    yield const MaintenanceEvent(stage: '正在连接');
    yield* _events(
      'POST',
      '/service-action',
      body: jsonEncode({
        'ip': ip,
        'runtime': runtime,
        'id': id,
        'action': 'uninstall',
      }),
      timeout: const Duration(minutes: 10),
    );
  }

  Future<String> serviceAction(
    String ip,
    String runtime,
    String id,
    String action,
  ) async {
    final response = await _send(
      'POST',
      '/service-action',
      body: jsonEncode({
        'ip': ip,
        'runtime': runtime,
        'id': id,
        'action': action,
      }),
      timeout: const Duration(minutes: 1),
    );
    if (response.statusCode != 200) {
      throw LocalApiException(_errorField(response.body));
    }
    final output = _object(response.body)['output'];
    return output is String ? output : '';
  }

  List<int> _serviceBody(
    String boundary,
    String ip,
    String runtime,
    String action,
    String filename,
    List<int> bytes,
  ) {
    final buffer = BytesBuilder();
    void addText(String text) {
      buffer.add(utf8.encode(text));
    }

    void addField(String name, String value) {
      addText('--$boundary\r\n');
      addText('Content-Disposition: form-data; name="$name"\r\n\r\n');
      addText('$value\r\n');
    }

    addField('ip', ip);
    addField('runtime', runtime);
    addField('action', action);
    addText('--$boundary\r\n');
    addText(
      'Content-Disposition: form-data; name="package"; filename="${_basename(filename)}"\r\n',
    );
    addText('Content-Type: application/octet-stream\r\n\r\n');
    buffer.add(bytes);
    addText('\r\n--$boundary--\r\n');
    return buffer.takeBytes();
  }

  Stream<MaintenanceEvent> _events(
    String method,
    String path, {
    String? body,
    List<int>? bytes,
    ContentType? contentType,
    Duration timeout = const Duration(minutes: 10),
  }) async* {
    final HttpClientResponse response;
    try {
      final request = await _client.openUrl(method, Uri.parse('$baseUrl$path'));
      if (body != null) {
        request.headers.contentType = ContentType.json;
        final data = utf8.encode(body);
        request.contentLength = data.length;
        request.add(data);
      } else if (bytes != null) {
        request.headers.contentType = contentType;
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      response = await request.close().timeout(timeout);
    } on TimeoutException {
      yield const MaintenanceEvent(error: '连接中断');
      return;
    } on IOException {
      yield const MaintenanceEvent(error: '连接中断');
      return;
    }
    if (response.statusCode != 200) {
      try {
        final text = await utf8.decoder.bind(response).join().timeout(timeout);
        yield MaintenanceEvent(error: _errorField(text));
      } on TimeoutException {
        yield const MaintenanceEvent(error: '连接中断');
      } on IOException {
        yield const MaintenanceEvent(error: '连接中断');
      }
      return;
    }
    final pending = StringBuffer();
    try {
      await for (final chunk in utf8.decoder.bind(response).timeout(timeout)) {
        pending.write(chunk);
        final lines = pending.toString().split('\n');
        pending
          ..clear()
          ..write(lines.removeLast());
        for (final line in lines) {
          if (line.trim().isEmpty) {
            continue;
          }
          yield MaintenanceEvent.fromLine(line);
        }
      }
    } on TimeoutException {
      yield const MaintenanceEvent(error: '连接中断');
      return;
    } on IOException {
      yield const MaintenanceEvent(error: '连接中断');
      return;
    }
    final rest = pending.toString().trim();
    if (rest.isNotEmpty) {
      yield MaintenanceEvent.fromLine(rest);
    }
  }

  Future<_HttpBody> _send(
    String method,
    String path, {
    String? body,
    List<int>? bytes,
    ContentType? contentType,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final request = await _client.openUrl(method, Uri.parse('$baseUrl$path'));
    if (body != null) {
      request.headers.contentType = contentType ?? ContentType.json;
      request.write(body);
    } else if (bytes != null) {
      request.headers.contentType = contentType;
      request.add(bytes);
    }
    final response = await request.close().timeout(timeout);
    final text = await utf8.decoder.bind(response).join().timeout(timeout);
    return _HttpBody(response.statusCode, text);
  }

  Map<String, dynamic> _object(String body) {
    final decoded = jsonDecode(body);
    return Map<String, dynamic>.from(decoded as Map);
  }

  String? _healthField(String body, String key) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded[key] is String) {
        return decoded[key] as String;
      }
    } catch (_) {}
    return null;
  }

  String _errorField(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } catch (_) {}
    return body.trim();
  }

  List<int> _upgradeBody(
    String boundary,
    String ip,
    String runtime,
    String filename,
    List<int> bytes,
  ) {
    final buffer = BytesBuilder();
    void addText(String text) {
      buffer.add(utf8.encode(text));
    }

    void addField(String name, String value) {
      addText('--$boundary\r\n');
      addText('Content-Disposition: form-data; name="$name"\r\n\r\n');
      addText('$value\r\n');
    }

    addField('ip', ip);
    addField('runtime', runtime);
    addText('--$boundary\r\n');
    addText(
      'Content-Disposition: form-data; name="package"; filename="${_basename(filename)}"\r\n',
    );
    addText('Content-Type: application/octet-stream\r\n\r\n');
    buffer.add(bytes);
    addText('\r\n--$boundary--\r\n');
    return buffer.takeBytes();
  }

  String _basename(String filename) {
    var name = filename.replaceAll('\\', '/');
    final slash = name.lastIndexOf('/');
    if (slash >= 0) {
      name = name.substring(slash + 1);
    }
    return name;
  }
}

class _HttpBody {
  const _HttpBody(this.statusCode, this.body);

  final int statusCode;
  final String body;
}
