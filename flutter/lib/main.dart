import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/android_host.dart';
import 'src/app_settings.dart';
import 'src/browse_history.dart';
import 'src/browse_probe.dart';
import 'src/browser_window.dart';
import 'src/connecting_page.dart';
import 'src/direct_probe.dart';
import 'src/engine.dart';
import 'src/ios_host.dart';
import 'src/local_api.dart';
import 'src/maintenance.dart';
import 'src/login_page.dart';
import 'src/node.dart';
import 'src/node_detail_page.dart';
import 'src/node_key.dart';
import 'src/node_split_page.dart';
import 'src/session.dart';
import 'src/settings_page.dart';

final localApiProvider = Provider<LocalApi>((ref) => LocalApi());

ThemeData mxonepeerTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF007AFF)),
    useMaterial3: true,
  );
}

void main() {
  runApp(const ProviderScope(child: MxonepeerApp()));
}

class MxonepeerApp extends StatelessWidget {
  const MxonepeerApp({super.key, this.home});

  /// When set, the engine is not started. Widget tests use this.
  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MXOnePeer',
      theme: mxonepeerTheme(),
      home: home ?? const EngineHome(),
    );
  }
}

class EngineHome extends ConsumerStatefulWidget {
  const EngineHome({super.key});

  @override
  ConsumerState<EngineHome> createState() => _EngineHomeState();
}

