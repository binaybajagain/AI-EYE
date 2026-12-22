import 'package:flutter/services.dart';

class LiveGuardStatus {
  final bool isRunning;
  final String statusText;
  final int? lastScore;
  final String? lastVerdict;

  const LiveGuardStatus({
    this.isRunning = false,
    this.statusText = 'Off — tap Start to scan when scrolling stops',
    this.lastScore,
    this.lastVerdict,
  });

  factory LiveGuardStatus.fromMap(Map<dynamic, dynamic> map) => LiveGuardStatus(
        isRunning: map['isRunning'] == true,
        statusText: (map['statusText'] ?? 'Off').toString(),
        lastScore: map['lastScore'] is num ? (map['lastScore'] as num).toInt() : null,
        lastVerdict: map['lastVerdict']?.toString(),
      );
}

class LiveGuardChannel {
  static const _method = MethodChannel('com.aieye/live_guard');
  static const _events = EventChannel('com.aieye/live_guard_events');

  Stream<LiveGuardStatus> get statusStream => _events
      .receiveBroadcastStream()
      .where((event) => event is Map)
      .map((event) => LiveGuardStatus.fromMap(event as Map));

  Future<bool> start(String apiKey) async {
    final ok = await _method.invokeMethod<bool>('start', {'apiKey': apiKey});
    return ok == true;
  }

  Future<void> stop() async {
    await _method.invokeMethod<void>('stop');
  }

  Future<LiveGuardStatus> getStatus() async {
    final res = await _method.invokeMethod<Map<dynamic, dynamic>>('getStatus');
    return res == null ? const LiveGuardStatus() : LiveGuardStatus.fromMap(res);
  }
}
