import 'dart:async';

import 'package:flutter/material.dart';

import 'maintenance.dart';
import 'node_detail_page.dart';
import 'service.dart';
import 'service_progress_page.dart';

class ServicePage extends StatefulWidget {
  const ServicePage({
    super.key,
    required this.nodeKey,
    required this.hub,
    required this.load,
    required this.watchApply,
    required this.watchUninstall,
    required this.act,
    this.pick,
  });

  final String nodeKey;
  final MaintenanceHub hub;
  final Future<List<InstalledService>> Function() load;
  final Stream<MaintenanceEvent> Function(String action, String filename, List<int> bytes)
      watchApply;
  final Stream<MaintenanceEvent> Function(String id) watchUninstall;
  final Future<String> Function(String id, String action) act;
  final Future<UpgradePick?> Function()? pick;

  @override
  State<ServicePage> createState() => _ServicePageState();
}

class _ServicePageState extends State<ServicePage> {
  List<InstalledService> _services = const [];
  String? _selected;
  String _output = '';
  String _error = '';
  bool _busy = false;
  MaintenanceJob? _seen;

  @override
  void initState() {
    super.initState();
    widget.hub.addListener(_onHub);
    unawaited(_reload());
  }

  @override
  void dispose() {
    widget.hub.removeListener(_onHub);
    super.dispose();
  }

  InstalledService? get _current {
    for (final service in _services) {
      if (service.productId == _selected) {
        return service;
      }
    }
    return null;
  }

  void _onHub() {
    final job = widget.hub.latest(widget.nodeKey);
    if (job != null && !job.running && !identical(job, _seen)) {
      _seen = job;
      unawaited(_reload());
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _reload() async {
    try {
      final services = await widget.load();
      if (!mounted) return;
      setState(() {
        _services = services;
        _error = '';
        if (_current == null) {
          _selected = services.isEmpty ? null : services.first.productId;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  void _open(MaintenanceJob job) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (context) => ServiceProgressPage(job: job)),
    );
  }

  Future<void> _apply(String action) async {
    final existing = widget.hub.running(widget.nodeKey);
    if (existing != null) {
      _open(existing);
      return;
    }
    final pick = widget.pick;
    if (pick == null) {
      return;
    }
    final file = await pick();
    if (!mounted || file == null) {
      return;
    }
    final title = action == 'upgrade' ? '更新' : '安装';
    final job = widget.hub.start(
      widget.nodeKey,
      title,
      file.name,
      widget.watchApply(action, file.name, file.bytes),
    );
    if (!mounted) return;
    _open(job);
  }

  Future<void> _uninstall() async {
    final existing = widget.hub.running(widget.nodeKey);
    if (existing != null) {
      _open(existing);
      return;
    }
    final current = _current;
    if (current == null) {
      return;
    }
    final name = current.title.isEmpty ? current.productId : current.title;
    final job = widget.hub.start(
      widget.nodeKey,
      '卸载',
      name,
      widget.watchUninstall(current.productId),
    );
    if (!mounted) return;
    _open(job);
  }

  Future<void> _act(String action) async {
    final current = _current;
    if (current == null || _busy || widget.hub.running(widget.nodeKey) != null) {
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
      _output = '';
    });
    try {
      final output = await widget.act(current.productId, action);
      if (!mounted) return;
      setState(() => _output = output);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final running = widget.hub.running(widget.nodeKey);
    return Scaffold(
      backgroundColor: _page,
      appBar: AppBar(title: const Text('维护')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Row(
            children: [
              FilledButton(
                onPressed: () => unawaited(_apply('install')),
                child: const Text('安装'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => unawaited(_apply('upgrade')),
                child: const Text('更新'),
              ),
            ],
          ),
          if (running != null) ...[
            const SizedBox(height: 12),
            _panel(
              onTap: () => _open(running),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(running.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          '${running.detail} ${running.stage}',
                          style: const TextStyle(color: _muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text('查看进度', style: TextStyle(color: _accent, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          const Text('已安装', style: TextStyle(color: _muted, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          if (_services.isEmpty)
            _panel(child: const Text('还没有服务', style: TextStyle(color: _muted)))
          else
            for (final service in _services) ...[
              _ServiceCard(
                service: service,
                selected: service.productId == _selected,
                enabled: running == null && !_busy,
                onTap: () => setState(() {
                  _selected = service.productId;
                  _output = '';
                }),
                onAction: _act,
                onUninstall: _uninstall,
              ),
              const SizedBox(height: 8),
            ],
          if (_output.isNotEmpty) ...[
            const SizedBox(height: 8),
            _panel(child: SelectableText(_output)),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(_error, style: const TextStyle(color: Color(0xFFFF3B30))),
          ],
        ],
      ),
    );
  }
}

const _page = Color(0xFFF2F2F7);
const _muted = Color(0xFF8E8E93);
const _line = Color(0xFFE5E5EA);
const _accent = Color(0xFF007AFF);

Widget _panel({required Widget child, VoidCallback? onTap}) {
  return Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _line),
        ),
        child: child,
      ),
    ),
  );
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({
    required this.service,
    required this.selected,
    required this.enabled,
    required this.onTap,
    required this.onAction,
    required this.onUninstall,
  });

  final InstalledService service;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final Future<void> Function(String action) onAction;
  final Future<void> Function() onUninstall;

  @override
  Widget build(BuildContext context) {
    final title = service.title.isEmpty ? service.productId : service.title;
    final version = service.version.isEmpty ? '未记录版本' : service.version;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? _accent : _line, width: selected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _mark(title),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.2),
                        ),
                        if (service.subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            service.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _muted, fontSize: 13),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _chip(version),
                ],
              ),
              if (selected) ...[
                const SizedBox(height: 12),
                if (service.installDir.isNotEmpty) Text(service.installDir, style: const TextStyle(color: _muted, fontSize: 13)),
                if (service.port > 0) Text('端口 ${service.port}', style: const TextStyle(color: _muted, fontSize: 13)),
                if (service.healthPath.isNotEmpty)
                  Text(service.healthPath, style: const TextStyle(color: _muted, fontSize: 13)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final item in const [
                      ('运行', 'start'),
                      ('停止', 'stop'),
                      ('重启', 'restart'),
                      ('状态', 'status'),
                    ])
                      OutlinedButton(
                        onPressed: enabled ? () => unawaited(onAction(item.$2)) : null,
                        child: Text(item.$1),
                      ),
                    OutlinedButton(
                      onPressed: () => unawaited(onUninstall()),
                      child: const Text('卸载'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _mark(String title) {
    final letter = title.isEmpty ? '服' : String.fromCharCode(title.runes.first).toUpperCase();
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFE8F1FF) : _page,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(letter, style: const TextStyle(color: _accent, fontWeight: FontWeight.w600)),
    );
  }

  Widget _chip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: _page, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: const TextStyle(color: _muted, fontSize: 12, fontWeight: FontWeight.w500)),
    );
  }
}
