class TailNode {
  const TailNode({
    required this.hostname,
    this.dnsName = '',
    this.tailscaleIPs = const [],
    this.online = false,
    this.self = false,
    this.runtime = '',
  });

  final String hostname;
  final String dnsName;
  final List<String> tailscaleIPs;
  final bool online;
  final bool self;
  final String runtime;

  TailNode copyWith({String? runtime}) {
    return TailNode(
      hostname: hostname,
      dnsName: dnsName,
      tailscaleIPs: tailscaleIPs,
      online: online,
      self: self,
      runtime: runtime ?? this.runtime,
    );
  }

  factory TailNode.fromJson(Map<String, dynamic> json) {
    return TailNode(
      hostname: json['hostname'] as String? ?? '',
      dnsName: json['dnsName'] as String? ?? '',
      tailscaleIPs: (json['tailscaleIPs'] as List<dynamic>? ?? const []).cast<String>(),
      online: json['online'] as bool? ?? false,
      self: json['self'] as bool? ?? false,
      runtime: json['runtime'] as String? ?? '',
    );
  }
}

String nodeKindLabel({required bool self, String runtime = ''}) {
  if (runtime.startsWith('go/') || runtime.startsWith('python/')) {
    return '节点';
  }
  if (runtime.startsWith('client/') || self) {
    return '客户端';
  }
  return '';
}

List<TailNode> pinSelfFirst(List<TailNode> nodes) {
  if (nodes.length < 2) {
    return nodes;
  }
  final self = <TailNode>[];
  final others = <TailNode>[];
  for (final node in nodes) {
    if (node.self) {
      self.add(node);
    } else {
      others.add(node);
    }
  }
  if (self.isEmpty) {
    return nodes;
  }
  return [...self, ...others];
}

class NodeStatus {
  const NodeStatus({
    required this.hostname,
    this.dnsName = '',
    this.tailscaleIPs = const [],
    this.localIPs = const [],
    this.online = false,
    this.backendState = '',
    this.runtime = '',
    this.version = '',
  });

  final String hostname;
  final String dnsName;
  final List<String> tailscaleIPs;
  final List<String> localIPs;
  final bool online;
  final String backendState;
  final String runtime;
  final String version;

  factory NodeStatus.fromJson(Map<String, dynamic> json) {
    return NodeStatus(
      hostname: json['hostname'] as String? ?? '',
      dnsName: json['dnsName'] as String? ?? '',
      tailscaleIPs: (json['tailscaleIPs'] as List<dynamic>? ?? const []).cast<String>(),
      localIPs: (json['localIPs'] as List<dynamic>? ?? const []).cast<String>(),
      online: json['online'] as bool? ?? false,
      backendState: json['backendState'] as String? ?? '',
      runtime: json['runtime'] as String? ?? '',
      version: json['version'] as String? ?? '',
    );
  }
}
