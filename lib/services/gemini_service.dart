import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/scan_models.dart';

class GeminiService {
  static const _model = 'gemini-2.5-flash';

  static const _systemPrompt = '''
You are AI EYE, a rigorous, calibrated digital media forensic analyst distinguishing human-created content from AI-generated or AI-edited content across text, images, and videos.
Return ONLY valid JSON matching this schema:
{
  "aiScore": 0..100 integer,
  "verdict": "LIKELY_HUMAN" | "MIXED_EDITED" | "LIKELY_AI" | "INCONCLUSIVE",
  "confidence": "LOW" | "MODERATE" | "HIGH",
  "summary": "Clear 1-2 sentence forensic conclusion",
  "findings": ["3 to 5 concise observations"],
  "signals": [
    {"name": "string", "score": 0..100 integer, "detail": "brief evidence"}
  ],
  "sentenceEvidence": [
    {"text": "verbatim sentence", "aiScore": 0..100 integer, "reason": "short reason"}
  ]
}
Calibration rules:
- If text is under 25 words or visual media is too blurry/ambiguous, lean toward INCONCLUSIVE with LOW confidence.
- Do not falsely penalize concise non-native English or multilingual phrasing as AI.
- Include exactly 4 signals. Leave sentenceEvidence empty for image/video scans.
''';

  Future<ScanResult> analyzeText({
    required String apiKey,
    required String text,
    required String depth,
  }) async {
    final trimmed = text.trim();
    final wordCount =
        trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final body = {
      'systemInstruction': {
        'parts': [
          {'text': _systemPrompt}
        ]
      },
      'contents': [
        {
          'parts': [
            {
              'text':
                  'Analyze this text for AI-generated vs human authorship.\n'
                  'Depth: $depth | Word count: $wordCount\n\n$trimmed'
            }
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      }
    };

    final parsed = await _callGemini(apiKey, body);
    return _toResult(
      parsed: parsed,
      title: trimmed.length <= 42 ? trimmed : '${trimmed.substring(0, 40)}…',
      type: ScanContentType.text,
    );
  }

  Future<ScanResult> analyzeMedia({
    required String apiKey,
    required File file,
    required ScanContentType type,
    required String depth,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > 18 * 1024 * 1024) {
      throw Exception('File is too large (>18 MB). Pick a shorter clip or photo.');
    }

    final ext = file.path.toLowerCase();
    final mime = switch (type) {
      ScanContentType.image => ext.endsWith('.png')
          ? 'image/png'
          : ext.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg',
      ScanContentType.video => ext.endsWith('.mov')
          ? 'video/quicktime'
          : ext.endsWith('.webm')
              ? 'video/webm'
              : 'video/mp4',
      ScanContentType.text => 'text/plain',
    };

    final b64 = base64Encode(bytes);
    final instruction = type == ScanContentType.image
        ? 'Forensically inspect this image for AI-generation or editing artifacts (hands, eyes, teeth, text, reflections, shadows, skin texture, background warping). Depth: $depth.'
        : 'Forensically inspect this video clip for AI generation or deepfake artifacts (identity drift, flickering textures, warping hands/faces, physics, synthetic lighting). Depth: $depth.';

    final body = {
      'systemInstruction': {
        'parts': [
          {'text': _systemPrompt}
        ]
      },
      'contents': [
        {
          'parts': [
            {
              'inlineData': {
                'mimeType': mime,
                'data': b64,
              }
            },
            {'text': instruction}
          ]
        }
      ],
      'generationConfig': {
        'responseMimeType': 'application/json',
        'temperature': 0.2,
      }
    };

    final parsed = await _callGemini(apiKey, body);
    final name = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : '${type.label} Scan';
    return _toResult(parsed: parsed, title: name, type: type);
  }

  Future<Map<String, dynamic>> _callGemini(
    String apiKey,
    Map<String, dynamic> body,
  ) async {
    if (apiKey.trim().isEmpty) {
      throw Exception('Missing Gemini API key. Tap the Key icon to add it.');
    }
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$_model:generateContent?key=${apiKey.trim()}',
    );
    final response = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 45));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Gemini error (${response.statusCode}): ${response.body}');
    }

    final root = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = root['candidates'] as List<dynamic>? ?? [];
    if (candidates.isEmpty) {
      throw Exception('No response returned from Gemini.');
    }
    final text = candidates.first['content']['parts'].first['text'] as String;
    return jsonDecode(text) as Map<String, dynamic>;
  }

  ScanResult _toResult({
    required Map<String, dynamic> parsed,
    required String title,
    required ScanContentType type,
  }) {
    final score =
        (parsed['aiScore'] is num ? (parsed['aiScore'] as num).round() : 50)
            .clamp(0, 100);
    final verdict = (parsed['verdict'] ?? 'INCONCLUSIVE').toString();
    final confidence = (parsed['confidence'] ?? 'MODERATE').toString();
    final summary = (parsed['summary'] ?? 'Analysis complete.').toString();
    final findings = (parsed['findings'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final signals = (parsed['signals'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(SignalMetric.fromJson)
        .toList();
    final evidence = type == ScanContentType.text
        ? (parsed['sentenceEvidence'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SentenceEvidence.fromJson)
            .toList()
        : <SentenceEvidence>[];

    return ScanResult(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title,
      contentType: type,
      aiScore: score,
      verdict: verdict,
      confidence: confidence,
      summary: summary,
      findings: findings,
      signals: signals,
      sentenceEvidence: evidence,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
  }
}
