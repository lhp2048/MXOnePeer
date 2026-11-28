import 'node.dart';

String nodeKey(String dnsName, String hostname) {
  final dns = dnsName.trim();
  if (dns.isNotEmpty) {
    return dns;
  }
  return hostname.trim();
}

String? nextSelectedKey(List<TailNode> nodes, String? current) {
  if (nodes.isEmpty) {
    return null;
  }
  if (current != null && current.isNotEmpty) {
    for (final node in nodes) {
      if (nodeKey(node.dnsName, node.hostname) == current) {
        return current;
      }
    }
  }
  return nodeKey(nodes.first.dnsName, nodes.first.hostname);
}
