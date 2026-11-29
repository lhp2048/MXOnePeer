import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.systemBrowser,
    required this.onChanged,
    this.preferDirect = false,
    this.onPreferDirect,
    this.onLogout,
  });

  final bool systemBrowser;
  final ValueChanged<bool> onChanged;
  final bool preferDirect;
  final ValueChanged<bool>? onPreferDirect;
  final Future<void> Function()? onLogout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            '设置',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 20),
          const Padding(
            padding: EdgeInsets.only(left: 12, bottom: 6),
            child: Text('打开网页', style: TextStyle(color: Color(0xFF8E8E93))),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F7),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('用系统浏览器打开'),
                        SizedBox(height: 4),
                        Text(
                          '打开的仍是本机代理地址。',
                          style: TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: systemBrowser,
                    onChanged: onChanged,
                  ),
                ],
              ),
            ),
          ),
          if (onPreferDirect != null) ...[
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('优先直通网络'),
                          SizedBox(height: 4),
                          Text(
                            '同一局域网内可用时，不绕 Tailscale。',
                            style: TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: preferDirect,
                      onChanged: onPreferDirect,
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (onLogout != null) ...[
            const SizedBox(height: 20),
            const Padding(
              padding: EdgeInsets.only(left: 12, bottom: 6),
              child: Text('账号', style: TextStyle(color: Color(0xFF8E8E93))),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () {
                  onLogout!();
                },
                child: const Text('登出', style: TextStyle(color: Color(0xFFFF3B30))),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
