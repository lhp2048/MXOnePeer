import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.systemBrowser,
    required this.onChanged,
    this.preferDirect = true,
    this.onPreferDirect,
    this.onLogout,
    this.authKeyConfigured = false,
    this.authKeyMasked = '',
    this.version = '',
  });

  final bool systemBrowser;
  final ValueChanged<bool> onChanged;
  final bool preferDirect;
  final ValueChanged<bool>? onPreferDirect;
  final Future<void> Function()? onLogout;
  final bool authKeyConfigured;
  final String authKeyMasked;
  final String version;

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
              child: Text('登录', style: TextStyle(color: Color(0xFF8E8E93))),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      authKeyConfigured ? 'Auth Key' : 'Tailscale 账号',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      authKeyConfigured
                          ? (authKeyMasked.isNotEmpty
                              ? authKeyMasked
                              : '已用 auth key 登录')
                          : '已用 Tailscale 账号登录',
                      style: const TextStyle(
                        color: Color(0xFF8E8E93),
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFFF3B30),
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: () {
                          onLogout!();
                        },
                        child: const Text('登出'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (version.isNotEmpty) ...[
            const SizedBox(height: 24),
            const Padding(
              padding: EdgeInsets.only(left: 12, bottom: 6),
              child: Text('关于', style: TextStyle(color: Color(0xFF8E8E93))),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(
                '版本 $version',
                style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 13),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