class _EngineHomeState extends ConsumerState<EngineHome> {
  AppLifecycleListener? _lifecycle;
  Process? _owned;
  bool _ownedExited = false;
  Timer? _timer;
  ClientSession _session = const ClientSession(backendState: '', online: false);
  List<TailNode> _nodes = const [];
  String _submitError = '';
  String? _blockMessage;
  bool _ready = false;
  bool _refreshing = false;
  bool _refreshAgain = false;
  Completer<void>? _refreshIdle;
  bool _exitRequested = false;
  final MaintenanceHub _jobs = MaintenanceHub();
  late final BrowseHistory _history;
  late final FileAppSettings _settingsStore;
  String _stateDir = '';
  String _androidEngine = '';
  String _androidHostname = '';
  String _iosHostname = '';
  AppSettings _settings = const AppSettings();
  String _appVersion = '';
  final Map<String, String> _runtimes = {};
  bool _enriching = false;
  final BrowserWindow _browser = BrowserWindow.platform;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    unawaited(_boot());
  }

  Future<AppExitResponse> _onExitRequested() async {
    _exitRequested = true;
    final owned = _owned;
    _owned = null;
    if (owned != null) {
      owned.kill();
    }
    if (Platform.isAndroid) {
      await AndroidHost.platform.stop();
    }
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final stateDir = await _prepareHost();
    if (!mounted || stateDir == null) {
      return;
    }
    _stateDir = stateDir;
    _history = FileBrowseHistory(File('$stateDir/browse-history.json'));
    _settingsStore = FileAppSettings(File('$stateDir/settings.json'));
    final api = ref.read(localApiProvider);
    final health = await api.checkHealth();
    if (!mounted) {
      return;
    }
    switch (chooseEngine(health.statusCode, health.name)) {
      case EngineChoice.busy:
        setState(() => _blockMessage = '端口被占用');
        return;
      case EngineChoice.reuse:
        break;
      case EngineChoice.spawn:
        final started = await _spawnOwnedEngine();
        if (!mounted) {
          return;
        }
        if (!started) {
          setState(() => _blockMessage = '引擎没有启动');
          return;
        }
        final after = await _waitForOwnEngine();
        if (!mounted) {
          return;
        }
        final block = spawnWaitBlockMessage(after, _ownedExited);
        if (block != null) {
          if (!_ownedExited) {
            _owned?.kill();
          }
          _owned = null;
          setState(() => _blockMessage = block);
          return;
        }
        break;
    }
    final settings = await _settingsStore.load();
    final readyHealth = await api.checkHealth();
    if (!mounted) {
      return;
    }
    setState(() {
      _settings = settings;
      _appVersion = readyHealth.version ?? '';
      _ready = true;
    });
    await _refresh();
    if (!mounted) {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_refresh());
    });
  }

  Future<String?> _prepareHost() async {
    if (Platform.isAndroid) {
      try {
        final paths = await AndroidHost.platform.paths();
        _androidEngine = paths.engine;
        _androidHostname = paths.hostname;
        await AndroidHost.platform.keepAlive();
        return paths.stateDir;
      } catch (_) {
        if (mounted) {
          setState(() => _blockMessage = '引擎没有启动');
        }
        return null;
      }
    }
    if (Platform.isIOS) {
      try {
        final paths = await IosHost.platform.paths();
        _iosHostname = paths.hostname;
        return paths.stateDir;
      } catch (_) {
        if (mounted) {
          setState(() => _blockMessage = '引擎没有启动');
        }
        return null;
      }
    }
    return clientStateDir();
  }

  Future<bool> _spawnOwnedEngine() async {
    String? binary;
    String hostname;
    if (Platform.isIOS) {
      try {
        await IosHost.platform.start(_stateDir, _iosHostname);
        return true;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isWindows) {
      binary = await findEngineBinary(
        windowsArch(Platform.environment['PROCESSOR_ARCHITECTURE'] ?? ''),
      );
      hostname = Platform.environment['COMPUTERNAME'] ?? 'mxonepeer-win';
    } else if (Platform.isAndroid) {
      binary = _androidEngine;
      hostname = _androidHostname;
    } else if (Platform.isLinux) {
      String machine;
      try {
        machine = await readUnameMachine();
      } catch (_) {
        return false;
      }
      binary = await findEngineBinary(engineArch(machine));
      hostname = await readLinuxHostname();
    } else {
      String machine;
      try {
        machine = await readUnameMachine();
      } catch (_) {
        return false;
      }
      binary = await findEngineBinary(engineArch(machine));
      hostname = await readComputerName();
    }
    if (binary == null || !await File(binary).exists()) {
      return false;
    }
    try {
      final process = await startEngineProcess(
        binary: binary,
        stateDir: _stateDir,
        hostname: hostname,
      );
      _owned = process;
      _ownedExited = false;
      if (_exitRequested) {
        _owned = null;
        process.kill();
        return false;
      }
      process.stdout.listen((_) {}, onError: (_) {});
      process.stderr.listen((_) {}, onError: (_) {});
      unawaited(process.exitCode.then((_) {
        _ownedExited = true;
      }, onError: (_) {
        _ownedExited = true;
      }));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<EngineChoice> _waitForOwnEngine() async {
    final api = ref.read(localApiProvider);
    var latest = EngineChoice.spawn;
    for (var i = 0; i < 20; i++) {
      if (!mounted) {
        return latest;
      }
      final health = await api.checkHealth();
      latest = chooseEngine(health.statusCode, health.name);
      if (latest != EngineChoice.spawn) {
        return latest;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return latest;
  }

  Future<void> _refresh() async {
    if (!_ready || !mounted) {
      return;
    }
    if (_refreshing) {
      _refreshAgain = true;
      final idle = _refreshIdle?.future;
      if (idle != null) {
        await idle;
      }
      return;
    }
    final idle = Completer<void>();
    _refreshIdle = idle;
    _refreshing = true;
    try {
      await _refreshOnce();
    } finally {
      _refreshing = false;
      final followUp = _refreshAgain && mounted;
      _refreshAgain = false;
      if (followUp) {
        await _refresh();
      }
      if (!idle.isCompleted) {
        idle.complete();
      }
      if (identical(_refreshIdle, idle)) {
        _refreshIdle = null;
      }
    }
  }

  Future<void> _refreshOnce() async {
    final api = ref.read(localApiProvider);
    final ClientSession session;
    try {
      session = await api.getSession();
    } catch (_) {
      return;
    }
    if (!mounted) {
      return;
    }
    List<TailNode>? nodes;
    if (session.online) {
      try {
        nodes = await api.getNodes();
      } catch (_) {}
      if (!mounted) {
        return;
      }
    }
    final wasOnline = _session.online;
    setState(() {
      _session = session;
      if (!session.online) {
        _nodes = const [];
        _runtimes.clear();
      } else if (nodes != null) {
        _nodes = _withRuntimes(nodes);
      }
    });
    if (wasOnline && !session.online) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    if (session.online && nodes != null) {
      unawaited(_enrichRuntimes(nodes));
    }
  }

  List<TailNode> _withRuntimes(List<TailNode> nodes) {
    return [
      for (final node in nodes)
        node.copyWith(runtime: _runtimeFor(node)),
    ];
  }

  String _runtimeFor(TailNode node) {
    final key = nodeKey(node.dnsName, node.hostname);
    final cached = _runtimes[key] ?? '';
    if (cached.isNotEmpty) {
      return cached;
    }
    if (node.runtime.isNotEmpty) {
      return node.runtime;
    }
    if (node.self) {
      return 'client/local';
    }
    return '';
  }

  Future<void> _enrichRuntimes(List<TailNode> nodes) async {
    if (_enriching) {
      return;
    }
    _enriching = true;
    try {
      final api = ref.read(localApiProvider);
      var changed = false;
      for (final node in nodes) {
        if (!node.online || node.tailscaleIPs.isEmpty) {
          continue;
        }
        final key = nodeKey(node.dnsName, node.hostname);
        if (_runtimes.containsKey(key)) {
          continue;
        }
        try {
          final status = await api.nodeStatus(node.tailscaleIPs.first);
          if (status.runtime.isEmpty) {
            continue;
          }
          _runtimes[key] = status.runtime;
          changed = true;
        } catch (_) {}
      }
      if (!changed || !mounted) {
        return;
      }
      setState(() {
        _nodes = _withRuntimes(_nodes);
      });
    } finally {
      _enriching = false;
    }
  }

  Future<void> _submit(String key) async {
    try {
      await ref.read(localApiProvider).saveAuthKey(key);
      if (!mounted) {
        return;
      }
      setState(() => _submitError = '');
      await _refresh();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = _errorText(error));
    }
  }

  Future<void> _logout() async {
    try {
      await ref.read(localApiProvider).logout();
      if (!mounted) {
        return;
      }
      setState(() => _submitError = '');
      await _refresh();
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_errorText(error))),
      );
    }
  }

  Future<void> _login() async {
    try {
      await ref.read(localApiProvider).startLogin();
      await _refresh();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _submitError = _errorText(error));
    }
  }

  Future<String> _openBrowser(
    String hostname,
    String ip,
    int port,
    String path,
    List<String> localIPs,
  ) async {
    var via = '';
    if (_settings.preferDirect && localIPs.isNotEmpty) {
      via = await probeDirect(localIPs) ?? '';
    }
    final page = await ref.read(localApiProvider).openBrowse(ip, port, path, via: via);
    if (!mounted) {
      return '';
    }
    final title = browserTitle(hostname, port, path);
    try {
      if (_settings.systemBrowser) {
        await _browser.openSystem(page);
      } else {
        await _browser.open(title, page);
      }
    } catch (_) {
      throw LocalApiException('打不开窗口');
    }
    final looked = await browsePage(page);
    if (looked.refused) {
      throw LocalApiException('打不开这个端口');
    }
    return looked.title;
  }

  String _errorText(Object error) {
    if (error is LocalApiException) {
      return error.message;
    }
    return '$error';
  }

  @override
  Widget build(BuildContext context) {
    if (_blockMessage != null) {
      return Scaffold(body: Center(child: Text(_blockMessage!)));
    }
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final error = _submitError.isNotEmpty ? _submitError : _session.loginError;
    if (!_session.online) {
      if (sessionConnecting(_session, error)) {
        return ConnectingPage(session: _session);
      }
      return LoginPage(
        session: _session,
        error: error,
        onSubmit: _submit,
        onLogin: _login,
      );
    }
    return NodeSplitPage(
      nodes: _nodes,
      onRefresh: _refresh,
      settings: SettingsPage(
        systemBrowser: _settings.systemBrowser,
        onChanged: (value) async {
          final next = AppSettings(
            systemBrowser: value,
            preferDirect: _settings.preferDirect,
          );
          setState(() => _settings = next);
          await _settingsStore.save(next);
        },
        preferDirect: _settings.preferDirect,
        onPreferDirect: (value) async {
          final next = AppSettings(
            systemBrowser: _settings.systemBrowser,
            preferDirect: value,
          );
          setState(() => _settings = next);
          await _settingsStore.save(next);
        },
        onLogout: _logout,
        authKeyConfigured: _session.authKeyConfigured,
        authKeyMasked: _session.authKeyMasked,
        version: _appVersion,
      ),
      detail: (node) {
        final key = nodeKey(node.dnsName, node.hostname);
        final ip = node.tailscaleIPs.isEmpty ? '' : node.tailscaleIPs.first;
        return FutureBuilder<List<BrowseTarget>>(
          future: key.isEmpty
              ? Future.value(const <BrowseTarget>[])
              : _history.load(key),
          builder: (context, snapshot) {
            return NodeDetailPage(
              ip: ip,
              history: snapshot.data ?? const [],
              loader: (address) {
                if (address.isEmpty) {
                  return Future<NodeStatus>.error(LocalApiException('读不到状态'));
                }
                return ref.read(localApiProvider).nodeStatus(address);
              },
              pickUpgrade: () async {
                final file = await openFile();
                if (file == null) {
                  return null;
                }
                return UpgradePick(file.name, await file.readAsBytes());
              },
              sendUpgrade: (runtime, filename, bytes) {
                return ref.read(localApiProvider).uploadPackage(
                  ip,
                  runtime,
                  filename,
                  bytes,
                );
              },
              loadServices: (address, runtime) {
                return ref.read(localApiProvider).services(address, runtime);
              },
              hub: _jobs,
              watchApply: (address, runtime, action, filename, bytes) {
                return ref.read(localApiProvider).applyService(
                  address,
                  runtime,
                  action,
                  filename,
                  bytes,
                );
              },
              watchUninstall: (address, runtime, id) {
                return ref.read(localApiProvider).uninstallService(address, runtime, id);
              },
              serviceAction: (address, runtime, id, action) {
                return ref.read(localApiProvider).serviceAction(
                  address,
                  runtime,
                  id,
                  action,
                );
              },
              openBrowser: (port, path, localIPs) =>
                  _openBrowser(node.hostname, ip, port, path, localIPs),
              onRemember: (target) async {
                if (key.isEmpty) {
                  return;
                }
                await _history.remember(key, target);
                if (mounted) {
                  setState(() {});
                }
              },
              onRemove: (target) async {
                if (key.isEmpty) {
                  return;
                }
                await _history.remove(key, target);
                if (mounted) {
                  setState(() {});
                }
              },
            );
          },
        );
      },
    );
  }
}
