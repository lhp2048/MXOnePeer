import 'package:flutter/material.dart';

import 'browse_history.dart';
import 'node.dart';
import 'upgrade_name.dart';

class UpgradePick {
  const UpgradePick(this.name, this.bytes);

  final String name;
  final List<int> bytes;
}

class NodeDetailPage extends StatefulWidget {
  const NodeDetailPage({
    super.key,
    required this.ip,
    required this.loader,
    this.pickUpgrade,
    this.sendUpgrade,
    this.openBrowser,
    this.history = const [],
    this.onRemember,
    this.onRemove,
  });

  final String ip;
  final Future<NodeStatus> Function(String ip) loader;
  final Future<UpgradePick?> Function()? pickUpgrade;
  final Future<void> Function(String runtime, String filename, List<int> bytes)?
      sendUpgrade;
  final Future<void> Function(int port, String path)? openBrowser;
  final List<BrowseTarget> history;
  final Future<void> Function(BrowseTarget target)? onRemember;
  final Future<void> Function(BrowseTarget target)? onRemove;

  @override
  State<NodeDetailPage> createState() => _NodeDetailPageState();
}

class _NodeDetailPageState extends State<NodeDetailPage> {
  final TextEditingController _port = TextEditingController();
  final TextEditingController _path = TextEditingController();
  NodeStatus? _status;
  bool _failed = false;
  bool _sending = false;
  UpgradePick? _pick;
  String? _message;
  String _browserError = '';
  BrowseTarget? _deleting;

  @override
  void dispose() {
    _port.dispose();
    _path.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await widget.loader(widget.ip);
      if (!mounted) return;
      setState(() {
        _status = status;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
      });
    }
  }

  Future<void> _pickFile() async {
    final pickUpgrade = widget.pickUpgrade;
    if (pickUpgrade == null) {
      return;
    }
    final pick = await pickUpgrade();
    if (!mounted || pick == null) {
      return;
    }
    if (!upgradeFilenameOk(_status!.runtime, pick.name)) {
      setState(() {
        _message = '文件名不正确';
      });
      return;
    }
    setState(() {
      _pick = pick;
      _message = null;
    });
  }

  Future<void> _send() async {
    final pick = _pick;
    final status = _status;
    final sendUpgrade = widget.sendUpgrade;
    if (pick == null || status == null || sendUpgrade == null || _sending) {
      return;
    }
    setState(() {
      _sending = true;
    });
    try {
      await sendUpgrade(status.runtime, pick.name, pick.bytes);
      if (!mounted) return;
      setState(() {
        _message = '节点正在重启';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _message = '$error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
        });
      }
    }
  }

  Future<void> _openBrowser() async {
    final opener = widget.openBrowser;
    if (opener == null) {
      return;
    }
    final port = int.tryParse(_port.text.trim());
    if (port == null) {
      setState(() => _browserError = '端口不正确');
      return;
    }
    final path = _path.text.trim();
    setState(() {
      _browserError = '';
      _deleting = null;
    });
    try {
      await opener(port, path);
      if (!mounted) {
        return;
      }
      await widget.onRemember?.call(BrowseTarget(port, path));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _browserError = '$error');
    }
  }

  Future<void> _openSaved(BrowseTarget target) async {
    _port.text = '${target.port}';
    _path.text = target.path;
    await _openBrowser();
  }

  Widget _group(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 12, bottom: 6),
          child: Text(title, style: const TextStyle(color: Color(0xFF8E8E93))),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 72, child: Text(label)),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final canUpgrade = status != null &&
        !_failed &&
        canUpgradeRuntime(status.runtime) &&
        widget.pickUpgrade != null &&
        widget.sendUpgrade != null;
    return Scaffold(
      backgroundColor: Colors.white,
      body: GestureDetector(
        onTap: () => setState(() => _deleting = null),
        child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          _group('状态', [
            if (_failed) const Text('读不到状态'),
            if (!_failed && status != null) ...[
              _row('主机名', status.hostname),
              _row('域名', status.dnsName),
              for (var i = 0; i < status.tailscaleIPs.length; i++)
                _row(i == 0 ? '地址' : '', status.tailscaleIPs[i]),
              _row('在线', status.online ? '在线' : '离线'),
              _row('连接状态', status.backendState),
              if (status.runtime.isNotEmpty) _row('运行时', status.runtime),
            ],
            TextButton(onPressed: _load, child: const Text('刷新')),
          ]),
          if (canUpgrade) ...[
            const SizedBox(height: 16),
            _group('更换程序', [
              FilledButton(onPressed: _pickFile, child: const Text('选择文件')),
              FilledButton(
                onPressed: _pick == null || _sending ? null : _send,
                child: const Text('发送'),
              ),
              if (_pick != null) Text(_pick!.name),
              if (_message != null) Text(_message!),
            ]),
          ],
          if (widget.openBrowser != null) ...[
            const SizedBox(height: 16),
            _group('打开网页', [
              TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '端口'),
              ),
              TextField(
                controller: _path,
                decoration: const InputDecoration(labelText: '路径'),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _openBrowser, child: const Text('打开')),
              if (_browserError.isNotEmpty) Text(_browserError),
              for (final target in widget.history)
                GestureDetector(
                  onLongPress: () => setState(() => _deleting = target),
                  onTap: () {
                    if (_deleting == target) {
                      setState(() => _deleting = null);
                      return;
                    }
                    _openSaved(target);
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Text('${target.port}'),
                        if (shownPath(target.path).isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Text(shownPath(target.path)),
                        ],
                        if (_deleting == target)
                          TextButton(
                            onPressed: () => widget.onRemove?.call(target),
                            child: const Text('删除'),
                          ),
                      ],
                    ),
                  ),
                ),
            ]),
          ],
        ],
        ),
      ),
    );
  }
}
