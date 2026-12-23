import 'package:flutter_test/flutter_test.dart';
import 'package:twostranger_app/screens/home_webview_screen.dart';
import 'package:twostranger_app/services/translation_service.dart';

void main() {
  test('Target URLs match twostranger.com', () {
    expect(kHomeUrl, 'https://twostranger.com/');
    expect(kNextUrl, 'https://twostranger.com/next-stranger');
    expect(kAllowedHost, 'twostranger.com');
  });

  test('TranslationService detects non-Arabic messages properly', () {
    final svc = TranslationService.instance;
    expect(svc.needsArabicTranslation('hey! bored, wanna play something?'), isTrue);
    expect(svc.needsArabicTranslation('こんにちは'), isTrue);
    expect(svc.needsArabicTranslation('مرحباً كيف حالك اليوم؟'), isFalse);
    expect(svc.needsArabicTranslation('https://twostranger.com'), isFalse);
    expect(svc.needsArabicTranslation('12345'), isFalse);
  });
}
