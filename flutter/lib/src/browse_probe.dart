import 'dart:convert';
import 'dart:io';

class BrowsePage {
  const BrowsePage({this.refused = false, this.title = ''});

  final bool refused;
  final String title;
}

Future<BrowsePage> browsePage(String page) async {
  final client = HttpClient();
  try {
    client.connectionTimeout = const Duration(seconds: 3);
    final request = await client.getUrl(Uri.parse(page));
    final response = await request.close().timeout(const Duration(seconds: 5));
    final bytes = await response.fold<List<int>>(<int>[], (buf, chunk) {
      if (buf.length < 32768) {
        buf.addAll(chunk);
      }
      return buf;
    }).timeout(const Duration(seconds: 3));
    final text = utf8.decode(bytes, allowMalformed: true);
    if (response.statusCode == 502 && text.contains('打不开这个端口')) {
      return const BrowsePage(refused: true);
    }
    return BrowsePage(title: pageTitle(text));
  } catch (_) {
    return const BrowsePage();
  } finally {
    client.close(force: true);
  }
}

String pageTitle(String html) {
  final match = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  if (match == null) {
    return '';
  }
  var text = match.group(1) ?? '';
  text = text.replaceAll(RegExp(r'<[^>]+>'), '');
  text = text.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (entity) {
    final token = entity.group(1)!;
    if (token == 'amp') return '&';
    if (token == 'lt') return '<';
    if (token == 'gt') return '>';
    if (token == 'quot') return '"';
    if (token == 'apos' || token == '#39') return "'";
    if (token.startsWith('#x')) {
      final code = int.tryParse(token.substring(2), radix: 16);
      return code == null ? entity.group(0)! : String.fromCharCode(code);
    }
    if (token.startsWith('#')) {
      final code = int.tryParse(token.substring(1));
      return code == null ? entity.group(0)! : String.fromCharCode(code);
    }
    return entity.group(0)!;
  });
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.length > 80) {
    return text.substring(0, 80);
  }
  return text;
}
