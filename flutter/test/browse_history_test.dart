import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/browse_history.dart';

void main() {
  test('shown path gains a leading slash', () {
    expect(shownPath('  '), '');
    expect(shownPath('admin'), '/admin');
    expect(shownPath('/admin'), '/admin');
  });

  test('one address field splits into port and path', () {
    expect(parseBrowseAddress(' 80/ admin '), const BrowseTarget(80, 'admin'));
    expect(parseBrowseAddress('8080'), const BrowseTarget(8080, ''));
    expect(parseBrowseAddress(':9/a'), const BrowseTarget(9, 'a'));
    expect(parseBrowseAddress('abc'), isNull);
    expect(parseBrowseAddress('http://example.com:8080/admin'), const BrowseTarget(8080, 'admin'));
    expect(parseBrowseAddress('https://node.tail/a/b?x=1'), const BrowseTarget(443, 'a/b?x=1'));
    expect(parseBrowseAddress('http://10.0.0.1/'), const BrowseTarget(80, ''));
    expect(parseBrowseAddress('http://host:9'), const BrowseTarget(9, ''));
    expect(browseAddressLabel(const BrowseTarget(8080, 'admin')), '8080/admin');
    expect(browseAddressLabel(const BrowseTarget(9, '')), '9');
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
    expect(await history.remember('host.tail.net', const BrowseTarget(80, 'admin', failed: true)), isTrue);
    expect((await history.load('host.tail.net')).first.failed, isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(80, 'admin')), isTrue);
    expect((await history.load('host.tail.net')).first.failed, isFalse);
    expect(await history.remove('host.tail.net', const BrowseTarget(80, 'admin')), isTrue);
    expect(await history.load('host.tail.net'), const [BrowseTarget(443, '')]);
  });

  test('file history survives a new instance and skips a bad file', () async {
    final dir = await Directory.systemTemp.createTemp('mxonepeer-history');
    final file = File('${dir.path}/browse-history.json');
    final history = FileBrowseHistory(file);
    expect(await history.remember('host.tail.net', const BrowseTarget(8080, 'admin')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(8080, 'admin')), isTrue);
    expect(await history.remember('host.tail.net', const BrowseTarget(9, '', failed: true)), isTrue);

    final again = FileBrowseHistory(file);
    final saved = await again.load('host.tail.net');
    expect(saved, const [
      BrowseTarget(9, ''),
      BrowseTarget(8080, 'admin'),
    ]);
    expect(saved.first.failed, isTrue);
    expect(saved.last.failed, isFalse);

    expect(
      await again.remember('host.tail.net', const BrowseTarget(443, '', title: '控制台')),
      isTrue,
    );
    final titled = await FileBrowseHistory(file).load('host.tail.net');
    expect(titled.first.title, '控制台');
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
