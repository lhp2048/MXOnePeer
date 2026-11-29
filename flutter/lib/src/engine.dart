import 'dart:io';

enum EngineChoice { reuse, spawn, busy }

String engineArch(String unameMachine) {
  switch (unameMachine) {
    case 'arm64':
    case 'aarch64':
      return 'arm64';
    case 'x86_64':
    case 'amd64':
      return 'amd64';
    default:
      return unameMachine;
  }
}

String androidEngineFile(String nativeLibraryDir) {
  final trimmed = nativeLibraryDir.endsWith('/')
      ? nativeLibraryDir.substring(0, nativeLibraryDir.length - 1)
      : nativeLibraryDir;
  return '$trimmed/libmxonepeer.so';
}

EngineChoice chooseEngine(int? statusCode, String? name) {
  if (statusCode == null) {
    return EngineChoice.spawn;
  }
  if (statusCode == 200 && name == 'mxonepeer-client') {
    return EngineChoice.reuse;
  }
  return EngineChoice.busy;
}

/// After spawn + wait: null means become ready. Otherwise a blocking message.
String? spawnWaitBlockMessage(EngineChoice afterWait, bool ownedExited) {
  switch (afterWait) {
    case EngineChoice.reuse:
      return null;
    case EngineChoice.busy:
      return '端口被占用';
    case EngineChoice.spawn:
      return ownedExited ? '端口被占用' : '引擎没有启动';
  }
}

const fallbackComputerName = 'mxonepeer-mac';

String windowsArch(String processorArchitecture) {
  switch (processorArchitecture.toUpperCase()) {
    case 'ARM64':
      return 'arm64';
    default:
      return 'amd64';
  }
}

String windowsStateDir(String appData) {
  return '$appData\\mxonepeer-client';
}

String linuxStateDir(String dataHome) {
  return '$dataHome/mxonepeer-client';
}

String clientStateDir() {
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'] ?? '';
    if (appData.isNotEmpty) {
      return windowsStateDir(appData);
    }
    return '${File(Platform.resolvedExecutable).parent.path}\\mxonepeer-client';
  }
  if (Platform.isLinux) {
    final dataHome = Platform.environment['XDG_DATA_HOME'] ?? '';
    if (dataHome.isNotEmpty) {
      return linuxStateDir(dataHome);
    }
    final home = Platform.environment['HOME'] ?? '';
    return linuxStateDir('$home/.local/share');
  }
  final home = Platform.environment['HOME'] ?? '';
  return '$home/Library/Application Support/mxonepeer-client';
}

Future<String> readUnameMachine() async {
  final result = await Process.run('uname', ['-m']);
  if (result.exitCode != 0) {
    throw StateError('uname failed');
  }
  return '${result.stdout}'.trim();
}

Future<String> readComputerName() async {
  try {
    final result = await Process.run('scutil', ['--get', 'ComputerName']);
    if (result.exitCode == 0) {
      final name = '${result.stdout}'.trim();
      if (name.isNotEmpty) {
        return name;
      }
    }
  } catch (_) {}
  return fallbackComputerName;
}

Future<String> readLinuxHostname() async {
  final fromEnv = Platform.environment['HOSTNAME'];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) {
    return fromEnv.trim();
  }
  try {
    final result = await Process.run('hostname', []);
    if (result.exitCode == 0) {
      final name = '${result.stdout}'.trim();
      if (name.isNotEmpty) {
        return name;
      }
    }
  } catch (_) {}
  return 'mxonepeer-linux';
}

Future<String?> findEngineBinary(String arch) async {
  final windows = Platform.isWindows;
  final fileName = windows ? 'mxonepeer-client.exe' : 'mxonepeer-client';
  final beside = File('${File(Platform.resolvedExecutable).parent.path}/$fileName');
  if (await _isFile(beside)) {
    return beside.path;
  }

  final os = windows ? 'windows' : (Platform.isLinux ? 'linux' : 'darwin');
  final suffix = windows ? '.exe' : '';
  final relative = 'go/dist/mxonepeer-client-$os-$arch$suffix';
  final starts = <Directory>[
    Directory.current,
    File(Platform.resolvedExecutable).parent,
  ];
  for (final start in starts) {
    var dir = start.absolute;
    for (var i = 0; i < 16; i++) {
      final candidate = File('${dir.path}/$relative');
      if (await _isFile(candidate)) {
        return candidate.path;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) {
        break;
      }
      dir = parent;
    }
  }
  return null;
}

Future<Process> startEngineProcess({
  required String binary,
  required String stateDir,
  required String hostname,
}) {
  return Process.start(binary, [
    '--state-dir',
    stateDir,
    '--api-host',
    '127.0.0.1',
    '--api-port',
    '19020',
    '--port',
    '18020',
    '--hostname',
    hostname,
  ]);
}

Future<bool> _isFile(File file) async {
  if (!await file.exists()) {
    return false;
  }
  return FileSystemEntity.isFile(file.path);
}
