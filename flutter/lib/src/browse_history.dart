import 'dart:convert';
import 'dart:io';

class BrowseTarget {
  const BrowseTarget(this.port, this.path, {this.failed = false, this.title = ''});

  final int port;
  final String path;
  final bool failed;
  final String title;

  @override
  bool operator ==(Object other) {
    return other is BrowseTarget && other.port == port && other.path == path;
  }

  @override
  int get hashCode => Object.hash(port, path);
}

String shownPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) {
    return '';
  }
  if (trimmed.startsWith('/')) {
    return trimmed;
  }
  return '/$trimmed';
}

String browseAddressLabel(BrowseTarget target) {
  final path = shownPath(target.path);
  if (path.isEmpty) {
    return '${target.port}';
  }
  return '${target.port}$path';
}

BrowseTarget? parseBrowseAddress(String raw) {
  var text = raw.trim();
  final fromUrl = _browseTargetFromUrl(text);
  if (fromUrl != null) {
    return fromUrl;
  }
  if (text.startsWith(':')) {
    text = text.substring(1).trim();
  }
  if (text.isEmpty) {
    return null;
  }
  final slash = text.indexOf('/');
  final portText = (slash < 0 ? text : text.substring(0, slash)).trim();
  final path = slash < 0 ? '' : text.substring(slash + 1).trim();
  final port = int.tryParse(portText);
  if (port == null) {
    return null;
  }
  return BrowseTarget(port, path);
}

BrowseTarget? _browseTargetFromUrl(String text) {
  final Uri uri;
  try {
    uri = Uri.parse(text);
  } catch (_) {
    return null;
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return null;
  }
  if (uri.host.isEmpty) {
    return null;
  }
  final int port;
  try {
    port = uri.port;
  } catch (_) {
    return null;
  }
  if (port < 1 || port > 65535) {
    return null;
  }
  var path = uri.path;
  if (path.startsWith('/')) {
    path = path.substring(1);
  }
  if (uri.hasQuery) {
    path = path.isEmpty ? '?${uri.query}' : '$path?${uri.query}';
  }
  if (uri.hasFragment) {
    path = '$path#${uri.fragment}';
  }
  return BrowseTarget(port, path);
}

abstract class BrowseHistory {
  Future<List<BrowseTarget>> load(String nodeKey);
  Future<bool> remember(String nodeKey, BrowseTarget target);
  Future<bool> remove(String nodeKey, BrowseTarget target);
}

class MemoryBrowseHistory implements BrowseHistory {
  final Map<String, List<BrowseTarget>> _nodes = {};

  @override
  Future<List<BrowseTarget>> load(String nodeKey) async {
    return List<BrowseTarget>.from(_nodes[nodeKey] ?? const []);
  }

  @override
  Future<bool> remember(String nodeKey, BrowseTarget target) async {
    final next = List<BrowseTarget>.from(_nodes[nodeKey] ?? const []);
    next.remove(target);
    next.insert(0, target);
    _nodes[nodeKey] = next;
    return true;
  }

  @override
  Future<bool> remove(String nodeKey, BrowseTarget target) async {
    final next = List<BrowseTarget>.from(_nodes[nodeKey] ?? const []);
    next.remove(target);
    _nodes[nodeKey] = next;
    return true;
  }
}

class FileBrowseHistory implements BrowseHistory {
  FileBrowseHistory(this.file);

  final File file;
  Map<String, List<BrowseTarget>>? _nodes;

  Future<void> _ensure() async {
    final existing = _nodes;
    if (existing != null) {
      return;
    }
    _nodes = await _read();
  }

  Future<Map<String, List<BrowseTarget>>> _read() async {
    try {
      final text = await file.readAsString();
      final decoded = jsonDecode(text);
      if (decoded is! Map || decoded['version'] != 1) {
        return {};
      }
      final nodes = decoded['nodes'];
      if (nodes is! Map) {
        return {};
      }
      final parsed = <String, List<BrowseTarget>>{};
      nodes.forEach((key, value) {
        if (key is! String || value is! List) {
          return;
        }
        final entries = <BrowseTarget>[];
        for (final item in value) {
          if (item is! Map) {
            continue;
          }
          final port = item['port'];
          final path = item['path'];
          if (port is! int || path is! String) {
            continue;
          }
          final title = item['title'];
          entries.add(BrowseTarget(
            port,
            path,
            failed: item['failed'] == true,
            title: title is String ? title : '',
          ));
        }
        parsed[key] = entries;
      });
      return parsed;
    } catch (_) {
      return {};
    }
  }

  Future<bool> _write() async {
    try {
      final nodes = <String, List<Map<String, Object>>>{};
      _nodes!.forEach((key, value) {
        nodes[key] = value.map((entry) {
          final item = <String, Object>{'port': entry.port, 'path': entry.path};
          if (entry.failed) {
            item['failed'] = true;
          }
          if (entry.title.isNotEmpty) {
            item['title'] = entry.title;
          }
          return item;
        }).toList();
      });
      final encoded = jsonEncode({'version': 1, 'nodes': nodes});
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(encoded, flush: true);
      if (!Platform.isWindows) {
        await Process.run('/bin/chmod', ['600', tmp.path]);
      }
      await tmp.rename(file.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<BrowseTarget>> load(String nodeKey) async {
    await _ensure();
    return List<BrowseTarget>.from(_nodes![nodeKey] ?? const []);
  }

  @override
  Future<bool> remember(String nodeKey, BrowseTarget target) async {
    await _ensure();
    final next = List<BrowseTarget>.from(_nodes![nodeKey] ?? const []);
    next.remove(target);
    next.insert(0, target);
    _nodes![nodeKey] = next;
    return _write();
  }

  @override
  Future<bool> remove(String nodeKey, BrowseTarget target) async {
    await _ensure();
    final next = List<BrowseTarget>.from(_nodes![nodeKey] ?? const []);
    next.remove(target);
    _nodes![nodeKey] = next;
    return _write();
  }
}
