import 'package:flutter/material.dart';
import '../models/scan_models.dart';

class ResultScreen extends StatelessWidget {
  final ScanResult result;

  const ResultScreen({super.key, required this.result});

  Color _verdictColor(String verdict) => switch (verdict) {
        'LIKELY_HUMAN' => const Color(0xFF0D9488),
        'MIXED_EDITED' => const Color(0xFFD97706),
        'LIKELY_AI' => const Color(0xFFDC2626),
        _ => const Color(0xFF64748B),
      };

  @override
  Widget build(BuildContext context) {
    final accent = _verdictColor(result.verdict);
    return Scaffold(
      appBar: AppBar(
        title: Text('${result.contentType.label} Report'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(
                    '${result.aiScore}% AI',
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                  ),
                  Text(
                    '${result.humanScore}% Human • ${result.verdictLabel}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: result.aiScore / 100,
                      minHeight: 10,
                      color: accent,
                      backgroundColor: accent.withOpacity(0.18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    result.summary,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Chip(label: Text('Confidence: ${result.confidence}')),
                ],
              ),
            ),
          ),
          if (result.signals.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Forensic Signals',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            ...result.signals.map(
              (s) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            s.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text('${s.score}% AI'),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(value: s.score / 100),
                      if (s.detail.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(s.detail,
                            style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (result.findings.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Key Findings',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: result.findings
                      .map((f) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text('• $f'),
                          ))
                      .toList(),
                ),
              ),
            ),
          ],
          if (result.sentenceEvidence.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Sentence Evidence',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: 8),
            ...result.sentenceEvidence.map(
              (e) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(e.text),
                  subtitle: Text(e.reason),
                  trailing: Text(
                    '${e.aiScore}%',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
