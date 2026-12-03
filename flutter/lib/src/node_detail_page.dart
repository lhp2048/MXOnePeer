import 'dart:async';

import 'package:flutter/material.dart';

import 'browse_history.dart';
import 'direct_probe.dart';
import 'node.dart';
import 'node_split_page.dart';
import 'maintenance.dart';
import 'service.dart';
import 'service_page.dart';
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
    this.loadServices,
    this.hub,
    this.watchApply,
    this.watchUninstall,
    this.serviceAction,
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
  final Future<List<InstalledService>> Function(String ip, String runtime)? loadServices;
  final MaintenanceHub? hub;
  final Stream<MaintenanceEvent> Function(
    String ip,
    String runtime,
    String action,
    String filename,
    List<int> bytes,
  )? watchApply;
  final Stream<MaintenanceEvent> Function(String ip, String runtime, String id)? watchUninstall;
  final Future<String> Function(String ip, String runtime, String id, String action)?
      serviceAction;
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
  String? _uploadName;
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

  bool get _statusReady => _status != null && !_failed;

  bool get _online => _status?.online ?? false;

  bool get _canUpgrade {
    final status = _status;
    return _statusReady &&
        status != null &&
        canUpgradeRuntime(status.runtime) &&
        widget.pickUpgrade != null &&
        widget.sendUpgrade != null;
  }

  bool get _canMaintain =>
      _canUpgrade &&
      widget.loadServices != null &&
      widget.hub != null &&
      widget.watchApply != null &&
      widget.watchUninstall != null &&
      widget.serviceAction != null;

  bool get _upgradeEnabled => _canUpgrade && _online && !_sending;

  bool get _canOpen =>
      widget.openBrowser != null && _statusReady && _online && !_sending;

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

  void _openMaintain() {
    final load = widget.loadServices;
    final apply = widget.watchApply;
    final uninstall = widget.watchUninstall;
    final act = widget.serviceAction;
    final hub = widget.hub;
    final runtime = _status?.runtime ?? '';
    if (!_upgradeEnabled || load == null || apply == null || uninstall == null || act == null || hub == null) {
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => ServicePage(
          nodeKey: widget.ip,
          hub: hub,
          load: () => load(widget.ip, runtime),
          watchApply: (action, filename, bytes) =>
              apply(widget.ip, runtime, action, filename, bytes),
          watchUninstall: (id) => uninstall(widget.ip, runtime, id),
          act: (id, action) => act(widget.ip, runtime, id, action),
          pick: widget.pickUpgrade,
        ),
      ),
    );
  }

  Future<void> _probeDirect(List<String> localIPs) async {
    final hit = await probeDirect(localIPs);
    if (!mounted) return;
    setState(() {
      _direct = hit != null;
      _directIP = hit ?? '';
    });
  }

  Future<void> _startUpdate() async {
    final pickUpgrade = widget.pickUpgrade;
    final sendUpgrade = widget.sendUpgrade;
    final status = _status;
    if (!_upgradeEnabled ||
        pickUpgrade == null ||
        sendUpgrade == null ||
        status == null) {
      return;
    }
    final pick = await pickUpgrade();
    if (!mounted || pick == null) {
      return;
    }
    if (!upgradeFilenameOk(status.runtime, pick.name)) {
      setState(() {
        _message = '文件名不正确';
        _uploadName = null;
      });
      return;
    }
    setState(() {
      _sending = true;
      _uploadName = pick.name;
      _message = null;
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
    if (opener == null || !_canOpen) {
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

  Widget _uploadBanner() {
    final name = _uploadName ?? '';
    final busy = _sending;
    final message = _message;
    if (!busy && message == null) {
      return const SizedBox.shrink();
    }
    final ok = message == '节点正在重启';
    final color = busy
        ? const Color(0xFF007AFF)
        : ok
            ? const Color(0xFF34C759)
            : const Color(0xFFFF3B30);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFF5F5F7),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) ...[
                const LinearProgressIndicator(minHeight: 3),
                const SizedBox(height: 10),
                Text(
                  name.isEmpty ? '正在上传…' : '正在上传 $name',
                  style: const TextStyle(fontSize: 13),
                ),
              ] else if (message != null) ...[
                Text(message, style: TextStyle(color: color, fontSize: 13)),
                if (name.isNotEmpty && !ok) ...[
                  const SizedBox(height: 4),
                  Text(name, style: const TextStyle(color: Color(0xFF8E8E93), fontSize: 12)),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    return Scaffold(
      backgroundColor: Colors.white,
      body: GestureDetector(
        onTap: () => setState(() => _deleting = null),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  if (stackedLayout(
                    Theme.of(context).platform,
                    MediaQuery.sizeOf(context).width,
                  ))
                    const SizedBox(width: 48)
                  else
                    const SizedBox(width: 8),
                  const Spacer(),
                  PopupMenuButton<String>(
                    tooltip: '菜单',
                    padding: EdgeInsets.zero,
                    onSelected: (value) {
                      if (value == 'refresh') {
                        unawaited(_load());
                      } else if (value == 'update') {
                        unawaited(_startUpdate());
                      } else if (value == 'maintain') {
                        _openMaintain();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem<String>(
                        value: 'refresh',
                        child: Text('刷新'),
                      ),
                      if (_canUpgrade)
                        PopupMenuItem<String>(
                          value: 'update',
                          enabled: _upgradeEnabled,
                          child: const Text('更新'),
                        ),
                      if (_canMaintain)
                        PopupMenuItem<String>(
                          value: 'maintain',
                          enabled: _upgradeEnabled,
                          child: const Text('维护'),
                        ),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.more_horiz),
                    ),
                  ),
                ],
              ),
            ),
            _uploadBanner(),
            Expanded(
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
                      if (nodeKindLabel(self: false, runtime: status.runtime).isNotEmpty)
                        _row('类型', nodeKindLabel(self: false, runtime: status.runtime)),
                      if (status.runtime.isNotEmpty) _row('运行时', status.runtime),
                      if (status.version.isNotEmpty) _row('版本', status.version),
                      for (var i = 0; i < status.localIPs.length; i++)
                        _row(i == 0 ? '局域网' : '', status.localIPs[i]),
                      if (_direct)
                        _row('直通', _directIP.isEmpty ? '可直通' : '可直通 ($_directIP)'),
                    ],
                  ]),
                  if (widget.openBrowser != null) ...[
                    const SizedBox(height: 16),
                    _group('打开网页', [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _address,
                              enabled: _canOpen,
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
                          FilledButton(
                            onPressed: _canOpen ? _openBrowser : null,
                            child: const Text('打开'),
                          ),
                        ],
                      ),
                      if (_browserError.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(_browserError),
                      ],
                      if (widget.history.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Opacity(
                          opacity: _canOpen ? 1 : 0.45,
                          child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final target in widget.history)
                              GestureDetector(
                                onLongPress: _canOpen
                                    ? () => setState(() => _deleting = target)
                                    : null,
                                onTap: !_canOpen
                                    ? null
                                    : () {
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
                                      color: target.failed
                                          ? const Color(0xFFFFF1F0)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: target.failed
                                            ? const Color(0xFFFF3B30)
                                            : const Color(0xFFE5E5EA),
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
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            target.failed
                                                ? Icons.error_outline
                                                : Icons.language,
                                            size: 16,
                                            color: target.failed
                                                ? const Color(0xFFFF3B30)
                                                : const Color(0xFF8E8E93),
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  !target.failed &&
                                                          target.title.isNotEmpty
                                                      ? target.title
                                                      : browseAddressLabel(target),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                                if (!target.failed &&
                                                    target.title.isNotEmpty)
                                                  Text(
                                                    browseAddressLabel(target),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Color(0xFF8E8E93),
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                if (target.failed)
                                                  const Text(
                                                    '打不开',
                                                    style: TextStyle(
                                                      color: Color(0xFFFF3B30),
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          if (_deleting == target)
                                            TextButton(
                                              onPressed: () =>
                                                  widget.onRemove?.call(target),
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
                        ),
                      ],
                    ]),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
