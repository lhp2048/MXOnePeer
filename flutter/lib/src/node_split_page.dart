import 'package:flutter/material.dart';

import 'node.dart';
import 'node_key.dart';
import 'node_list_page.dart';

class NodeSplitPage extends StatefulWidget {
  const NodeSplitPage({
    super.key,
    required this.nodes,
    required this.detail,
  });

  final List<TailNode> nodes;
  final Widget Function(TailNode node) detail;

  @override
  State<NodeSplitPage> createState() => _NodeSplitPageState();
}

class _NodeSplitPageState extends State<NodeSplitPage> {
  String? _selectedKey;

  @override
  void initState() {
    super.initState();
    _selectedKey = nextSelectedKey(widget.nodes, null);
  }

  @override
  void didUpdateWidget(NodeSplitPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedKey = nextSelectedKey(widget.nodes, _selectedKey);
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

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return ColoredBox(
      color: Colors.white,
      child: Row(
        children: [
          SizedBox(
            width: 220,
            child: ColoredBox(
              color: const Color(0xFFF2F2F7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text('节点', style: TextStyle(color: Color(0xFF8E8E93))),
                  ),
                  Expanded(
                    child: widget.nodes.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Text('还没有节点'),
                          )
                        : NodeListPage(
                            nodes: widget.nodes,
                            selectedKey: _selectedKey,
                            onOpen: (node) {
                              setState(() {
                                _selectedKey =
                                    nodeKey(node.dnsName, node.hostname);
                              });
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const Center(child: Text('选择一个节点'))
                : KeyedSubtree(
                    key: ValueKey<String>(
                      '${selected.dnsName}|${selected.hostname}|${selected.tailscaleIPs.join(',')}|${selected.self}',
                    ),
                    child: widget.detail(selected),
                  ),
          ),
        ],
      ),
    );
  }
}
