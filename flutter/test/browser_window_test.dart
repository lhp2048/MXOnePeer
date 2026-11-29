import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/browser_window.dart';

void main() {
  test('browser window passes the title and url', () async {
    String? title;
    String? url;
    final window = BrowserWindow((nextTitle, nextUrl) async {
      title = nextTitle;
      url = nextUrl;
    });
    await window.open('peer  80/admin', 'http://127.0.0.1:18021/x');
    expect(title, 'peer  80/admin');
    expect(url, 'http://127.0.0.1:18021/x');
    expect(BrowserWindow.channel.name, 'com.mx1024.mxonepeer/browser');
    expect(browserTitle('peer', 80, 'admin'), 'peer  80/admin');
    expect(browserTitle('peer', 80, '  '), 'peer  80');
  });

  test('system browser receives the local proxy url', () async {
    String? url;
    final window = BrowserWindow(
      (_, __) async {},
      openSystem: (nextUrl) async {
        url = nextUrl;
      },
    );
    await window.openSystem('http://127.0.0.1:41000/admin');
    expect(url, 'http://127.0.0.1:41000/admin');
  });
}
