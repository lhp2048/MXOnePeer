import 'package:flutter/material.dart';

import 'session.dart';

bool sessionConnecting(ClientSession session, String error) {
  if (session.online || error.isNotEmpty) {
    return false;
  }
  if (session.authKeyConfigured) {
    return true;
  }
  final state = session.backendState;
  if (state == 'Starting' || state == 'Running') {
    return true;
  }
  if (state.isNotEmpty && state != 'NeedsLogin' && session.loginUrl.isEmpty) {
    return true;
  }
  return false;
}

class ConnectingPage extends StatelessWidget {
  const ConnectingPage({super.key, required this.session});

  final ClientSession session;

  @override
  Widget build(BuildContext context) {
    final detail = session.backendState.isNotEmpty ? session.backendState : '连接中';
    return Scaffold(
      backgroundColor: const Color(0xFFE8E8ED),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'MXOnePeer',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 20),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  const Text('正在登录'),
                  const SizedBox(height: 8),
                  Text(
                    detail,
                    style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 13),
                  ),
                  if (session.authKeyMasked.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      session.authKeyMasked,
                      style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
