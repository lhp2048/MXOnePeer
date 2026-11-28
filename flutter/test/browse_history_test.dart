import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/browse_history.dart';

void main() {
  test('shown path gains a leading slash', () {
    expect(shownPath('  '), '');
    expect(shownPath('admin'), '/admin');
    expect(shownPath('/admin'), '/admin');
  });

  test('memory history dedupes and moves the latest to the front', () async {
    final history = MemoryBrowseHistory();
    expect(await history.remember('host.tail.net', const BrowseTarget(80, 'admin')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(443, '')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(80, 'admin')), isTrue);
    expect(await history.load('host.tail.net'), const [
      BrowseTarget(80, 'admin'),
      BrowseTarget(443, ''),
    ]);
    expect(await history.remove('host.tail.net', const BrowseTarget(80, 'admin')), isTrue);
    expect(await history.load('host.tail.net'), const [BrowseTarget(443, '')]);
  });

  test('file history survives a new instance and skips a bad file', () async {
    final dir = await Directory.systemTemp.createTemp('mxonepeer-history');
    final file = File('${dir.path}/browse-history.json');
    final history = FileBrowseHistory(file);
    expect(await history.remember('host.tail.net', const BrowseTarget(8080, 'admin')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(8080, 'admin')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(9, '')), isTrue);

    final again = FileBrowseHistory(file);
    expect(await again.load('host.tail.net'), const [
      BrowseTarget(9, ''),
      BrowseTarget(8080, 'admin'),
    ]);
    final mode = (await file.stat()).mode & 0x1ff;
    expect(mode, 0x180);
    expect(File('${file.path}.tmp').existsSync(), isFalse);

    final skipped = File('${dir.path}/skipped.json');
    await skipped.writeAsString(
      '{"version":1,"nodes":{"host.tail.net":[{"port":"80","path":"x"},{"port":7,"path":"ok"}]}}',
    );
    expect(await FileBrowseHistory(skipped).load('host.tail.net'), const [
      BrowseTarget(7, 'ok'),
    ]);

    await file.writeAsString('{"version":2,"nodes":{}}');
    final reset = FileBrowseHistory(file);
    expect(await reset.load('host.tail.net'), isEmpty);

    final blocked = Directory('${dir.path}/blocked.json');
    await blocked.create();
    final failing = FileBrowseHistory(File(blocked.path));
    expect(await failing.remember('host.tail.net', const BrowseTarget(80, '')), isFalse);
    expect(await failing.load('host.tail.net'), const [BrowseTarget(80, '')]);
    expect(await FileBrowseHistory(File(blocked.path)).load('host.tail.net'), isEmpty);
    await dir.delete(recursive: true);
  });
}
