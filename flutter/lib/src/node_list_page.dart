import 'package:flutter/material.dart';

import 'node.dart';
import 'node_key.dart';

class NodeListPage extends StatelessWidget {
  const NodeListPage({
    super.key,
    required this.nodes,
    required this.onOpen,
    this.selectedKey,
  });

  final List<TailNode> nodes;
  final ValueChanged<TailNode> onOpen;
  final String? selectedKey;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFFF2F2F7),
      child: Material(
        color: Colors.transparent,
        child: ListView.builder(
          itemCount: nodes.length,
          itemBuilder: (context, index) {
            final node = nodes[index];
            final key = nodeKey(node.dnsName, node.hostname);
            final selected =
                selectedKey != null && selectedKey == key && key.isNotEmpty;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Material(
                color: selected ? Colors.white : const Color(0xFFF2F2F7),
                borderRadius: BorderRadius.circular(8),
                child: ListTile(
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          node.hostname,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                      if (node.self) ...[
                        const SizedBox(width: 8),
                        const Text('本机'),
                      ],
                    ],
                  ),
                  subtitle: Text(node.online ? '在线' : '离线'),
                  onTap: () => onOpen(node),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
