# TwoStranger Mobile App

تطبيق هاتف (Android & iOS) مبني باستخدام **Flutter** كغلاف آمن (WebView) لموقع [twostranger.com](https://twostranger.com/) مع تحسينات تجربة المستخدم.

## المزايا
- **وصول سريع:** شريط تنقل سفلي للتبديل بين **الدردشة** (`twostranger.com/`) و**رسائل Next** (`/next-stranger`).
- **بدون انقطاع بالخطأ:** تم تعطيل السحب للتحديث (Pull-to-Refresh) لحماية المحادثة النشطة، مع زر تحديث مخصص.
- **شاشة بداية مخصصة وأيقونة للتطبيق:** دعم كامل للوضع الفاتح والداكن حسب النظام.
- **معالجة انقطاع الإنترنت:** تنبيه فوري وصفحة خطأ أنيقة مع زر إعادة المحاولة.
- **روابط آمنة وعميقة:** فتح روابط `twostranger.com` داخل التطبيق، وتحويل الروابط الخارجية للمتصفح.
- **جسر إشعارات محلية:** يربط إشعارات الويب (`window.Notification`) بإشعارات النظام المحلية أثناء عمل التطبيق.
- **زر الترجمة للعربية:** يترجم رسائل الغريب الظاهرة على الشاشة مباشرةً أسفل النص الأصلي، مع خيار الترجمة التلقائية للرسائل الجديدة ومترجم سريع للصق أو كتابة أي نص مع زر نسخ.

## التحميل (Android)
يمكنك تحميل ملف **`TwoStranger-v1.1.0.apk`** مباشرة من هنا:
**[تحميل TwoStranger-v1.1.0.apk (49 MB)](https://github.com/nasromam2025-blip/twostranger-app/raw/main/releases/TwoStranger-v1.1.0.apk)**

أو من قسم [Releases](https://github.com/nasromam2025-blip/twostranger-app/releases/tag/v1.1.0).

> ملاحظة: نسخة الإصدار الحالية موقّعة بمفتاح `debug` لتسهيل التثبيت والتجربة المباشرة. للنشر على Google Play يجب استبداله بمفتاح توقيع خاص (`keystore`) داخل `android/app/build.gradle.kts`.

## البناء من الكود المصدري
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

لبناء نسخة iOS، افتح المشروع على جهاز macOS مع Xcode:
```bash
flutter build ios --release
```
