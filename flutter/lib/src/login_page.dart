import 'package:flutter/material.dart';

import 'session.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    required this.session,
    required this.error,
    required this.onSubmit,
    required this.onLogin,
  });

  final ClientSession session;
  final String error;
  final Future<void> Function(String key) onSubmit;
  final Future<void> Function() onLogin;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _key = TextEditingController();

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'MXOnePeer',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  const Text('先保存 auth key，或用 Tailscale 账号登录'),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _key,
                    obscureText: true,
                    decoration: const InputDecoration(labelText: 'auth key'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => widget.onSubmit(_key.text),
                    child: const Text('保存 auth key'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: widget.onLogin,
                    child: const Text('用 Tailscale 账号登录'),
                  ),
                  if (widget.session.loginUrl.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    SelectableText(widget.session.loginUrl),
                  ],
                  if (widget.error.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(widget.error),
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
