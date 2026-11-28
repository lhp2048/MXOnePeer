import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/node.dart';
import 'package:mxonepeer_client/src/node_key.dart';

void main() {
  test('node key prefers dns name', () {
    expect(nodeKey(' host.tailnet.ts.net ', 'host'), 'host.tailnet.ts.net');
    expect(nodeKey('   ', ' host '), 'host');
    expect(nodeKey('', '  '), '');
  });

  test('selection stays on the same node and falls back to the first', () {
    final first = TailNode(hostname: 'a', dnsName: 'a.tail.net');
    final second = TailNode(hostname: 'b', dnsName: 'b.tail.net');
    expect(nextSelectedKey([first, second], null), 'a.tail.net');
    expect(nextSelectedKey([first, second], 'b.tail.net'), 'b.tail.net');
    expect(nextSelectedKey([second], 'a.tail.net'), 'b.tail.net');
    expect(nextSelectedKey(const [], 'a.tail.net'), isNull);

    final nameless = TailNode(hostname: '  ', dnsName: '');
    expect(nextSelectedKey([nameless], null), '');
    final named = TailNode(hostname: 'a', dnsName: 'a.net');
    expect(nextSelectedKey([named, nameless], ''), 'a.net');
  });
}
