import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

class LessonCard {
  final String id;
  final String detectedLanguage;
  final String originalTranscript;
  final String casualEnglish;
  final String workplaceEnglish;
  final String politeEnglish;
  final String phoneticNative;
  final String reverseLiteral;
  final String grammarTipNative;
  final String category;
  final String? incomingContext;
  final int createdAtMs;

  LessonCard({
    required this.id,
    required this.detectedLanguage,
    required this.originalTranscript,
    required this.casualEnglish,
    required this.workplaceEnglish,
    required this.politeEnglish,
    required this.phoneticNative,
    required this.reverseLiteral,
    required this.grammarTipNative,
    required this.category,
    this.incomingContext,
    required this.createdAtMs,
  });

  factory LessonCard.fromJson(Map<String, dynamic> json) {
    return LessonCard(
      id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
      detectedLanguage: json['detected_language'] ?? 'Detected',
      originalTranscript: json['original_transcript'] ?? '',
      casualEnglish: json['casual_english'] ?? '',
      workplaceEnglish: json['workplace_english'] ?? '',
      politeEnglish: json['polite_english'] ?? '',
      phoneticNative: json['phonetic_native'] ?? '',
      reverseLiteral: json['reverse_literal'] ?? '',
      grammarTipNative: json['grammar_tip_native'] ?? '',
      category: json['category'] ?? 'Daily',
      incomingContext: json['incoming_context'],
      createdAtMs: json['created_at_ms'] ?? DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'detected_language': detectedLanguage,
        'original_transcript': originalTranscript,
        'casual_english': casualEnglish,
        'workplace_english': workplaceEnglish,
        'polite_english': politeEnglish,
        'phonetic_native': phoneticNative,
        'reverse_literal': reverseLiteral,
        'grammar_tip_native': grammarTipNative,
        'category': category,
        'incoming_context': incomingContext,
        'created_at_ms': createdAtMs,
      };
}

class RoleplayTurnResult {
  final String userSpokenTranscript;
  final String naturalEnglishReply;
  final String coachFeedbackNative;
  final String aiNextLine;

  RoleplayTurnResult({
    required this.userSpokenTranscript,
    required this.naturalEnglishReply,
    required this.coachFeedbackNative,
    required this.aiNextLine,
  });

  factory RoleplayTurnResult.fromJson(Map<String, dynamic> json) {
    return RoleplayTurnResult(
      userSpokenTranscript: json['user_spoken_transcript'] ?? '',
      naturalEnglishReply: json['natural_english_reply'] ?? '',
      coachFeedbackNative: json['coach_feedback_native'] ?? '',
      aiNextLine: json['ai_next_line'] ?? '',
    );
  }
}

class GeminiTutorService {
  final String apiKey;
  GeminiTutorService(this.apiKey);

  Uri get _endpoint => Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$apiKey',
      );

  Future<LessonCard> analyzeAudio(File audioFile, {String? incomingContext}) async {
    final bytes = await audioFile.readAsBytes();
    final base64Audio = base64Encode(bytes);

    final contextInstruction = (incomingContext != null && incomingContext.trim().isNotEmpty)
        ? 'IMPORTANT CONTEXT: The user is replying to this incoming English message/question: "${incomingContext.trim()}". Tailor the English translations so they directly and naturally answer that message!'
        : '';

    final prompt = '''
Listen to this audio clip. The user may speak in any language or mix English words into their native language (code-mixing).
$contextInstruction
Identify the language, transcribe what they said, and help them learn how to say it naturally in English.
Return ONLY valid JSON with these exact keys:
{
  "detected_language": "Name of language (e.g., Kannada, Hindi, Tamil)",
  "original_transcript": "Exact transcription in native script",
  "casual_english": "Natural everyday English phrasing",
  "workplace_english": "Professional/office English phrasing",
  "polite_english": "Extra polite/formal English phrasing",
  "phonetic_native": "How to pronounce casual_english written phonetically in the user's native script so they can read the exact English sounds easily",
  "reverse_literal": "Word-for-word literal meaning of casual_english written in the user's native language so they understand English word order",
  "grammar_tip_native": "One short, encouraging grammar or vocabulary tip written in the user's native language",
  "category": "One word tag: Daily, Work, Travel, Shopping, or Social"
}
''';

    final response = await http.post(
      _endpoint,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': 'audio/m4a',
                  'data': base64Audio,
                }
              }
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.2,
        }
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('API Error ${response.statusCode}: ${response.body}');
    }

    final decoded = jsonDecode(response.body);
    final text = decoded['candidates'][0]['content']['parts'][0]['text'];
    final map = jsonDecode(text) as Map<String, dynamic>;
    if (incomingContext != null && incomingContext.trim().isNotEmpty) {
      map['incoming_context'] = incomingContext.trim();
    }
    return LessonCard.fromJson(map);
  }

  Future<RoleplayTurnResult> continueRoleplay({
    required File audioFile,
    required String scenarioTitle,
    required String aiRole,
    required String lastAiLine,
  }) async {
    final bytes = await audioFile.readAsBytes();
    final base64Audio = base64Encode(bytes);

    final prompt = '''
You are playing the role of "$aiRole" in a short, realistic English practice scenario: "$scenarioTitle".
Your previous line to the learner was: "$lastAiLine"

Listen to the learner's audio response. They may speak in English, broken English, their native language (e.g., Kannada, Hindi, Tamil), or a mix of both.
1. Transcribe what they said.
2. Convert/polish their response into natural, confident English ("natural_english_reply").
3. Give a 1-sentence encouraging tip ("coach_feedback_native") in the language they spoke (or simple English if they spoke pure English).
4. Continue the conversation naturally in character as "$aiRole" with one short follow-up question or response ("ai_next_line").

Return ONLY valid JSON:
{
  "user_spoken_transcript": "What the user said",
  "natural_english_reply": "Polished natural English version of what the user meant",
  "coach_feedback_native": "Short encouraging feedback",
  "ai_next_line": "Next line in character from $aiRole"
}
''';

    final response = await http.post(
      _endpoint,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'contents': [
          {
            'parts': [
              {'text': prompt},
              {
                'inline_data': {
                  'mime_type': 'audio/m4a',
                  'data': base64Audio,
                }
              }
            ]
          }
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'temperature': 0.3,
        }
      }),
    );

    if (response.statusCode != 200) {
      throw Exception('API Error ${response.statusCode}: ${response.body}');
    }

    final decoded = jsonDecode(response.body);
    final text = decoded['candidates'][0]['content']['parts'][0]['text'];
    return RoleplayTurnResult.fromJson(jsonDecode(text));
  }
}
