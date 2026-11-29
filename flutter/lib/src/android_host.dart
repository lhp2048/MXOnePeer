import 'package:flutter/services.dart';

import 'engine.dart';

class AndroidHostPaths {
  const AndroidHostPaths({
    required this.stateDir,
    required this.engine,
    required this.hostname,
  });

  final String stateDir;
  final String engine;
  final String hostname;
}

class AndroidHost {
  AndroidHost(this._invoke);

  static const MethodChannel channel = MethodChannel('com.mx1024.mxonepeer/host');

  static final AndroidHost platform = AndroidHost((method) {
    return channel.invokeMethod<Object>(method);
  });

  final Future<Object?> Function(String method) _invoke;

  Future<AndroidHostPaths> paths() async {
    final value = await _invoke('paths');
    if (value is! Map) {
      throw StateError('android host paths missing');
    }
    final stateDir = value['stateDir'];
    final nativeDir = value['nativeLibraryDir'];
    final hostname = value['hostname'];
    if (stateDir is! String || stateDir.isEmpty || nativeDir is! String || hostname is! String) {
      throw StateError('android host paths missing');
    }
    return AndroidHostPaths(
      stateDir: stateDir,
      engine: androidEngineFile(nativeDir),
      hostname: hostname,
    );
  }

  Future<void> keepAlive() {
    return _invoke('keepAlive');
  }

  Future<void> stop() {
    return _invoke('stop');
  }
}
