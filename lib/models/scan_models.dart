import 'dart:convert';

enum ScanContentType { text, image, video }

extension ScanContentTypeX on ScanContentType {
  String get label => switch (this) {
        ScanContentType.text => 'Text',
        ScanContentType.image => 'Image',
        ScanContentType.video => 'Video',
      };
}

class SignalMetric {
  final String name;
  final int score;
  final String detail;

  const SignalMetric({
    required this.name,
    required this.score,
    required this.detail,
  });

  factory SignalMetric.fromJson(Map<String, dynamic> json) => SignalMetric(
        name: (json['name'] ?? 'Signal').toString(),
        score: (json['score'] is num ? (json['score'] as num).round() : 50)
            .clamp(0, 100),
        detail: (json['detail'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'score': score,
        'detail': detail,
      };
}

class SentenceEvidence {
  final String text;
  final int aiScore;
  final String reason;

  const SentenceEvidence({
    required this.text,
    required this.aiScore,
    required this.reason,
  });

  factory SentenceEvidence.fromJson(Map<String, dynamic> json) =>
      SentenceEvidence(
        text: (json['text'] ?? '').toString(),
        aiScore:
            (json['aiScore'] is num ? (json['aiScore'] as num).round() : 50)
                .clamp(0, 100),
        reason: (json['reason'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'text': text,
        'aiScore': aiScore,
        'reason': reason,
      };
}

class ScanResult {
  final String id;
  final String title;
  final ScanContentType contentType;
  final int aiScore;
  final String verdict;
  final String confidence;
  final String summary;
  final List<String> findings;
  final List<SignalMetric> signals;
  final List<SentenceEvidence> sentenceEvidence;
  final int timestampMs;

  const ScanResult({
    required this.id,
    required this.title,
    required this.contentType,
    required this.aiScore,
    required this.verdict,
    required this.confidence,
    required this.summary,
    required this.findings,
    required this.signals,
    required this.sentenceEvidence,
    required this.timestampMs,
  });

  int get humanScore => (100 - aiScore).clamp(0, 100);

  String get verdictLabel => switch (verdict) {
        'LIKELY_HUMAN' => 'Likely Human',
        'MIXED_EDITED' => 'Mixed / AI-Edited',
        'LIKELY_AI' => 'Likely AI-Generated',
        _ => 'Inconclusive',
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'contentType': contentType.name,
        'aiScore': aiScore,
        'verdict': verdict,
        'confidence': confidence,
        'summary': summary,
        'findings': findings,
        'signals': signals.map((e) => e.toJson()).toList(),
        'sentenceEvidence': sentenceEvidence.map((e) => e.toJson()).toList(),
        'timestampMs': timestampMs,
      };

  factory ScanResult.fromJson(Map<String, dynamic> json) => ScanResult(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? 'Scan').toString(),
        contentType: ScanContentType.values.firstWhere(
          (e) => e.name == json['contentType'],
          orElse: () => ScanContentType.text,
        ),
        aiScore:
            (json['aiScore'] is num ? (json['aiScore'] as num).round() : 50)
                .clamp(0, 100),
        verdict: (json['verdict'] ?? 'INCONCLUSIVE').toString(),
        confidence: (json['confidence'] ?? 'MODERATE').toString(),
        summary: (json['summary'] ?? '').toString(),
        findings: (json['findings'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        signals: (json['signals'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SignalMetric.fromJson)
            .toList(),
        sentenceEvidence: (json['sentenceEvidence'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SentenceEvidence.fromJson)
            .toList(),
        timestampMs: json['timestampMs'] is num
            ? (json['timestampMs'] as num).round()
            : DateTime.now().millisecondsSinceEpoch,
      );

  static String encodeList(List<ScanResult> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());

  static List<ScanResult> decodeList(String raw) {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(ScanResult.fromJson)
        .toList();
  }
}
