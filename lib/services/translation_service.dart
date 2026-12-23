import 'dart:convert';

import 'package:http/http.dart' as http;

/// Translates short chat messages to Arabic with in-memory caching and fallback.
class TranslationService {
  TranslationService._();

  static final TranslationService instance = TranslationService._();

  final Map<String, String> _cache = <String, String>{};
  final http.Client _client = http.Client();

  static final RegExp _arabicChars = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');
  static final RegExp _nonArabicLetters = RegExp(
    r'[A-Za-z\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF\u0900-\u097F\u3040-\u30FF\u4E00-\u9FFF\uAC00-\uD7AF]',
  );

  /// Returns true if the text is worth translating into Arabic.
  bool needsArabicTranslation(String raw) {
    final text = raw.trim();
    if (text.length < 2) return false;
    if (RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(text)) {
      return false;
    }

    final nonArCount = _nonArabicLetters.allMatches(text).length;
    if (nonArCount == 0) return false;

    final arCount = _arabicChars.allMatches(text).length;
    // Skip messages that are already predominantly Arabic.
    if (arCount > 0 && arCount >= nonArCount) return false;

    return true;
  }

  /// Translates [text] to Arabic. Returns `null` if skipped or request fails.
  Future<String?> translateToArabic(String raw) async {
    final text = raw.trim();
    if (!needsArabicTranslation(text)) return null;

    final cached = _cache[text];
    if (cached != null) return cached;

    String? result = await _translateViaGoogleGtx(text);
    result ??= await _translateViaMyMemory(text);

    if (result != null && result.trim().isNotEmpty) {
      final cleaned = result.trim();
      if (_cache.length > 400) {
        _cache.remove(_cache.keys.first);
      }
      _cache[text] = cleaned;
      return cleaned;
    }
    return null;
  }

  Future<String?> _translateViaGoogleGtx(String text) async {
    try {
      final uri = Uri.https(
        'translate.googleapis.com',
        '/translate_a/single',
        <String, String>{
          'client': 'gtx',
          'sl': 'auto',
          'tl': 'ar',
          'dt': 't',
          'q': text,
        },
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List || decoded.isEmpty || decoded[0] is! List) {
        return null;
      }

      final buffer = StringBuffer();
      for (final chunk in decoded[0] as List) {
        if (chunk is List && chunk.isNotEmpty && chunk[0] != null) {
          buffer.write(chunk[0].toString());
        }
      }
      final out = buffer.toString().trim();
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _translateViaMyMemory(String text) async {
    try {
      final uri = Uri.https(
        'api.mymemory.translated.net',
        '/get',
        <String, String>{
          'q': text,
          'langpair': 'autodetect|ar',
        },
      );
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 7));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded['responseData'];
      if (data is! Map<String, dynamic>) return null;
      final out = data['translatedText']?.toString().trim();
      return (out == null || out.isEmpty) ? null : out;
    } catch (_) {
      return null;
    }
  }
}
