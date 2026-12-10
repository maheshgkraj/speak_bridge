import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'services/gemini_tutor_service.dart';
import 'services/phrasebook_storage.dart';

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
      home: const MainNavigationShell(),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _tabIndex = 0;
  final _storage = PhrasebookStorage();
  List<LessonCard> _savedCards = [];

  @override
  void initState() {
    super.initState();
    _refreshPhrasebook();
  }

  Future<void> _refreshPhrasebook() async {
    final items = await _storage.loadAll();
    if (mounted) {
      setState(() => _savedCards = items);
    }
  }

  Future<void> _onNewLessonSaved(LessonCard card) async {
    await _storage.saveCard(card);
    await _refreshPhrasebook();
  }

  Future<void> _onDeleteLesson(String id) async {
    await _storage.deleteCard(id);
    await _refreshPhrasebook();
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      TutorHomeScreen(onLessonCreated: _onNewLessonSaved),
      const RoleplayScenariosScreen(),
      PhrasebookScreen(
        cards: _savedCards,
        onDelete: _onDeleteLesson,
      ),
      DailyRecallQuizScreen(cards: _savedCards),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) {
          setState(() => _tabIndex = idx);
          _refreshPhrasebook();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.mic_none),
            selectedIcon: Icon(Icons.mic),
            label: 'Translate',
          ),
          const NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum),
            label: 'Roleplay',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _savedCards.isNotEmpty,
              label: Text('${_savedCards.length}'),
              child: const Icon(Icons.bookmarks_outlined),
            ),
            selectedIcon: const Icon(Icons.bookmarks),
            label: 'Phrasebook',
          ),
          const NavigationDestination(
            icon: Icon(Icons.quiz_outlined),
            selectedIcon: Icon(Icons.quiz),
            label: 'Daily Quiz',
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 1: SPEAK & TRANSLATE TUTOR (WITH CONTEXTUAL "REPLY TO SOMEONE" MODE)
// ============================================================================
class TutorHomeScreen extends StatefulWidget {
  final Future<void> Function(LessonCard) onLessonCreated;
  const TutorHomeScreen({super.key, required this.onLessonCreated});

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
  final _replyContextController = TextEditingController();

  bool _isReplyMode = false;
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
        final contextText = _isReplyMode ? _replyContextController.text : null;
        final card = await _tutorService.analyzeAudio(
          File(path),
          incomingContext: contextText,
        );
        setState(() => _currentCard = card);
        await widget.onLessonCreated(card);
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

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Copied English sentence to clipboard'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _shareText(String text) async {
    await SharePlus.instance.share(ShareParams(text: text));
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
    _replyContextController.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SpeakBridge'),
        centerTitle: true,
        actions: [
          FilterChip(
            label: const Text('Reply Mode'),
            selected: _isReplyMode,
            onSelected: (val) => setState(() => _isReplyMode = val),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (_isReplyMode) ...[
              TextField(
                controller: _replyContextController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'What did they say/message you? (Optional)',
                  hintText: 'Paste WhatsApp message or question you are replying to...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    tooltip: 'Paste from clipboard',
                    icon: const Icon(Icons.paste),
                    onPressed: () async {
                      final data = await Clipboard.getData('text/plain');
                      if (data?.text != null) {
                        setState(() => _replyContextController.text = data!.text!);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _currentCard == null
                      ? Center(
                          child: Text(
                            _isReplyMode
                                ? 'Paste what they asked above, then hold the mic and speak your answer in your native language!'
                                : 'Hold the mic button below and speak in any language.\nIt auto-saves to your Phrasebook so you can practice anytime!',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 16, color: Colors.black54),
                          ),
                        )
                      : _buildLessonView(),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onLongPressStart: (_) => _startRecording(),
              onLongPressEnd: (_) => _stopAndTranslate(),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 78,
                width: 78,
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
                  size: 36,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _isRecording
                  ? 'Release to translate...'
                  : (_isReplyMode ? 'Hold to Speak Your Reply' : 'Hold to Speak (Any Language)'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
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
                  if (card.incomingContext != null) ...[
                    Text(
                      'Replying to: "${card.incomingContext}"',
                      style: TextStyle(
                        fontSize: 13,
                        fontStyle: FontStyle.italic,
                        color: Colors.teal.shade900,
                      ),
                    ),
                    const Divider(),
                  ],
                  Row(
                    children: [
                      Chip(label: Text(card.detectedLanguage)),
                      const SizedBox(width: 8),
                      Chip(
                        avatar: const Icon(Icons.bookmark_added, size: 16),
                        label: Text(card.category),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    card.originalTranscript,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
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
          const SizedBox(height: 10),
          Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          _activeEnglishText,
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        onPressed: () => _copyText(_activeEnglishText),
                        icon: const Icon(Icons.copy),
                      ),
                      IconButton(
                        tooltip: 'Share',
                        onPressed: () => _shareText(_activeEnglishText),
                        icon: const Icon(Icons.share),
                      ),
                    ],
                  ),
                  if (_selectedTone == 0 && card.phoneticNative.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade200),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.record_voice_over_outlined, size: 18, color: Colors.orange),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Read as: ${card.phoneticNative}',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Word order: ${card.reverseLiteral}',
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
                  ),
                  const Divider(height: 22),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _speakEnglish(_activeEnglishText, rate: 0.5),
                        icon: const Icon(Icons.volume_up),
                        label: const Text('Listen'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _speakEnglish(_activeEnglishText, rate: 0.32),
                        icon: const Icon(Icons.slow_motion_video),
                        label: const Text('Slow'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _isShadowing ? null : _startShadowPractice,
                        icon: const Icon(Icons.mic),
                        label: const Text('Repeat'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_shadowSpoken.isNotEmpty) ...[
            const SizedBox(height: 10),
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
          const SizedBox(height: 10),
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

// ============================================================================
// TAB 2: 2-MINUTE ROLEPLAY MINI-SCENARIOS
// ============================================================================
class RoleplayScenario {
  final String title;
  final String aiRole;
  final String openingLine;
  final IconData icon;

  const RoleplayScenario({
    required this.title,
    required this.aiRole,
    required this.openingLine,
    required this.icon,
  });
}

class RoleplayChatTurn {
  final bool isAi;
  final String mainText;
  final String? polishedReply;
  final String? coachTip;

  RoleplayChatTurn({
    required this.isAi,
    required this.mainText,
    this.polishedReply,
    this.coachTip,
  });
}

class RoleplayScenariosScreen extends StatefulWidget {
  const RoleplayScenariosScreen({super.key});

  @override
  State<RoleplayScenariosScreen> createState() => _RoleplayScenariosScreenState();
}

class _RoleplayScenariosScreenState extends State<RoleplayScenariosScreen> {
  static const _scenarios = [
    RoleplayScenario(
      title: 'Job Interview Intro',
      aiRole: 'HR Hiring Manager',
      openingLine: 'Welcome! Thanks for coming in today. Tell me a little bit about yourself and your background.',
      icon: Icons.work_outline,
    ),
    RoleplayScenario(
      title: 'Doctor Consultation',
      aiRole: 'General Physician',
      openingLine: 'Hello, please have a seat. What brings you in today, and how long have you had these symptoms?',
      icon: Icons.medical_services_outlined,
    ),
    RoleplayScenario(
      title: 'Bank / Customer Desk',
      aiRole: 'Bank Officer',
      openingLine: 'Good morning! How can I assist you with your account today?',
      icon: Icons.account_balance_outlined,
    ),
    RoleplayScenario(
      title: 'Hotel & Travel Check-in',
      aiRole: 'Hotel Receptionist',
      openingLine: 'Good evening and welcome! Do you have a reservation under your name?',
      icon: Icons.flight_takeoff,
    ),
  ];

  final _tutorService = GeminiTutorService(
    const String.fromEnvironment('GEMINI_API_KEY', defaultValue: 'YOUR_GEMINI_API_KEY'),
  );
  final _audioRecorder = AudioRecorder();
  final _tts = FlutterTts();

  RoleplayScenario? _activeScenario;
  final List<RoleplayChatTurn> _turns = [];
  bool _isRecording = false;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('en-IN');
    _tts.setSpeechRate(0.5);
  }

  Future<void> _startScenario(RoleplayScenario scenario) async {
    setState(() {
      _activeScenario = scenario;
      _turns.clear();
      _turns.add(RoleplayChatTurn(isAi: true, mainText: scenario.openingLine));
    });
    await _tts.speak(scenario.openingLine);
  }

  Future<void> _startTurnRecording() async {
    if (await _audioRecorder.hasPermission()) {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/roleplay_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _audioRecorder.start(const RecordConfig(), path: path);
      setState(() => _isRecording = true);
    }
  }

  Future<void> _stopTurnRecording() async {
    final path = await _audioRecorder.stop();
    setState(() {
      _isRecording = false;
      _isLoading = true;
    });

    if (path != null && _activeScenario != null) {
      try {
        final lastAi = _turns.lastWhere((t) => t.isAi).mainText;
        final result = await _tutorService.continueRoleplay(
          audioFile: File(path),
          scenarioTitle: _activeScenario!.title,
          aiRole: _activeScenario!.aiRole,
          lastAiLine: lastAi,
        );
        setState(() {
          _turns.add(
            RoleplayChatTurn(
              isAi: false,
              mainText: result.userSpokenTranscript,
              polishedReply: result.naturalEnglishReply,
              coachTip: result.coachFeedbackNative,
            ),
          );
          _turns.add(RoleplayChatTurn(isAi: true, mainText: result.aiNextLine));
        });
        await _tts.speak(result.aiNextLine);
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

  @override
  void dispose() {
    _audioRecorder.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_activeScenario == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Roleplay Scenarios'), centerTitle: true),
        body: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _scenarios.length,
          itemBuilder: (context, idx) {
            final s = _scenarios[idx];
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                contentPadding: const EdgeInsets.all(14),
                leading: CircleAvatar(
                  backgroundColor: Colors.teal.shade100,
                  child: Icon(s.icon, color: Colors.teal.shade900),
                ),
                title: Text(s.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Speak in English or your native tongue with ${s.aiRole}'),
                trailing: const Icon(Icons.play_arrow_rounded),
                onTap: () => _startScenario(s),
              ),
            );
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_activeScenario!.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() => _activeScenario = null),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _turns.length,
              itemBuilder: (context, index) {
                final turn = _turns[index];
                if (turn.isAi) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Card(
                      color: Colors.teal.shade50,
                      margin: const EdgeInsets.only(bottom: 12, right: 36),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _activeScenario!.aiRole,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.volume_up, size: 18),
                                  onPressed: () => _tts.speak(turn.mainText),
                                ),
                              ],
                            ),
                            Text(turn.mainText, style: const TextStyle(fontSize: 16)),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return Align(
                  alignment: Alignment.centerRight,
                  child: Card(
                    color: Colors.indigo.shade50,
                    margin: const EdgeInsets.only(bottom: 12, left: 36),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'You said: ${turn.mainText}',
                            style: const TextStyle(fontSize: 13, color: Colors.black54),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Better English: ${turn.polishedReply}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                          ),
                          if (turn.coachTip != null && turn.coachTip!.isNotEmpty) ...[
                            const Divider(),
                            Text(
                              'Tip: ${turn.coachTip}',
                              style: TextStyle(fontSize: 13, color: Colors.indigo.shade900),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_isLoading) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                GestureDetector(
                  onLongPressStart: (_) => _startTurnRecording(),
                  onLongPressEnd: (_) => _stopTurnRecording(),
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: _isRecording ? Colors.red : const Color(0xFF0F766E),
                    child: Icon(
                      _isRecording ? Icons.mic : Icons.mic_none,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isRecording ? 'Release to reply...' : 'Hold to Reply (Native or English)',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 3: AUTO-SAVED PHRASEBOOK
// ============================================================================
class PhrasebookScreen extends StatefulWidget {
  final List<LessonCard> cards;
  final Future<void> Function(String) onDelete;

  const PhrasebookScreen({
    super.key,
    required this.cards,
    required this.onDelete,
  });

  @override
  State<PhrasebookScreen> createState() => _PhrasebookScreenState();
}

class _PhrasebookScreenState extends State<PhrasebookScreen> {
  final _tts = FlutterTts();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('en-IN');
  }

  Future<void> _speak(String text) async {
    await _tts.setSpeechRate(0.5);
    await _tts.speak(text);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.cards.where((c) {
      final q = _searchQuery.toLowerCase();
      return c.originalTranscript.toLowerCase().contains(q) ||
          c.casualEnglish.toLowerCase().contains(q) ||
          c.category.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Phrasebook'),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search saved phrases or tags...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                isDense: true,
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'No saved phrases yet.\nSpeak on the Translate tab to build your personal deck!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.black54),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final card = filtered[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Chip(
                                    label: Text('${card.detectedLanguage} • ${card.category}'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: const Icon(Icons.volume_up),
                                    onPressed: () => _speak(card.casualEnglish),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.copy),
                                    onPressed: () {
                                      Clipboard.setData(ClipboardData(text: card.casualEnglish));
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Copied!')),
                                      );
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                                    onPressed: () => widget.onDelete(card.id),
                                  ),
                                ],
                              ),
                              Text(
                                card.originalTranscript,
                                style: const TextStyle(color: Colors.black54, fontSize: 14),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                card.casualEnglish,
                                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                              ),
                              if (card.phoneticNative.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  card.phoneticNative,
                                  style: TextStyle(fontSize: 13, color: Colors.teal.shade800),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// TAB 4: DAILY ACTIVE RECALL SPEAKING QUIZ
// ============================================================================
class DailyRecallQuizScreen extends StatefulWidget {
  final List<LessonCard> cards;
  const DailyRecallQuizScreen({super.key, required this.cards});

  @override
  State<DailyRecallQuizScreen> createState() => _DailyRecallQuizScreenState();
}

class _DailyRecallQuizScreenState extends State<DailyRecallQuizScreen> {
  final _tts = FlutterTts();
  final _stt = SpeechToText();
  int _currentIndex = 0;
  bool _revealed = false;
  bool _isListening = false;
  String _spokenAnswer = '';
  int? _score;

  @override
  void initState() {
    super.initState();
    _tts.setLanguage('en-IN');
    _stt.initialize();
  }

  void _nextQuestion() {
    if (widget.cards.isEmpty) return;
    setState(() {
      _currentIndex = (_currentIndex + 1) % widget.cards.length;
      _revealed = false;
      _spokenAnswer = '';
      _score = null;
    });
  }

  void _shuffleQuestion() {
    if (widget.cards.length <= 1) return;
    final rand = Random();
    int next = rand.nextInt(widget.cards.length);
    if (next == _currentIndex) {
      next = (next + 1) % widget.cards.length;
    }
    setState(() {
      _currentIndex = next;
      _revealed = false;
      _spokenAnswer = '';
      _score = null;
    });
  }

  Future<void> _speakAnswer(LessonCard card) async {
    setState(() {
      _isListening = true;
      _spokenAnswer = 'Listening... say it in English';
      _score = null;
    });

    await _stt.listen(
      localeId: 'en_IN',
      onResult: (res) {
        setState(() {
          _spokenAnswer = res.recognizedWords;
          if (res.finalResult) {
            _isListening = false;
            _revealed = true;
            _score = _calcScore(card.casualEnglish, res.recognizedWords);
          }
        });
      },
    );
  }

  int _calcScore(String target, String spoken) {
    final tWords = target.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').split(' ');
    final sWords = spoken.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '').split(' ');
    if (tWords.isEmpty) return 0;
    int hits = 0;
    for (final w in tWords) {
      if (sWords.contains(w)) hits++;
    }
    return ((hits / tWords.length) * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cards.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Daily Recall Quiz'), centerTitle: true),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Translate at least 1 sentence first!\nYour real-life phrases will appear here for daily speaking practice.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.black54),
            ),
          ),
        ),
      );
    }

    final safeIndex = _currentIndex % widget.cards.length;
    final card = widget.cards[safeIndex];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Recall Quiz'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Random Phrase',
            onPressed: _shuffleQuestion,
            icon: const Icon(Icons.shuffle),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Card ${safeIndex + 1} of ${widget.cards.length}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.black54),
            ),
            const SizedBox(height: 16),
            Card(
              color: Colors.teal.shade50,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Text(
                      'How do you say this in English?',
                      style: TextStyle(fontSize: 14, color: Colors.teal),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      card.originalTranscript,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_revealed)
              Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Text(
                        card.casualEnglish,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      if (card.phoneticNative.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          card.phoneticNative,
                          style: TextStyle(color: Colors.teal.shade800),
                        ),
                      ],
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: () => _tts.speak(card.casualEnglish),
                        icon: const Icon(Icons.volume_up),
                        label: const Text('Hear Pronunciation'),
                      ),
                    ],
                  ),
                ),
              )
            else
              OutlinedButton.icon(
                onPressed: () => setState(() => _revealed = true),
                icon: const Icon(Icons.visibility),
                label: const Text('Show Answer'),
              ),
            if (_spokenAnswer.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                color: (_score != null && _score! >= 80)
                    ? Colors.green.shade50
                    : Colors.amber.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Text('You said: "$_spokenAnswer"'),
                      if (_score != null)
                        Text(
                          'Recall Score: $_score%',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _isListening ? null : () => _speakAnswer(card),
                    icon: const Icon(Icons.mic),
                    label: Text(_isListening ? 'Listening...' : 'Speak Answer'),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.tonal(
                  onPressed: _nextQuestion,
                  child: const Text('Next'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
