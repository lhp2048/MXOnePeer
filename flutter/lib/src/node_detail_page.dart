import 'dart:async';

import 'package:flutter/material.dart';

import 'browse_history.dart';
import 'direct_probe.dart';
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
  final Future<String> Function(int port, String path, List<String> localIPs)? openBrowser;
  final List<BrowseTarget> history;
  final Future<void> Function(BrowseTarget target)? onRemember;
  final Future<void> Function(BrowseTarget target)? onRemove;

  @override
  State<NodeDetailPage> createState() => _NodeDetailPageState();
}

class _NodeDetailPageState extends State<NodeDetailPage> {
  final TextEditingController _address = TextEditingController();
  NodeStatus? _status;
  bool _failed = false;
  bool _sending = false;
  UpgradePick? _pick;
  String? _message;
  String _browserError = '';
  BrowseTarget? _deleting;
  bool _direct = false;
  String _directIP = '';

  @override
  void dispose() {
    _address.dispose();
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
        _direct = false;
        _directIP = '';
      });
      unawaited(_probeDirect(status.localIPs));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _direct = false;
        _directIP = '';
      });
    }
  }

  Future<void> _probeDirect(List<String> localIPs) async {
    final hit = await probeDirect(localIPs);
    if (!mounted) return;
    setState(() {
      _direct = hit != null;
      _directIP = hit ?? '';
    });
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
    final parsed = parseBrowseAddress(_address.text);
    if (parsed == null) {
      setState(() => _browserError = '端口不正确');
      return;
    }
    final port = parsed.port;
    final path = parsed.path;
    setState(() {
      _browserError = '';
      _deleting = null;
    });
    try {
      final title = await opener(port, path, _status?.localIPs ?? const []);
      if (!mounted) {
        return;
      }
      await widget.onRemember?.call(BrowseTarget(port, path, title: title));
    } catch (error) {
      if (!mounted) {
        return;
      }
      final message = '$error';
      if (message.contains('打不开这个端口')) {
        await widget.onRemember?.call(BrowseTarget(port, path, failed: true));
      }
      if (!mounted) {
        return;
      }
      setState(() => _browserError = message);
    }
  }

  Future<void> _openSaved(BrowseTarget target) async {
    _address.text = browseAddressLabel(target);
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
              for (var i = 0; i < status.localIPs.length; i++)
                _row(i == 0 ? '局域网' : '', status.localIPs[i]),
              if (_direct)
                _row('直通', _directIP.isEmpty ? '可直通' : '可直通 ($_directIP)'),
            ],
            TextButton(onPressed: _load, child: const Text('刷新')),
          ]),
          if (canUpgrade) ...[
            const SizedBox(height: 16),
            _group('更换程序', [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.upload_file,
                        size: 18,
                        color: _pick == null ? const Color(0xFF8E8E93) : const Color(0xFF007AFF),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _pick?.name ?? '选择要上传的程序',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _pick == null ? const Color(0xFF8E8E93) : const Color(0xFF1C1C1E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(onPressed: _pickFile, child: const Text('选择文件')),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _pick == null || _sending ? null : _send,
                    child: Text(_sending ? '发送中' : '发送'),
                  ),
                ],
              ),
              if (_message != null) ...[
                const SizedBox(height: 8),
                Text(
                  _message!,
                  style: TextStyle(
                    color: _message == '节点正在重启' ? const Color(0xFF34C759) : const Color(0xFFFF3B30),
                  ),
                ),
              ],
            ]),
          ],
          if (widget.openBrowser != null) ...[
            const SizedBox(height: 16),
            _group('打开网页', [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _address,
                      textInputAction: TextInputAction.go,
                      onSubmitted: (_) => _openBrowser(),
                      decoration: InputDecoration(
                        hintText: '端口/路径',
                        filled: true,
                        fillColor: Colors.white,
                        prefixIcon: const Icon(Icons.language, size: 18),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _openBrowser, child: const Text('打开')),
                ],
              ),
              if (_browserError.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_browserError),
              ],
              if (widget.history.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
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
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: target.failed ? const Color(0xFFFFF1F0) : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: target.failed ? const Color(0xFFFF3B30) : const Color(0xFFE5E5EA),
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    target.failed ? Icons.error_outline : Icons.language,
                                    size: 16,
                                    color: target.failed ? const Color(0xFFFF3B30) : const Color(0xFF8E8E93),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          !target.failed && target.title.isNotEmpty
                                              ? target.title
                                              : browseAddressLabel(target),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (!target.failed && target.title.isNotEmpty)
                                          Text(
                                            browseAddressLabel(target),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12),
                                          ),
                                        if (target.failed)
                                          const Text(
                                            '打不开',
                                            style: TextStyle(color: Color(0xFFFF3B30), fontSize: 12),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (_deleting == target)
                                    TextButton(
                                      onPressed: () => widget.onRemove?.call(target),
                                      child: const Text('删除'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ]),
          ],
        ],
        ),
      ),
    );
  }
}
