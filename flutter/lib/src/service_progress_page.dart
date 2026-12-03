import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'maintenance.dart';

class ServiceProgressPage extends StatefulWidget {
  const ServiceProgressPage({super.key, required this.job});

  final MaintenanceJob job;

  @override
  State<ServiceProgressPage> createState() => _ServiceProgressPageState();
}

class _ServiceProgressPageState extends State<ServiceProgressPage> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.job.addListener(_follow);
  }

  @override
  void dispose() {
    widget.job.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  void _follow() {
    if (mounted) {
      setState(() {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) {
        return;
      }
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.job.text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(title: Text(job.title)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(job.detail),
            const SizedBox(height: 8),
            Row(
              children: [
                if (job.running) ...[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(job.stage),
              ],
            ),
            const SizedBox(height: 16),
            Expanded(
              child: DecoratedBox(
                key: const Key('maintenance-log'),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Scrollbar(
                  controller: _scroll,
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      job.text.isEmpty ? '等待输出' : job.text,
                      style: const TextStyle(fontFamily: 'monospace', height: 1.4),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(onPressed: _copy, child: const Text('复制日志')),
            ),
          ],
        ),
      ),
    );
  }
}
