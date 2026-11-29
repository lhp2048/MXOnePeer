import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/node.dart';

void main() {
  test('pinSelfFirst keeps self at the front', () {
    final nodes = pinSelfFirst(const [
      TailNode(hostname: 'b', self: false),
      TailNode(hostname: 'me', self: true),
      TailNode(hostname: 'a', self: false),
    ]);
    expect(nodes.map((n) => n.hostname).toList(), ['me', 'b', 'a']);
  });

  test('nodeKindLabel distinguishes node and client', () {
    expect(nodeKindLabel(self: false, runtime: 'go/linux/amd64'), '节点');
    expect(nodeKindLabel(self: false, runtime: 'python/darwin/arm64'), '节点');
    expect(nodeKindLabel(self: false, runtime: 'client/darwin/arm64'), '客户端');
    expect(nodeKindLabel(self: true), '客户端');
    expect(nodeKindLabel(self: false), '');
  });
}
