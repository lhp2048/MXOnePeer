import 'package:flutter/material.dart';

import 'node.dart';
import 'node_key.dart';
import 'node_list_page.dart';

class NodeSplitPage extends StatefulWidget {
  const NodeSplitPage({
    super.key,
    required this.nodes,
    required this.detail,
    this.settings,
    this.onRefresh,
  });

  final List<TailNode> nodes;
  final Widget Function(TailNode node) detail;
  final Widget? settings;
  final Future<void> Function()? onRefresh;

  @override
  State<NodeSplitPage> createState() => _NodeSplitPageState();
}

const _compactWidth = 600.0;

/// 手机竖屏和横屏都先看列表，再进入详情。桌面只有窗口变窄时才这样。
bool stackedLayout(TargetPlatform platform, double width) {
  switch (platform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      return true;
    case TargetPlatform.macOS:
    case TargetPlatform.windows:
    case TargetPlatform.linux:
    case TargetPlatform.fuchsia:
      return width < _compactWidth;
  }
}

class _NodeSplitPageState extends State<NodeSplitPage> {
  String? _selectedKey;
  bool _showSettings = false;
  bool _showDetail = false;

  @override
  void initState() {
    super.initState();
    _selectedKey = nextSelectedKey(widget.nodes, null);
  }

  @override
  void didUpdateWidget(NodeSplitPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedKey = nextSelectedKey(widget.nodes, _selectedKey);
    if (_selected == null) {
      _showDetail = false;
    }
  }

  TailNode? get _selected {
    final key = _selectedKey;
    if (key == null) {
      return null;
    }
    for (final node in widget.nodes) {
      if (nodeKey(node.dnsName, node.hostname) == key) {
        return node;
      }
    }
    return null;
  }

  bool _stacked(BuildContext context) {
    return stackedLayout(Theme.of(context).platform, MediaQuery.sizeOf(context).width);
  }

  void _openNode(TailNode node) {
    final stacked = _stacked(context);
    setState(() {
      _showSettings = false;
      _showDetail = stacked;
      _selectedKey = nodeKey(node.dnsName, node.hostname);
    });
  }

  void _openSettings() {
    setState(() {
      _showSettings = true;
      _showDetail = false;
    });
  }

  void _backToList() {
    setState(() {
      _showSettings = false;
      _showDetail = false;
    });
  }

  Widget _detailOf(TailNode selected) {
    return KeyedSubtree(
      key: ValueKey<String>(
        '${selected.dnsName}|${selected.hostname}|${selected.tailscaleIPs.join(',')}|${selected.self}',
      ),
      child: widget.detail(selected),
    );
  }

  Widget _nodesBody() {
    if (widget.nodes.isEmpty) {
      const empty = Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text('还没有节点'),
      );
      if (widget.onRefresh == null) {
        return empty;
      }
      return ListView(
        physics: NodeListPage.scrollPhysics,
        children: const [empty],
      );
    }
    return NodeListPage(
      nodes: widget.nodes,
      selectedKey: _selectedKey,
      onOpen: _openNode,
    );
  }

  Widget _refreshable(Widget child) {
    final refresh = widget.onRefresh;
    if (refresh == null) {
      return child;
    }
    return RefreshIndicator(onRefresh: refresh, child: child);
  }

  Widget _list() {
    return ColoredBox(
      color: const Color(0xFFF2F2F7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _refreshable(_nodesBody())),
          if (widget.settings != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
              child: Material(
                color: _showSettings ? Colors.white : const Color(0xFFF2F2F7),
                borderRadius: BorderRadius.circular(8),
                child: ListTile(
                  leading: const Icon(Icons.settings, size: 18, color: Color(0xFF8E8E93)),
                  title: const Text('设置'),
                  onTap: _openSettings,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _phonePage(Widget child) {
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: '返回',
                onPressed: _backToList,
                icon: const Icon(Icons.arrow_back),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }

  Widget _phoneDetail(Widget child) {
    return ColoredBox(
      color: Colors.white,
      child: SafeArea(
        child: Stack(
          children: [
            child,
            IconButton(
              tooltip: '返回',
              onPressed: _backToList,
              icon: const Icon(Icons.arrow_back),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final stacked = _stacked(context);
    if (stacked) {
      final page = _showSettings && widget.settings != null
          ? _phonePage(widget.settings!)
          : _showDetail && selected != null
              ? _phoneDetail(_detailOf(selected))
              : SafeArea(child: _list());
      return PopScope(
        canPop: !_showDetail && !_showSettings,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            return;
          }
          _backToList();
        },
        child: page,
      );
    }
    return ColoredBox(
      color: Colors.white,
      child: Row(
        children: [
          SizedBox(width: 220, child: _list()),
          const VerticalDivider(width: 1),
          Expanded(
            child: _showSettings && widget.settings != null
                ? widget.settings!
                : selected == null
                    ? const Center(child: Text('选择一个节点'))
                    : _detailOf(selected),
          ),
        ],
      ),
    );
  }
}
