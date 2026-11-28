import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/node.dart';
import 'package:mxonepeer_client/src/node_detail_page.dart';
import 'package:mxonepeer_client/src/node_list_page.dart';
import 'package:mxonepeer_client/src/node_split_page.dart';

void main() {
  testWidgets('split keeps the list beside a failed detail', (tester) async {
    final nodes = [
      TailNode(
        hostname: 'peer',
        dnsName: 'peer.tailnet.ts.net',
        tailscaleIPs: const ['100.64.0.2'],
        online: false,
      ),
    ];

    await tester.pumpWidget(MaterialApp(
      home: NodeSplitPage(
        nodes: nodes,
        detail: (node) {
          return NodeDetailPage(
            ip: node.tailscaleIPs.first,
            loader: (_) async {
              throw Exception('fail');
            },
          );
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('peer'), findsWidgets);
    expect(find.text('离线'), findsOneWidget);
    expect(find.text('读不到状态'), findsOneWidget);
    expect(find.text('100.64.0.2'), findsNothing);
  });

  testWidgets('empty split explains that there are no nodes', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: NodeSplitPage(nodes: [], detail: _unusedDetail),
    ));
    expect(find.text('还没有节点'), findsOneWidget);
    expect(find.text('选择一个节点'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFFF2F2F7),
      ),
      findsWidgets,
    );
  });

  testWidgets('self node shows hostname and 本机 as separate texts', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: NodeListPage(
        nodes: [
          TailNode(
            hostname: 'verylonghostname-that-should-ellipsize',
            dnsName: 'mac.tailnet.ts.net',
            tailscaleIPs: const ['100.64.0.1'],
            online: true,
            self: true,
          ),
        ],
        onOpen: (_) {},
      ),
    ));

    expect(
      find.text('verylonghostname-that-should-ellipsize'),
      findsOneWidget,
    );
    expect(find.text('本机'), findsOneWidget);
    expect(
      find.text('verylonghostname-that-should-ellipsize本机'),
      findsNothing,
    );
  });

  testWidgets('wrong upgrade filename is rejected', (tester) async {
    var sent = false;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(
          hostname: 'peer',
          runtime: 'go/linux/amd64',
        ),
        pickUpgrade: () async => UpgradePick('mxonepeer-darwin-arm64', [1]),
        sendUpgrade: (_, __, ___) async {
          sent = true;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择文件'));
    await tester.pumpAndSettle();
    expect(find.text('文件名不正确'), findsOneWidget);
    expect(sent, isFalse);
  });

  testWidgets('valid upgrade file can be sent', (tester) async {
    String? sentName;
    List<int>? sentBytes;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(
          hostname: 'peer',
          runtime: 'go/linux/amd64',
        ),
        pickUpgrade: () async => UpgradePick('mxonepeer-linux-amd64', [7]),
        sendUpgrade: (_, filename, bytes) async {
          sentName = filename;
          sentBytes = bytes;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择文件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送'));
    await tester.pumpAndSettle();
    expect(sentName, 'mxonepeer-linux-amd64');
    expect(sentBytes, [7]);
    expect(find.text('节点正在重启'), findsOneWidget);
  });

  testWidgets('client runtime has no upgrade picker', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(
          hostname: 'peer',
          runtime: 'client/darwin/arm64',
        ),
        pickUpgrade: () async => null,
        sendUpgrade: (_, __, ___) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('选择文件'), findsNothing);
  });

  testWidgets('detail groups show status and refresh reloads', (tester) async {
    var loads = 0;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async {
          loads += 1;
          if (loads == 1) {
            throw Exception('fail');
          }
          return const NodeStatus(
            hostname: 'peer',
            dnsName: 'peer.tailnet.ts.net',
            tailscaleIPs: ['100.64.0.2', 'fd7a:115c:a1e0::1'],
            online: false,
            backendState: 'Offline',
            runtime: 'go/linux/amd64',
          );
        },
        openBrowser: (_, __) async {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('读不到状态'), findsOneWidget);
    expect(find.text('选择文件'), findsNothing);
    expect(find.text('端口'), findsOneWidget);
    expect(find.text('刷新'), findsOneWidget);

    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();

    expect(find.text('状态'), findsOneWidget);
    expect(find.text('peer.tailnet.ts.net'), findsOneWidget);
    expect(find.text('100.64.0.2'), findsOneWidget);
    expect(find.text('fd7a:115c:a1e0::1'), findsOneWidget);
    expect(find.text('离线'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('go/linux/amd64'), findsOneWidget);
    expect(find.text('打开网页'), findsOneWidget);
    expect(loads, 2);
  });
}

Widget _unusedDetail(TailNode node) {
  return const SizedBox.shrink();
}
