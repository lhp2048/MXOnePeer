import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

class MaintenanceEvent {
  const MaintenanceEvent({this.stage, this.log, this.error, this.ok = false});

  final String? stage;
  final String? log;
  final String? error;
  final bool ok;

  factory MaintenanceEvent.fromLine(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is String && error.isNotEmpty) {
          return MaintenanceEvent(error: error);
        }
        if (decoded['ok'] == true) {
          return const MaintenanceEvent(ok: true);
        }
        final stage = decoded['stage'];
        final log = decoded['log'];
        return MaintenanceEvent(
          stage: stage is String ? stage : null,
          log: log is String ? log : null,
        );
      }
    } catch (_) {}
    final text = line.trim();
    return MaintenanceEvent(error: text.isEmpty ? '执行失败' : text);
  }
}

class MaintenanceJob extends ChangeNotifier {
  MaintenanceJob({required this.title, required this.detail});

  final String title;
  final String detail;
  String stage = '准备';
  bool running = true;
  bool ok = false;
  final StringBuffer _log = StringBuffer();

  String get text => _log.toString();

  void append(String line) {
    final trimmed = line.trimRight();
    if (trimmed.isEmpty) {
      return;
    }
    _log.writeln(trimmed);
    notifyListeners();
  }

  void showStage(String value) {
    stage = value;
    append(value);
  }

  void complete({required bool success}) {
    if (!running) {
      return;
    }
    running = false;
    ok = success;
    showStage(success ? '完成' : '失败');
  }
}

class MaintenanceHub extends ChangeNotifier {
  final Map<String, MaintenanceJob> _jobs = {};

  MaintenanceJob? running(String key) {
    final job = _jobs[key];
    if (job != null && job.running) {
      return job;
    }
    return null;
  }

  MaintenanceJob? latest(String key) => _jobs[key];

  MaintenanceJob start(
    String key,
    String title,
    String detail,
    Stream<MaintenanceEvent> events,
  ) {
    final current = running(key);
    if (current != null) {
      return current;
    }
    final job = MaintenanceJob(title: title, detail: detail);
    _jobs[key] = job;
    job.addListener(notifyListeners);
    unawaited(_read(job, events));
    notifyListeners();
    return job;
  }

  Future<void> _read(MaintenanceJob job, Stream<MaintenanceEvent> events) async {
    try {
      await for (final event in events) {
        if (event.stage != null && event.stage!.isNotEmpty) {
          job.showStage(event.stage!);
        }
        if (event.log != null && event.log!.isNotEmpty) {
          job.append(event.log!);
        }
        if (event.error != null) {
          job.append(event.error!);
          job.complete(success: false);
          return;
        }
        if (event.ok) {
          job.complete(success: true);
          return;
        }
      }
    } catch (error) {
      job.append('$error');
      job.complete(success: false);
      return;
    }
    if (job.running) {
      job.append('连接中断');
      job.complete(success: false);
    }
  }
}
