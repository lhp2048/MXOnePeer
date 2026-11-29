import 'package:flutter/material.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.systemBrowser,
    required this.onChanged,
  });

  final bool systemBrowser;
  final ValueChanged<bool> onChanged;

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
        ],
      ),
    );
  }
}
