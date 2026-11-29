import 'package:flutter/services.dart';

import 'browse_history.dart';

String browserTitle(String hostname, int port, String path) {
  return '$hostname  $port${shownPath(path)}';
}

class BrowserWindow {
  BrowserWindow(this._open, {Future<void> Function(String url)? openSystem})
      : _openSystem = openSystem;

  static const MethodChannel channel = MethodChannel('com.mx1024.mxonepeer/browser');

  static final BrowserWindow platform = BrowserWindow(
    (title, url) async {
      try {
        await channel.invokeMethod<void>('open', {'title': title, 'url': url});
      } on PlatformException {
        throw Exception('打不开窗口');
      }
    },
    openSystem: (url) async {
      try {
        await channel.invokeMethod<void>('openSystem', {'url': url});
      } on PlatformException {
        throw Exception('打不开窗口');
      }
    },
  );

  final Future<void> Function(String title, String url) _open;
  final Future<void> Function(String url)? _openSystem;

  Future<void> open(String title, String url) {
    return _open(title, url);
  }

  Future<void> openSystem(String url) {
    final openSystem = _openSystem;
    if (openSystem == null) {
      throw Exception('打不开窗口');
    }
    return openSystem(url);
  }
}
