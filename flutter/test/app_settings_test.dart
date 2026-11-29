import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/app_settings.dart';

void main() {
  test('settings default off and survive a new instance', () async {
    final dir = await Directory.systemTemp.createTemp('mxonepeer-settings');
    final file = File('${dir.path}/settings.json');
    final store = FileAppSettings(file);
    expect((await store.load()).systemBrowser, isFalse);
    expect((await store.load()).preferDirect, isTrue);

    expect(
      await store.save(const AppSettings(systemBrowser: true, preferDirect: true)),
      isTrue,
    );
    final loaded = await FileAppSettings(file).load();
    expect(loaded.systemBrowser, isTrue);
    expect(loaded.preferDirect, isTrue);
    final mode = (await file.stat()).mode & 0x1ff;
    expect(mode, 0x180);

    await file.writeAsString('{"version":1,"systemBrowser":true}');
    expect((await FileAppSettings(file).load()).preferDirect, isTrue);

    await file.writeAsString('{"version":1,"systemBrowser":true,"preferDirect":false}');
    expect((await FileAppSettings(file).load()).preferDirect, isFalse);

    await file.writeAsString('{"version":2,"systemBrowser":true}');
    expect((await FileAppSettings(file).load()).systemBrowser, isFalse);
    expect((await FileAppSettings(file).load()).preferDirect, isTrue);
    await dir.delete(recursive: true);
  });
}
