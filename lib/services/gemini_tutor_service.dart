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
        'created_at_ms': createdAtMs,
      };
}

class GeminiTutorService {
  final String apiKey;
  GeminiTutorService(this.apiKey);

  Future<LessonCard> analyzeAudio(File audioFile) async {
    final bytes = await audioFile.readAsBytes();
    final base64Audio = base64Encode(bytes);

    final url = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$apiKey',
    );

    const prompt = '''
Listen to this audio clip. The user may speak in any language or mix English words into their native language (code-mixing).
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
      url,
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
    return LessonCard.fromJson(jsonDecode(text));
  }
}
