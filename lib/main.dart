import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'services/gemini_tutor_service.dart';

void main() {
  runApp(const SpeakBridgeApp());
}

class SpeakBridgeApp extends StatelessWidget {
  const SpeakBridgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SpeakBridge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF0F766E),
        useMaterial3: true,
      ),
      home: const TutorHomeScreen(),
    );
  }
}

class TutorHomeScreen extends StatefulWidget {
  const TutorHomeScreen({super.key});

  @override
  State<TutorHomeScreen> createState() => _TutorHomeScreenState();
}

class _TutorHomeScreenState extends State<TutorHomeScreen> {
  final _tutorService = GeminiTutorService(
    const String.fromEnvironment('GEMINI_API_KEY', defaultValue: 'YOUR_GEMINI_API_KEY'),
  );
  final _audioRecorder = AudioRecorder();
  final _tts = FlutterTts();
  final _stt = SpeechToText();

  bool _isRecording = false;
  bool _isLoading = false;
  bool _isShadowing = false;
  int _selectedTone = 0; // 0: Casual, 1: Workplace, 2: Polite
  LessonCard? _currentCard;
  String _shadowSpoken = '';
  int? _shadowScore;

  @override
  void initState() {
    super.initState();
    _initAudio();
  }

  Future<void> _initAudio() async {
    await _tts.setLanguage('en-IN');
    await _stt.initialize();
  }

  Future<void> _startRecording() async {
    if (await _audioRecorder.hasPermission()) {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/thought_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(const RecordConfig(), path: path);
      setState(() {
        _isRecording = true;
        _shadowSpoken = '';
        _shadowScore = null;
      });
    }
  }

  Future<void> _stopAndTranslate() async {
    final path = await _audioRecorder.stop();
    setState(() {
      _isRecording = false;
      _isLoading = true;
    });

    if (path != null) {
      try {
        final card = await _tutorService.analyzeAudio(File(path));
        setState(() => _currentCard = card);
        await _speakEnglish(_activeEnglishText, rate: 0.5);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Error: $e')),
          );
        }
      }
    }
    setState(() => _isLoading = false);
  }

  String get _activeEnglishText {
    if (_currentCard == null) return '';
    if (_selectedTone == 1) return _currentCard!.workplaceEnglish;
    if (_selectedTone == 2) return _currentCard!.politeEnglish;
    return _currentCard!.casualEnglish;
  }

  Future<void> _speakEnglish(String text, {double rate = 0.5}) async {
    await _tts.setSpeechRate(rate);
    await _tts.speak(text);
  }

  Future<void> _startShadowPractice() async {
    if (!_stt.isAvailable) return;
    setState(() {
      _isShadowing = true;
      _shadowSpoken = 'Listening... repeat the English sentence';
      _shadowScore = null;
    });

    await _stt.listen(
      localeId: 'en_IN',
      onResult: (result) {
        setState(() {
          _shadowSpoken = result.recognizedWords;
          if (result.finalResult) {
            _isShadowing = false;
            _shadowScore = _calculateAccuracy(_activeEnglishText, result.recognizedWords);
          }
        });
      },
    );
  }

  int _calculateAccuracy(String target, String spoken) {
    final cleanTarget = target.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').split(' ');
    final cleanSpoken = spoken.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').split(' ');
    if (cleanTarget.isEmpty) return 0;
    int matches = 0;
    for (final word in cleanTarget) {
      if (cleanSpoken.contains(word)) matches++;
    }
    return ((matches / cleanTarget.length) * 100).round();
  }

  @override
  void dispose() {
    _audioRecorder.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SpeakBridge'),
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _currentCard == null
                      ? const Center(
                          child: Text(
                            'Hold the mic button below and speak in any language.\nI will translate it and help you practice!',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 16, color: Colors.black54),
                          ),
                        )
                      : _buildLessonView(),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopAndTranslate(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 84,
                width: 84,
                decoration: BoxDecoration(
                  color: _isRecording ? Colors.red : const Color(0xFF0F766E),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: (_isRecording ? Colors.red : const Color(0xFF0F766E))
                          .withValues(alpha: 0.35),
                      blurRadius: _isRecording ? 24 : 10,
                      spreadRadius: _isRecording ? 6 : 1,
                    )
                  ],
                ),
                child: Icon(
                  _isRecording ? Icons.mic : Icons.mic_none,
                  color: Colors.white,
                  size: 38,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _isRecording ? 'Release to translate...' : 'Hold to Speak (Any Language)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildLessonView() {
    final card = _currentCard!;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Chip(label: Text('Detected: ${card.detectedLanguage}')),
                  const SizedBox(height: 6),
                  Text(
                    card.originalTranscript,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Casual')),
              ButtonSegment(value: 1, label: Text('Office')),
              ButtonSegment(value: 2, label: Text('Polite')),
            ],
            selected: {_selectedTone},
            onSelectionChanged: (set) {
              setState(() {
                _selectedTone = set.first;
                _shadowScore = null;
              });
              _speakEnglish(_activeEnglishText);
            },
          ),
          const SizedBox(height: 12),
          Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _activeEnglishText,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Word order: ${card.reverseLiteral}',
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: () => _speakEnglish(_activeEnglishText, rate: 0.5),
                        icon: const Icon(Icons.volume_up),
                        label: const Text('Listen'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => _speakEnglish(_activeEnglishText, rate: 0.32),
                        icon: const Icon(Icons.slow_motion_video),
                        label: const Text('Slow'),
                      ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: _isShadowing ? null : _startShadowPractice,
                        icon: const Icon(Icons.record_voice_over),
                        label: const Text('Repeat'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_shadowSpoken.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card(
              color: _shadowScore != null && _shadowScore! >= 80
                  ? Colors.green.shade50
                  : Colors.amber.shade50,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('You said: "$_shadowSpoken"'),
                    if (_shadowScore != null)
                      Text(
                        'Match Score: $_shadowScore%',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            color: Colors.indigo.shade50,
            child: ListTile(
              leading: const Icon(Icons.lightbulb_outline, color: Colors.indigo),
              title: const Text('Quick Tip', style: TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(card.grammarTipNative),
            ),
          ),
        ],
      ),
    );
  }
}
