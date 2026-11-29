import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mxonepeer_client/src/connecting_page.dart';
import 'package:mxonepeer_client/src/session.dart';

void main() {
  test('sessionConnecting is true when auth key is saved', () {
    expect(
      sessionConnecting(
        const ClientSession(
          backendState: 'Starting',
          online: false,
          authKeyConfigured: true,
          authKeyMasked: 'tskey-auth-…abcd',
        ),
        '',
      ),
      isTrue,
    );
  });

  test('sessionConnecting is false when login is needed', () {
    expect(
      sessionConnecting(
        const ClientSession(backendState: 'NeedsLogin', online: false),
        '',
      ),
      isFalse,
    );
  });

  testWidgets('connecting page shows progress', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ConnectingPage(
        session: const ClientSession(
          backendState: 'Starting',
          online: false,
          authKeyConfigured: true,
          authKeyMasked: 'tskey-auth-…abcd',
        ),
      ),
    ));
    expect(find.text('正在登录'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Starting'), findsOneWidget);
  });
}
