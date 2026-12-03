import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/maintenance.dart';
import 'package:mxonepeer_client/src/browse_history.dart';
import 'package:mxonepeer_client/src/local_api.dart';
import 'package:mxonepeer_client/src/node.dart';
import 'package:mxonepeer_client/src/node_detail_page.dart';
import 'package:mxonepeer_client/src/node_list_page.dart';
import 'package:mxonepeer_client/src/node_split_page.dart';
import 'package:mxonepeer_client/src/service.dart';
import 'package:mxonepeer_client/src/service_page.dart';
import 'package:mxonepeer_client/src/settings_page.dart';

void main() {
  testWidgets('narrow screen opens a node over the list', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.macOS),
      home: NodeSplitPage(
        nodes: const [
          TailNode(
            hostname: 'peer',
            dnsName: 'peer.tailnet.ts.net',
            tailscaleIPs: ['100.64.0.2'],
          ),
        ],
        detail: (_) => const Text('节点详情'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('peer'), findsOneWidget);
    expect(find.text('节点详情'), findsNothing);

    await tester.tap(find.text('peer'));
    await tester.pumpAndSettle();
    expect(find.text('节点详情'), findsOneWidget);
    expect(find.text('peer'), findsNothing);

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('节点详情'), findsNothing);
    expect(find.text('peer'), findsOneWidget);
  });

  testWidgets('phone back and menu share a row', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: NodeSplitPage(
        nodes: const [
          TailNode(
            hostname: 'peer',
            dnsName: 'peer.tailnet.ts.net',
            tailscaleIPs: ['100.64.0.2'],
          ),
        ],
        detail: (_) => NodeDetailPage(
          ip: '100.64.0.2',
          loader: (_) async => const NodeStatus(hostname: 'peer', online: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('peer'));
    await tester.pumpAndSettle();
    final back = tester.getCenter(find.byTooltip('返回'));
    final menu = tester.getCenter(find.byIcon(Icons.more_horiz));
    expect((back.dy - menu.dy).abs(), lessThan(2));
  });

  testWidgets('a wide phone stays on the list until a node is opened', (tester) async {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.android),
      home: NodeSplitPage(
        nodes: const [
          TailNode(
            hostname: 'peer',
            dnsName: 'peer.tailnet.ts.net',
            tailscaleIPs: ['100.64.0.2'],
          ),
        ],
        detail: (_) => const Text('节点详情'),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('peer'), findsOneWidget);
    expect(find.text('节点详情'), findsNothing);
    expect(find.text('选择一个节点'), findsNothing);
  });

  testWidgets('logout button calls back', (tester) async {
    var loggedOut = false;
    await tester.pumpWidget(MaterialApp(
      home: SettingsPage(
        systemBrowser: false,
        onChanged: (_) {},
        onLogout: () async {
          loggedOut = true;
        },
        authKeyConfigured: true,
        authKeyMasked: 'tskey-auth-…abcd',
        version: '26.1129.2152',
      ),
    ));
    expect(find.text('版本 26.1129.2152'), findsOneWidget);
    expect(find.text('Auth Key'), findsOneWidget);
    expect(find.text('tskey-auth-…abcd'), findsOneWidget);
    await tester.tap(find.text('登出'));
    await tester.pump();
    expect(loggedOut, isTrue);
  });

  testWidgets('settings shows Tailscale account login', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: SettingsPage(
        systemBrowser: false,
        onChanged: (_) {},
        onLogout: () async {},
      ),
    ));
    expect(find.text('Tailscale 账号'), findsOneWidget);
    expect(find.text('已用 Tailscale 账号登录'), findsOneWidget);
    expect(find.text('Auth Key'), findsNothing);
  });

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
      theme: ThemeData(platform: TargetPlatform.macOS),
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

  testWidgets('switching the selected node reloads detail', (tester) async {
    final nodes = [
      TailNode(
        hostname: 'one',
        dnsName: 'one.tail',
        tailscaleIPs: const ['100.64.0.1'],
        online: true,
      ),
      TailNode(
        hostname: 'two',
        dnsName: 'two.tail',
        tailscaleIPs: const ['100.64.0.2'],
        online: true,
      ),
    ];

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.macOS),
      home: NodeSplitPage(
        nodes: nodes,
        detail: (node) {
          return NodeDetailPage(
            ip: node.tailscaleIPs.first,
            loader: (ip) async {
              return NodeStatus(
                hostname: ip == '100.64.0.1' ? 'one' : 'two',
                dnsName: ip == '100.64.0.1' ? 'one.tail' : 'two.tail',
              );
            },
          );
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('one.tail'), findsOneWidget);

    await tester.tap(find.text('two'));
    await tester.pumpAndSettle();

    expect(find.text('two.tail'), findsOneWidget);
    expect(find.text('one.tail'), findsNothing);
    expect(find.text('one'), findsOneWidget);
  });

  testWidgets('settings switch replaces the node detail', (tester) async {
    var systemBrowser = false;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.macOS),
      home: StatefulBuilder(
        builder: (context, setState) {
          return NodeSplitPage(
            nodes: const [
              TailNode(hostname: 'peer', dnsName: 'peer.tail', tailscaleIPs: ['100.64.0.2']),
            ],
            settings: SettingsPage(
              systemBrowser: systemBrowser,
              onChanged: (value) => setState(() => systemBrowser = value),
            ),
            detail: (_) => const Text('节点详情'),
          );
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('节点详情'), findsOneWidget);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(find.text('用系统浏览器打开'), findsOneWidget);
    expect(find.text('节点详情'), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(systemBrowser, isTrue);

    await tester.tap(find.text('peer'));
    await tester.pumpAndSettle();
    expect(find.text('节点详情'), findsOneWidget);
    expect(find.text('用系统浏览器打开'), findsNothing);
  });

  testWidgets('pulling the node list refreshes', (tester) async {
    var count = 0;
    final done = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: NodeSplitPage(
        nodes: const [
          TailNode(hostname: 'peer', online: true),
        ],
        detail: _unusedDetail,
        onRefresh: () {
          count++;
          return done.future;
        },
      ),
    ));

    await tester.drag(find.text('peer'), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(count, 1);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);

    done.complete();
    await tester.pumpAndSettle();
    expect(find.byType(RefreshProgressIndicator), findsNothing);
  });

  testWidgets('empty split explains that there are no nodes', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.macOS),
      home: const NodeSplitPage(nodes: [], detail: _unusedDetail),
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
    expect(find.text('客户端'), findsOneWidget);
    expect(
      find.text('verylonghostname-that-should-ellipsize本机'),
      findsNothing,
    );
  });

  testWidgets('peer list shows 节点 or 客户端', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: NodeListPage(
        nodes: const [
          TailNode(hostname: 'box', runtime: 'go/linux/amd64', online: true),
          TailNode(hostname: 'phone', runtime: 'client/android/arm64', online: true),
        ],
        onOpen: (_) {},
      ),
    ));
    expect(find.text('节点'), findsOneWidget);
    expect(find.text('客户端'), findsOneWidget);
    expect(find.text('本机'), findsNothing);
  });

  testWidgets('maintenance page lists a service and runs status', (tester) async {
    var applied = '';
    await tester.pumpWidget(MaterialApp(
      home: ServicePage(
        nodeKey: '100.64.0.2',
        hub: MaintenanceHub(),
        load: () async => const [
          InstalledService(
            productId: 'camera',
            title: 'Camera',
            subtitle: '门口',
            version: '1',
            installDir: '/opt/camera',
            port: 18099,
            healthPath: '/health',
          ),
        ],
        watchApply: (action, _, __) {
          applied = action;
          return Stream.value(const MaintenanceEvent(ok: true));
        },
        watchUninstall: (_) => const Stream.empty(),
        act: (id, action) async => '$id $action',
        pick: () async => const UpgradePick('camera.zip', [1]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Camera'), findsOneWidget);
    expect(find.text('/opt/camera'), findsOneWidget);
    await tester.tap(find.text('状态'));
    await tester.pumpAndSettle();
    expect(find.text('camera status'), findsOneWidget);
    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    expect(applied, 'install');
    expect(find.text('camera.zip'), findsOneWidget);
    expect(find.text('完成'), findsWidgets);
  });

  testWidgets('a running install keeps one log page and the log can be copied', (tester) async {
    var calls = 0;
    final gate = StreamController<MaintenanceEvent>();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        copied = args['text'] as String?;
      }
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      unawaited(gate.close());
    });
    await tester.pumpWidget(MaterialApp(
      home: ServicePage(
        nodeKey: '100.64.0.2',
        hub: MaintenanceHub(),
        load: () async => const [
          InstalledService(productId: 'camera', title: 'Camera', version: '1'),
        ],
        watchApply: (action, _, __) {
          calls += 1;
          return gate.stream;
        },
        watchUninstall: (_) => const Stream.empty(),
        act: (_, __) async => '',
        pick: () async => const UpgradePick('camera.zip', [1]),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    gate.add(const MaintenanceEvent(stage: '正在安装'));
    gate.add(const MaintenanceEvent(log: 'hello from script'));
    await tester.pump();
    expect(find.text('正在安装'), findsWidgets);
    expect(find.textContaining('hello from script'), findsOneWidget);
    final log = tester.getSize(find.byKey(const Key('maintenance-log')));
    expect(log.width, greaterThan(700));
    expect(log.height, greaterThan(200));
    await tester.tap(find.text('复制日志'));
    await tester.pump();
    expect(copied, contains('hello from script'));
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.widgetWithText(FilledButton, '安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(calls, 1);
    expect(find.textContaining('hello from script'), findsOneWidget);
  });

  testWidgets('wrong upgrade filename is rejected', (tester) async {
    var sent = false;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(
          hostname: 'peer',
          runtime: 'go/linux/amd64',
          online: true,
        ),
        pickUpgrade: () async => UpgradePick('mxonepeer-darwin-arm64', [1]),
        sendUpgrade: (_, __, ___) async {
          sent = true;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新'));
    await tester.pumpAndSettle();
    expect(find.text('文件名不正确'), findsOneWidget);
    expect(sent, isFalse);
  });

  testWidgets('valid upgrade file uploads after menu', (tester) async {
    String? sentName;
    List<int>? sentBytes;
    var opened = false;
    final started = Completer<void>();
    final finish = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(
          hostname: 'peer',
          runtime: 'go/linux/amd64',
          online: true,
        ),
        pickUpgrade: () async => UpgradePick('mxonepeer-linux-amd64', [7]),
        sendUpgrade: (_, filename, bytes) async {
          sentName = filename;
          sentBytes = bytes;
          started.complete();
          await finish.future;
        },
        openBrowser: (_, __, ___) async {
          opened = true;
          return '';
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新'));
    await started.future;
    await tester.pump();
    expect(find.text('正在上传 mxonepeer-linux-amd64'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '打开')).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), '8080');
    await tester.tap(find.text('打开'));
    await tester.pump();
    expect(opened, isFalse);
    finish.complete();
    await tester.pumpAndSettle();
    expect(sentName, 'mxonepeer-linux-amd64');
    expect(sentBytes, [7]);
    expect(find.text('节点正在重启'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '打开')).onPressed,
      isNotNull,
    );
  });

  testWidgets('client runtime has no upgrade menu', (tester) async {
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
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    expect(find.text('刷新'), findsOneWidget);
    expect(find.text('更新'), findsNothing);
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
        pickUpgrade: () async => null,
        sendUpgrade: (_, __, ___) async {},
        openBrowser: (_, __, ___) async => '',
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('读不到状态'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '打开')).onPressed,
      isNull,
    );

    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新'));
    await tester.pumpAndSettle();

    expect(find.text('状态'), findsOneWidget);
    expect(find.text('peer.tailnet.ts.net'), findsOneWidget);
    expect(find.text('100.64.0.2'), findsOneWidget);
    expect(find.text('fd7a:115c:a1e0::1'), findsOneWidget);
    expect(find.text('离线'), findsOneWidget);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.text('go/linux/amd64'), findsOneWidget);
    expect(find.text('节点'), findsOneWidget);
    expect(find.text('打开网页'), findsOneWidget);
    expect(find.byIcon(Icons.more_horiz), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '打开')).onPressed,
      isNull,
    );
    expect(loads, 2);
  });

  testWidgets('successful open remembers a card and a failed open does not', (tester) async {
    final remembered = <BrowseTarget>[];
    var fail = true;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(hostname: 'peer', runtime: '', online: true),
        openBrowser: (_, __, ___) async {
          if (fail) {
            throw LocalApiException('传不上去');
          }
          return '';
        },
        onRemember: (target) async {
          remembered.add(target);
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '80/ admin');
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(remembered, isEmpty);
    expect(find.text('传不上去'), findsOneWidget);

    fail = false;
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(remembered, const [BrowseTarget(80, 'admin')]);
  });

  testWidgets('an opened page keeps its title on the card', (tester) async {
    final remembered = <BrowseTarget>[];
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(hostname: 'peer', online: true),
        history: const [BrowseTarget(8080, 'admin', title: '控制台')],
        openBrowser: (_, __, ___) async => '控制台',
        onRemember: (target) async {
          remembered.add(target);
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('控制台'), findsOneWidget);
    expect(find.text('8080/admin'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '80');
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(remembered.single.title, '控制台');
    expect(remembered.single.port, 80);
  });

  testWidgets('history card reopens and long press deletes only that card', (tester) async {
    final opened = <List<Object>>[];
    BrowseTarget? removed;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(hostname: 'peer', online: true),
        history: const [BrowseTarget(8080, 'admin'), BrowseTarget(9, '')],
        openBrowser: (port, path, localIPs) async {
          opened.add([port, path]);
          return '';
        },
        onRemove: (target) async {
          removed = target;
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(Wrap), findsOneWidget);
    expect(find.text('8080/admin'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);

    await tester.tap(find.text('8080/admin'));
    await tester.pumpAndSettle();
    expect(opened, [
      [8080, 'admin'],
    ]);

    await tester.longPress(find.text('9'));
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text('打开网页'));
    await tester.pumpAndSettle();
    expect(find.text('删除'), findsNothing);
    expect(opened, [
      [8080, 'admin'],
    ]);

    await tester.longPress(find.text('9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(removed, const BrowseTarget(9, ''));
  });

  testWidgets('a closed port stays on a marked card', (tester) async {
    final remembered = <BrowseTarget>[];
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(hostname: 'peer', online: true),
        history: const [BrowseTarget(9, '', failed: true)],
        openBrowser: (_, __, ___) async {
          throw LocalApiException('打不开这个端口');
        },
        onRemember: (target) async {
          remembered.add(target);
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('打不开'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);

    await tester.enterText(find.byType(TextField), '9');
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(remembered.single.port, 9);
    expect(remembered.single.path, '');
    expect(remembered.single.failed, isTrue);
    expect(find.text('打不开这个端口'), findsOneWidget);
  });

  testWidgets('a non numeric port is rejected before open', (tester) async {
    var opened = false;
    await tester.pumpWidget(MaterialApp(
      home: NodeDetailPage(
        ip: '100.64.0.2',
        loader: (_) async => const NodeStatus(hostname: 'peer', online: true),
        openBrowser: (_, __, ___) async {
          opened = true;
          return '';
        },
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'abc');
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.text('端口不正确'), findsOneWidget);
    expect(opened, isFalse);
  });
}

Widget _unusedDetail(TailNode node) {
  return const SizedBox.shrink();
}
