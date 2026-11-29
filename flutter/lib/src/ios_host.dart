import 'package:flutter/services.dart';

class IosHostPaths {
  const IosHostPaths({required this.stateDir, required this.hostname});

  final String stateDir;
  final String hostname;
}

class IosHost {
  IosHost(this._invoke);

  static const MethodChannel channel = MethodChannel('com.mx1024.mxonepeer/host');

  static final IosHost platform = IosHost((method, [arguments]) {
    return channel.invokeMethod<Object>(method, arguments);
  });

  final Future<Object?> Function(String method, [Object? arguments]) _invoke;

  Future<IosHostPaths> paths() async {
    final value = await _invoke('paths');
    if (value is! Map) {
      throw StateError('ios host paths missing');
    }
    final stateDir = value['stateDir'];
    final hostname = value['hostname'];
    if (stateDir is! String || stateDir.isEmpty || hostname is! String || hostname.isEmpty) {
      throw StateError('ios host paths missing');
    }
    return IosHostPaths(stateDir: stateDir, hostname: hostname);
  }

  Future<void> start(String stateDir, String hostname) async {
    await _invoke('start', {'stateDir': stateDir, 'hostname': hostname});
  }
}
