import 'dart:convert';
import 'dart:io';

class AppSettings {
  const AppSettings({this.systemBrowser = false, this.preferDirect = true});

  final bool systemBrowser;
  final bool preferDirect;
}

class FileAppSettings {
  FileAppSettings(this.file);

  final File file;

  Future<AppSettings> load() async {
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || decoded['version'] != 1) {
        return const AppSettings();
      }
      return AppSettings(
        systemBrowser: decoded['systemBrowser'] == true,
        preferDirect: decoded.containsKey('preferDirect')
            ? decoded['preferDirect'] == true
            : true,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<bool> save(AppSettings settings) async {
    try {
      final encoded = jsonEncode({
        'version': 1,
        'systemBrowser': settings.systemBrowser,
        'preferDirect': settings.preferDirect,
      });
      final tmp = File('${file.path}.tmp');
      await tmp.parent.create(recursive: true);
      await tmp.writeAsString(encoded, flush: true);
      if (!Platform.isWindows) {
        await Process.run('/bin/chmod', ['600', tmp.path]);
      }
      await tmp.rename(file.path);
      return true;
    } catch (_) {
      return false;
    }
  }
}
