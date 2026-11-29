import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/direct_probe.dart';

void main() {
  test('probeDirect returns the first address that answers as the proxy', () async {
    HttpServer proxy;
    try {
      proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 18021);
    } on SocketException {
      return;
    }
    addTearDown(() => proxy.close(force: true));
    proxy.listen((request) async {
      request.response.statusCode = 400;
      request.response.write('端口不正确\n');
      await request.response.close();
    });

    final hit = await probeDirect(['127.0.0.1', '10.255.255.254']);
    expect(hit, '127.0.0.1');
  });

  test('probeDirect returns null when nothing answers', () async {
    final hit = await probeDirect(['10.255.255.253']);
    expect(hit, isNull);
  });
}
