import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/browse_probe.dart';

void main() {
  test('a closed port is refused and an open page keeps its title', () async {
    final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    closed.listen((request) {
      request.response.statusCode = 502;
      request.response.write('打不开这个端口\n');
      request.response.close();
    });
    final open = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    open.listen((request) {
      request.response.headers.contentType = ContentType.html;
      request.response.write('<html><head><title> 控制台 &amp; 状态 </title></head></html>');
      request.response.close();
    });
    addTearDown(() async {
      await closed.close(force: true);
      await open.close(force: true);
    });

    final refused = await browsePage('http://127.0.0.1:${closed.port}/');
    expect(refused.refused, isTrue);
    expect(refused.title, '');
    final page = await browsePage('http://127.0.0.1:${open.port}/');
    expect(page.refused, isFalse);
    expect(page.title, '控制台 & 状态');
  });

  test('page title ignores a missing tag', () {
    expect(pageTitle('<html>ok</html>'), '');
    expect(pageTitle('<title>&#25511;&#x5236;</title>'), '控制');
  });
}