import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/scan_models.dart';
import '../services/gemini_service.dart';
import '../services/history_service.dart';
import '../services/live_guard_channel.dart';
import 'result_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _gemini = GeminiService();
  final _history = HistoryService();
  final _liveGuard = LiveGuardChannel();
  final _picker = ImagePicker();
  final _textController = TextEditingController();

  int _tabIndex = 0;
  ScanContentType _mode = ScanContentType.text;
  String _depth = 'FORENSIC';
  String _apiKey = '';
  File? _selectedFile;
  bool _scanning = false;
  List<ScanResult> _records = [];
  LiveGuardStatus _guardStatus = const LiveGuardStatus();
  StreamSubscription<LiveGuardStatus>? _guardSub;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final key = await _history.loadApiKey();
    final items = await _history.loadHistory();
    final guard = await _liveGuard.getStatus().catchError((_) => const LiveGuardStatus());
    if (!mounted) return;
    setState(() {
      _apiKey = key;
      _records = items;
      _guardStatus = guard;
    });
    _guardSub = _liveGuard.statusStream.listen((status) {
      if (mounted) setState(() => _guardStatus = status);
    });
  }

  @override
  void dispose() {
    _guardSub?.cancel();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _promptApiKey() async {
    final ctrl = TextEditingController(text: _apiKey);
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gemini API Key'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: 'Paste your Gemini API key',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != null) {
      await _history.saveApiKey(saved);
      if (mounted) setState(() => _apiKey = saved);
    }
  }

  Future<void> _pickMedia(ScanContentType type) async {
    final XFile? file = type == ScanContentType.image
        ? await _picker.pickImage(source: ImageSource.gallery, imageQuality: 90)
        : await _picker.pickVideo(source: ImageSource.gallery);
    if (file != null && mounted) {
      setState(() => _selectedFile = File(file.path));
    }
  }

  Future<void> _runScan() async {
    if (_apiKey.trim().isEmpty) {
      await _promptApiKey();
      if (_apiKey.trim().isEmpty) return;
    }

    setState(() => _scanning = true);
    try {
      ScanResult result;
      if (_mode == ScanContentType.text) {
        if (_textController.text.trim().isEmpty) {
          throw Exception('Please enter or paste text first.');
        }
        result = await _gemini.analyzeText(
          apiKey: _apiKey,
          text: _textController.text,
          depth: _depth,
        );
      } else {
        final file = _selectedFile;
        if (file == null) {
          throw Exception('Please choose a ${_mode.label.toLowerCase()} first.');
        }
        result = await _gemini.analyzeMedia(
          apiKey: _apiKey,
          file: file,
          type: _mode,
          depth: _depth,
        );
      }

      await _history.saveScan(result);
      final updated = await _history.loadHistory();
      if (!mounted) return;
      setState(() => _records = updated);
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ResultScreen(result: result)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _toggleLiveGuard() async {
    if (_guardStatus.isRunning) {
      await _liveGuard.stop();
      return;
    }
    if (_apiKey.trim().isEmpty) {
      await _promptApiKey();
      if (_apiKey.trim().isEmpty) return;
    }
    try {
      await _liveGuard.start(_apiKey);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start Live Guard: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI EYE', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: 'Gemini API Key',
            icon: Icon(
              _apiKey.isEmpty ? Icons.key_off_rounded : Icons.key_rounded,
            ),
            onPressed: _promptApiKey,
          ),
        ],
      ),
      body: _tabIndex == 0 ? _buildScanTab() : _buildHistoryTab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.radar_outlined),
            selectedIcon: Icon(Icons.radar_rounded),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history_rounded),
            label: 'History',
          ),
        ],
      ),
    );
  }

  Widget _buildScanTab() {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: _guardStatus.isRunning
              ? scheme.primaryContainer.withOpacity(0.6)
              : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: _guardStatus.isRunning
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.shield_rounded,
                    color: _guardStatus.isRunning
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _guardStatus.isRunning
                            ? 'Live Guard • ON'
                            : 'Live Screen Guard',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        _guardStatus.statusText,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (_guardStatus.lastScore != null) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: (_guardStatus.lastScore! / 100).clamp(0, 1),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _guardStatus.isRunning
                    ? OutlinedButton(
                        onPressed: _toggleLiveGuard,
                        child: const Text('Stop'),
                      )
                    : FilledButton(
                        onPressed: _toggleLiveGuard,
                        child: const Text('Start'),
                      ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        SegmentedButton<ScanContentType>(
          segments: const [
            ButtonSegment(
              value: ScanContentType.text,
              icon: Icon(Icons.text_snippet_outlined),
              label: Text('Text'),
            ),
            ButtonSegment(
              value: ScanContentType.image,
              icon: Icon(Icons.image_outlined),
              label: Text('Photo'),
            ),
            ButtonSegment(
              value: ScanContentType.video,
              icon: Icon(Icons.videocam_outlined),
              label: Text('Video'),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() {
            _mode = s.first;
            _selectedFile = null;
          }),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: ['QUICK', 'FORENSIC', 'STRICT']
              .map((d) => ChoiceChip(
                    label: Text(d),
                    selected: _depth == d,
                    onSelected: (_) => setState(() => _depth = d),
                  ))
              .toList(),
        ),
        const SizedBox(height: 16),
        if (_mode == ScanContentType.text)
          TextField(
            controller: _textController,
            minLines: 6,
            maxLines: 10,
            decoration: InputDecoration(
              hintText: 'Paste or type text to check how much is AI-generated…',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    _mode == ScanContentType.image
                        ? Icons.add_photo_alternate_outlined
                        : Icons.video_library_outlined,
                    size: 48,
                    color: scheme.primary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _selectedFile == null
                        ? 'No ${_mode.label.toLowerCase()} selected'
                        : _selectedFile!.uri.pathSegments.last,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _pickMedia(_mode),
                    icon: const Icon(Icons.upload_file_rounded),
                    label: Text('Choose ${_mode.label}'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: _scanning ? null : _runScan,
            icon: _scanning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded),
            label: Text(_scanning ? 'Analyzing…' : 'Analyze Content'),
          ),
        ),
      ],
    );
  }

  Widget _buildHistoryTab() {
    if (_records.isEmpty) {
      return const Center(
        child: Text('No scans yet. Analyze text, photo, or video to start.'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _records.length,
      itemBuilder: (ctx, i) {
        final r = _records[i];
        return Card(
          child: ListTile(
            title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${r.contentType.label} • ${r.verdictLabel}'),
            trailing: Text(
              '${r.aiScore}% AI',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => ResultScreen(result: r)),
            ),
          ),
        );
      },
    );
  }
}
