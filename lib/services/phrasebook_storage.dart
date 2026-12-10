import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'gemini_tutor_service.dart';

class PhrasebookStorage {
  static const _storageKey = 'speak_bridge_saved_phrases_v1';

  Future<List<LessonCard>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final rawList = prefs.getStringList(_storageKey) ?? [];
    return rawList
        .map((item) => LessonCard.fromJson(jsonDecode(item) as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveCard(LessonCard card) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadAll();
    current.removeWhere((c) => c.id == card.id);
    current.insert(0, card);
    if (current.length > 200) {
      current.removeRange(200, current.length);
    }
    await prefs.setStringList(
      _storageKey,
      current.map((c) => jsonEncode(c.toJson())).toList(),
    );
  }

  Future<void> deleteCard(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await loadAll();
    current.removeWhere((c) => c.id == id);
    await prefs.setStringList(
      _storageKey,
      current.map((c) => jsonEncode(c.toJson())).toList(),
    );
  }
}
