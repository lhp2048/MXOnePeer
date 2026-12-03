class InstalledService {
  const InstalledService({
    required this.productId,
    required this.title,
    this.subtitle = '',
    this.version = '',
    this.installDir = '',
    this.port = 0,
    this.healthPath = '',
  });

  final String productId;
  final String title;
  final String subtitle;
  final String version;
  final String installDir;
  final int port;
  final String healthPath;

  factory InstalledService.fromJson(Map<String, dynamic> json) {
    final port = json['port'];
    return InstalledService(
      productId: json['productId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      version: json['version'] as String? ?? '',
      installDir: json['installDir'] as String? ?? '',
      port: port is int ? port : 0,
      healthPath: json['healthPath'] as String? ?? '',
    );
  }
}
