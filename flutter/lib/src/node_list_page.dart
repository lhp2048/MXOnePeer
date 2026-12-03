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

  static const _odd = Color(0xFFF2F2F7);
  static const _even = Color(0xFFE8E8ED);
  static const _selected = Colors.white;
  static const _selfBg = Color(0xFFFFFFFF);
  static const _selfSelected = Color(0xFFF0F0F5);
  static const _line = Color(0xFFD1D1D6);
  static const _muted = Color(0xFF8E8E93);
  static const scrollPhysics = AlwaysScrollableScrollPhysics(
    parent: BouncingScrollPhysics(),
  );

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _odd,
      child: Material(
        color: Colors.transparent,
        child: ListView.builder(
          physics: scrollPhysics,
          itemCount: nodes.length,
          itemBuilder: (context, index) {
            final node = nodes[index];
            final key = nodeKey(node.dnsName, node.hostname);
            final selected =
                selectedKey != null && selectedKey == key && key.isNotEmpty;
            if (node.self) {
              return _selfTile(node, selected: selected);
            }
            final peerIndex = nodes.first.self ? index - 1 : index;
            final stripe = peerIndex.isEven ? _odd : _even;
            return Material(
              color: selected ? _selected : stripe,
              child: ListTile(
                title: Text(
                  node.hostname,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
                subtitle: Text(node.online ? '在线' : '离线'),
                trailing: _kindChip(node),
                onTap: () => onOpen(node),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _selfTile(TailNode node, {required bool selected}) {
    return Material(
      color: selected ? _selfSelected : _selfBg,
      child: InkWell(
        onTap: () => onOpen(node),
        child: Container(
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: _line, width: 0.5),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.hostname,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      node.online ? '在线' : '离线',
                      style: const TextStyle(color: _muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _chip('本机'),
              const SizedBox(width: 6),
              _chip(nodeKindLabel(self: true, runtime: node.runtime)),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _kindChip(TailNode node) {
    final label = nodeKindLabel(self: node.self, runtime: node.runtime);
    if (label.isEmpty) {
      return null;
    }
    return _chip(label);
  }

  Widget _chip(String label) {
    if (label.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: _muted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
