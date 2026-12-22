import 'package:shared_preferences/shared_preferences.dart';
import '../models/scan_models.dart';

class HistoryService {
  static const _historyKey = 'ai_eye_scan_history_v1';
  static const _apiKeyKey = 'ai_eye_gemini_api_key';

  Future<List<ScanResult>> loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return ScanResult.decodeList(raw);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveScan(ScanResult result) async {
    final existing = await loadHistory();
    final updated = [result, ...existing].take(100).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_historyKey, ScanResult.encodeList(updated));
  }

  Future<void> clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
  }

  Future<String> loadApiKey() async {
    const fromEnv = String.fromEnvironment('GEMINI_API_KEY');
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_apiKeyKey)?.trim() ?? '';
    return saved.isNotEmpty ? saved : fromEnv;
  }

  Future<void> saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiKeyKey, key.trim());
  }
}
