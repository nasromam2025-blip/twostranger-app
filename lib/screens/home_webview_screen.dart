import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/notification_service.dart';
import '../services/translation_service.dart';

const String kHomeUrl = 'https://twostranger.com/';
const String kNextUrl = 'https://twostranger.com/next-stranger';
const String kAllowedHost = 'twostranger.com';

class HomeWebViewScreen extends StatefulWidget {
  const HomeWebViewScreen({super.key});

  @override
  State<HomeWebViewScreen> createState() => _HomeWebViewScreenState();
}

class _HomeWebViewScreenState extends State<HomeWebViewScreen> {
  late final WebViewController _controller;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  double _progress = 0;
  bool _initialLoading = true;
  bool _hasError = false;
  bool _isOffline = false;
  bool _autoTranslate = false;
  bool _isTranslating = false;
  bool _hasTranslationsOnPage = false;
  String _currentUrl = kHomeUrl;
  String? _errorDescription;
  DateTime? _lastBackPressed;

  static const String _notificationBridgeScript = '''
(function () {
  if (window.__tsNotifyBridged) return;
  window.__tsNotifyBridged = true;
  try {
    const NativeNotify = function (title, options) {
      const body = (options && options.body) ? String(options.body) : '';
      if (window.TwoStrangerNotify && window.TwoStrangerNotify.postMessage) {
        window.TwoStrangerNotify.postMessage(JSON.stringify({
          title: String(title || 'TwoStranger'),
          body: body
        }));
      }
      this.close = function () {};
    };
    NativeNotify.permission = 'granted';
    NativeNotify.requestPermission = function (cb) {
      if (typeof cb === 'function') cb('granted');
      return Promise.resolve('granted');
    };
    window.Notification = NativeNotify;
  } catch (e) {}
})();
''';

  static const String _translationBridgeScript = '''
(function () {
  if (window.__tsTranslateReady) return;
  window.__tsTranslateReady = true;

  const styleId = 'ts-ar-tr-style';
  if (!document.getElementById(styleId)) {
    const style = document.createElement('style');
    style.id = styleId;
    style.textContent = `
      .ts-ar-translation {
        display: block;
        direction: rtl;
        text-align: right;
        font-size: 0.88em;
        line-height: 1.45;
        margin-top: 5px;
        padding: 4px 8px;
        border-radius: 8px;
        border-right: 3px solid #2E8A7D;
        background: rgba(46, 138, 125, 0.14);
        color: inherit;
        font-family: system-ui, -apple-system, 'Segoe UI', 'Noto Sans Arabic', sans-serif;
        word-break: break-word;
        white-space: pre-wrap;
      }
    `;
    (document.head || document.documentElement).appendChild(style);
  }

  let nextId = 1;
  let observer = null;
  let debounceTimer = null;
  const arabicRe = /[\\u0600-\\u06FF\\u0750-\\u077F\\u08A0-\\u08FF]/g;
  const foreignRe = /[A-Za-z\\u00C0-\\u024F\\u0370-\\u03FF\\u0400-\\u04FF\\u0900-\\u097F\\u3040-\\u30FF\\u4E00-\\u9FFF\\uAC00-\\uD7AF]/g;
  const skipTags = new Set([
    'SCRIPT', 'STYLE', 'NOSCRIPT', 'SVG', 'PATH', 'BUTTON',
    'INPUT', 'TEXTAREA', 'SELECT', 'OPTION', 'CODE', 'PRE'
  ]);

  function needsTranslation(text) {
    if (!text || text.length < 2 || text.length > 700) return false;
    if (/^https?:\\/\\/\\S+\$/i.test(text)) return false;
    const f = text.match(foreignRe);
    if (!f || f.length === 0) return false;
    const a = text.match(arabicRe);
    if (a && a.length >= f.length) return false;
    return true;
  }

  function directText(el) {
    let txt = '';
    for (let i = 0; i < el.childNodes.length; i++) {
      const n = el.childNodes[i];
      if (n.nodeType === 3) txt += n.nodeValue;
      else if (n.nodeType === 1 && n.tagName === 'BR') txt += ' ';
      else if (n.nodeType === 1 && n.getAttribute('data-ts-tr') !== '1') {
        // Skip container nodes that wrap other text elements.
        if (n.tagName !== 'STRONG' && n.tagName !== 'EM' && n.tagName !== 'B' && n.tagName !== 'I' && n.tagName !== 'A') {
          return '';
        }
        txt += n.textContent || '';
      }
    }
    return txt.replace(/\\s+/g, ' ').trim();
  }

  function isVisible(el) {
    if (!el || !el.getBoundingClientRect) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  window.__tsScanAndTranslate = function (isManual) {
    const items = [];
    const nodes = document.querySelectorAll('p, li, div, span, blockquote, h1, h2, h3');
    for (let i = 0; i < nodes.length && items.length < 35; i++) {
      const el = nodes[i];
      if (skipTags.has(el.tagName)) continue;
      if (el.getAttribute('data-ts-tr') === '1') continue;
      if (el.closest('button, nav, [data-ts-tr="1"], [contenteditable="true"]')) continue;
      if (el.querySelector('[data-ts-tr="1"]')) continue;
      if (!isVisible(el)) continue;

      const txt = directText(el);
      if (!needsTranslation(txt)) continue;

      const prevSrc = el.getAttribute('data-ts-src');
      if (prevSrc === txt) continue;

      let id = el.getAttribute('data-ts-id');
      if (!id) {
        id = String(nextId++);
        el.setAttribute('data-ts-id', id);
      }
      el.setAttribute('data-ts-src', txt);
      items.push({ id: id, text: txt });
    }

    if (window.TwoStrangerTranslate && window.TwoStrangerTranslate.postMessage) {
      window.TwoStrangerTranslate.postMessage(JSON.stringify({
        type: 'batch',
        manual: !!isManual,
        items: items
      }));
    }
  };

  window.__tsApplyTranslation = function (id, arabicText) {
    try {
      const el = document.querySelector('[data-ts-id="' + id + '"]');
      if (!el || !arabicText) return;
      const existing = el.querySelector(':scope > [data-ts-tr="1"]');
      if (existing) {
        existing.textContent = arabicText;
        return;
      }
      const badge = document.createElement('span');
      badge.className = 'ts-ar-translation';
      badge.setAttribute('data-ts-tr', '1');
      badge.setAttribute('dir', 'rtl');
      badge.textContent = arabicText;
      el.appendChild(badge);
    } catch (e) {}
  };

  window.__tsClearTranslations = function () {
    document.querySelectorAll('[data-ts-tr="1"]').forEach(function (n) { n.remove(); });
    document.querySelectorAll('[data-ts-src]').forEach(function (n) { n.removeAttribute('data-ts-src'); });
  };

  window.__tsSetAutoTranslate = function (enabled) {
    if (observer) {
      observer.disconnect();
      observer = null;
    }
    clearTimeout(debounceTimer);
    if (!enabled) return;

    observer = new MutationObserver(function (mutations) {
      let hasNewContent = false;
      for (let i = 0; i < mutations.length; i++) {
        const added = mutations[i].addedNodes;
        for (let j = 0; j < added.length; j++) {
          const n = added[j];
          if (n.nodeType === 1 && n.getAttribute && n.getAttribute('data-ts-tr') === '1') {
            continue;
          }
          hasNewContent = true;
          break;
        }
        if (hasNewContent) break;
      }
      if (!hasNewContent) return;
      clearTimeout(debounceTimer);
      debounceTimer = setTimeout(function () {
        window.__tsScanAndTranslate(false);
      }, 450);
    });

    if (document.body) {
      observer.observe(document.body, { childList: true, subtree: true });
    }
  };
})();
''';

  @override
  void initState() {
    super.initState();
    _initWebView();
    _listenConnectivity();
  }

  void _initWebView() {
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF1C2526))
      ..addJavaScriptChannel(
        'TwoStrangerNotify',
        onMessageReceived: _handleJsNotification,
      )
      ..addJavaScriptChannel(
        'TwoStrangerTranslate',
        onMessageReceived: _handleJsTranslate,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (!mounted) return;
            setState(() => _progress = progress / 100.0);
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _hasError = false;
              _errorDescription = null;
              _hasTranslationsOnPage = false;
            });
          },
          onPageFinished: (url) async {
            await _controller.runJavaScript(_notificationBridgeScript);
            await _controller.runJavaScript(_translationBridgeScript);
            if (_autoTranslate) {
              await _controller.runJavaScript(
                'window.__tsSetAutoTranslate(true); window.__tsScanAndTranslate(false);',
              );
            }
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _initialLoading = false;
              _progress = 1.0;
            });
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == false) return;
            if (!mounted) return;
            setState(() {
              _initialLoading = false;
              _hasError = true;
              _errorDescription = error.description;
            });
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;

            if (uri.scheme != 'http' && uri.scheme != 'https') {
              _launchExternal(uri);
              return NavigationDecision.prevent;
            }

            final host = uri.host.toLowerCase();
            final isInternal =
                host == kAllowedHost || host.endsWith('.$kAllowedHost');
            if (isInternal) {
              return NavigationDecision.navigate;
            }

            _launchExternal(uri);
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(Uri.parse(kHomeUrl));
  }

  void _listenConnectivity() {
    Connectivity().checkConnectivity().then(_updateConnectivity);
    _connectivitySub =
        Connectivity().onConnectivityChanged.listen(_updateConnectivity);
  }

  void _updateConnectivity(List<ConnectivityResult> results) {
    final offline =
        results.isEmpty || results.every((r) => r == ConnectivityResult.none);
    if (!mounted) return;
    final wasOffline = _isOffline;
    setState(() => _isOffline = offline);
    if (wasOffline && !offline && _hasError) {
      _reload();
    }
  }

  Future<void> _handleJsNotification(JavaScriptMessage message) async {
    try {
      final decoded = jsonDecode(message.message) as Map<String, dynamic>;
      final title = (decoded['title'] ?? 'TwoStranger').toString();
      final body = (decoded['body'] ?? '').toString();
      await NotificationService.instance.show(title: title, body: body);
    } catch (_) {
      // Ignore malformed payloads from web content.
    }
  }

  Future<void> _handleJsTranslate(JavaScriptMessage message) async {
    try {
      final decoded = jsonDecode(message.message) as Map<String, dynamic>;
      if (decoded['type'] != 'batch') return;
      final isManual = decoded['manual'] == true;
      final rawItems = (decoded['items'] as List?) ?? const [];

      if (rawItems.isEmpty) {
        if (mounted) {
          setState(() => _isTranslating = false);
          if (isManual) _showSnack('لا توجد رسائل جديدة تحتاج للترجمة');
        }
        return;
      }

      if (mounted) setState(() => _isTranslating = true);

      int appliedCount = 0;
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final id = raw['id']?.toString();
        final text = raw['text']?.toString();
        if (id == null || text == null || text.isEmpty) continue;

        final translated =
            await TranslationService.instance.translateToArabic(text);
        if (translated == null || translated.isEmpty) continue;

        final safeId = jsonEncode(id);
        final safeAr = jsonEncode(translated);
        await _controller.runJavaScript(
          'window.__tsApplyTranslation($safeId, $safeAr);',
        );
        appliedCount += 1;
      }

      if (!mounted) return;
      setState(() {
        _isTranslating = false;
        if (appliedCount > 0) _hasTranslationsOnPage = true;
      });
      if (isManual) {
        _showSnack(
          appliedCount > 0
              ? 'تمت ترجمة $appliedCount رسالة إلى العربية'
              : 'تعذر الاتصال بخدمة الترجمة الآن',
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isTranslating = false);
      _showSnack('حدث خطأ أثناء الترجمة');
    }
  }

  Future<void> _triggerPageTranslation() async {
    if (_hasError || _initialLoading) return;
    if (_isOffline) {
      _showSnack('تحتاج اتصالاً بالإنترنت للترجمة');
      return;
    }
    setState(() => _isTranslating = true);
    try {
      await _controller.runJavaScript(_translationBridgeScript);
      await _controller.runJavaScript('window.__tsScanAndTranslate(true);');
    } catch (_) {
      if (mounted) setState(() => _isTranslating = false);
    }
  }

  Future<void> _setAutoTranslate(bool enabled) async {
    setState(() => _autoTranslate = enabled);
    try {
      await _controller.runJavaScript(_translationBridgeScript);
      await _controller.runJavaScript(
        'window.__tsSetAutoTranslate(${enabled ? 'true' : 'false'});',
      );
      if (enabled) {
        await _triggerPageTranslation();
      } else {
        _showSnack('تم إيقاف الترجمة التلقائية');
      }
    } catch (_) {
      // Ignore if page is not ready yet.
    }
  }

  Future<void> _clearTranslations() async {
    try {
      await _controller.runJavaScript(
        'if (window.__tsClearTranslations) window.__tsClearTranslations();',
      );
      if (!mounted) return;
      setState(() => _hasTranslationsOnPage = false);
      _showSnack('تم إخفاء الترجمات');
    } catch (_) {
      // Ignore if page is not ready yet.
    }
  }

  void _showTranslationSheet() {
    final inputCtrl = TextEditingController();
    String? customResult;
    bool loadingCustom = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final scheme = Theme.of(ctx).colorScheme;
            return Directionality(
              textDirection: TextDirection.rtl,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.translate_rounded,
                            color: Color(0xFF2E8A7D),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'الترجمة إلى العربية',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('ترجمة تلقائية للرسائل الجديدة'),
                        subtitle: const Text(
                          'تُترجم كل رسالة أجنبية فور ظهورها داخل الشات',
                          style: TextStyle(fontSize: 12),
                        ),
                        value: _autoTranslate,
                        onChanged: (val) {
                          Navigator.pop(ctx);
                          _setAutoTranslate(val);
                        },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _triggerPageTranslation();
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2E8A7D),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.g_translate_rounded,
                                  size: 18),
                              label: const Text('ترجمة الشاشة الآن'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _clearTranslations();
                            },
                            icon: const Icon(Icons.visibility_off_outlined,
                                size: 18),
                            label: const Text('إخفاء'),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      Text(
                        'مترجم سريع (لصق أو كتابة رسالة)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: inputCtrl,
                        minLines: 2,
                        maxLines: 4,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          hintText: 'Paste or type a message...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: loadingCustom
                            ? null
                            : () async {
                                final raw = inputCtrl.text.trim();
                                if (raw.isEmpty) return;
                                setSheetState(() {
                                  loadingCustom = true;
                                  customResult = null;
                                });
                                final out = await TranslationService.instance
                                    .translateToArabic(raw);
                                if (!ctx.mounted) return;
                                setSheetState(() {
                                  loadingCustom = false;
                                  customResult = out ??
                                      (TranslationService.instance
                                              .needsArabicTranslation(raw)
                                          ? 'تعذرت الترجمة الآن، تحقق من الإنترنت.'
                                          : raw);
                                });
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD96B43),
                          foregroundColor: Colors.white,
                        ),
                        child: loadingCustom
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('ترجم للعربية'),
                      ),
                      if (customResult != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2E8A7D).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  const Color(0xFF2E8A7D).withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SelectableText(
                                  customResult!,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'نسخ الترجمة',
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: customResult!),
                                  );
                                  if (!mounted) return;
                                  _showSnack('تم نسخ الترجمة العربية');
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(inputCtrl.dispose);
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      _showSnack('تعذر فتح الرابط الخارجي');
    }
  }

  Future<void> _loadUrl(String url) async {
    setState(() {
      _hasError = false;
      _errorDescription = null;
      _currentUrl = url;
    });
    await _controller.loadRequest(Uri.parse(url));
  }

  Future<void> _reload() async {
    setState(() {
      _hasError = false;
      _errorDescription = null;
    });
    await _controller.reload();
  }

  bool get _isOnNextPage => _currentUrl.contains('/next-stranger');

  Future<void> _handleBackNavigation() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPressed == null ||
        now.difference(_lastBackPressed!) > const Duration(seconds: 2)) {
      _lastBackPressed = now;
      _showSnack('اضغط رجوع مرة أخرى للخروج من التطبيق');
      return;
    }

    await SystemNavigator.pop();
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, textDirection: TextDirection.rtl),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _showMoreSheet() {
    final scheme = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(
                      Icons.translate_rounded,
                      color: Color(0xFF2E8A7D),
                    ),
                    title: const Text('إعدادات الترجمة والمترجم السريع'),
                    subtitle: Text(
                      _autoTranslate
                          ? 'الترجمة التلقائية مفعّلة'
                          : 'اضغط للتحكم أو لصق نص للترجمة',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showTranslationSheet();
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.share_rounded),
                    title: const Text('مشاركة التطبيق'),
                    subtitle: const Text(kHomeUrl),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await SharePlus.instance.share(
                        ShareParams(
                          text:
                              'تحدث مع غريب عشوائي بأمان وبدون حساب على TwoStranger:\n$kHomeUrl',
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.open_in_browser_rounded),
                    title: const Text('فتح الصفحة في المتصفح'),
                    onTap: () {
                      Navigator.pop(ctx);
                      final uri =
                          Uri.tryParse(_currentUrl) ?? Uri.parse(kHomeUrl);
                      _launchExternal(uri);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: const Text('تفعيل واختبار الإشعارات المحلية'),
                    subtitle: const Text('ترسل تنبيهاً تجريبياً من التطبيق'),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await NotificationService.instance
                          .requestPermissionAgain();
                      await NotificationService.instance.show(
                        title: 'TwoStranger',
                        body: 'الإشعارات المحلية مفعّلة وتعمل بنجاح.',
                      );
                      _showSnack('تم إرسال إشعار تجريبي');
                    },
                  ),
                  const Divider(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Text(
                      'ملاحظة خصوصية: عند الضغط على زر «ترجمة»، تُرسل نصوص الرسائل غير العربية فقط لخدمة الترجمة لتحويلها للعربية.',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final showProgress = !_initialLoading && !_hasError && _progress < 1.0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackNavigation();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Subtle offline warning strip
              if (_isOffline)
                Container(
                  width: double.infinity,
                  color: const Color(0xFFD96B43),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.wifi_off_rounded,
                          size: 16, color: Colors.white),
                      SizedBox(width: 8),
                      Text(
                        'لا يوجد اتصال بالإنترنت حالياً',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),

              // Thin loading progress bar
              if (showProgress)
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  minHeight: 2.5,
                  color: const Color(0xFF2E8A7D),
                  backgroundColor: scheme.surfaceContainerHighest,
                ),

              // Main WebView + overlays
              Expanded(
                child: Stack(
                  children: [
                    WebViewWidget(controller: _controller),

                    // Subtle status chip when auto-translate or translations are active
                    if (!_initialLoading &&
                        !_hasError &&
                        (_autoTranslate || _hasTranslationsOnPage))
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Material(
                          color: const Color(0xFF1C2526).withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(20),
                          elevation: 3,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: _showTranslationSheet,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _autoTranslate
                                        ? Icons.auto_awesome_rounded
                                        : Icons.translate_rounded,
                                    size: 14,
                                    color: const Color(0xFF5EC2B4),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    _autoTranslate
                                        ? 'ترجمة تلقائية'
                                        : 'خيارات الترجمة',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    if (_hasError)
                      _ErrorView(
                        isOffline: _isOffline,
                        description: _errorDescription,
                        onRetry: _reload,
                      ),

                    if (_initialLoading && !_hasError) const _SplashOverlay(),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              border: Border(
                top: BorderSide(color: scheme.outlineVariant, width: 0.8),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: _NavButton(
                    icon: Icons.forum_rounded,
                    label: 'الدردشة',
                    active: !_isOnNextPage,
                    activeColor: const Color(0xFF2E8A7D),
                    onTap: () => _loadUrl(kHomeUrl),
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.mail_outline_rounded,
                    label: 'Next',
                    active: _isOnNextPage,
                    activeColor: const Color(0xFFD96B43),
                    onTap: () => _loadUrl(kNextUrl),
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.translate_rounded,
                    label: 'ترجمة',
                    active: _autoTranslate || _isTranslating,
                    activeColor: const Color(0xFF2E8A7D),
                    isLoading: _isTranslating,
                    onTap: _triggerPageTranslation,
                    onLongPress: _showTranslationSheet,
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.refresh_rounded,
                    label: 'تحديث',
                    active: false,
                    activeColor: scheme.primary,
                    onTap: _reload,
                  ),
                ),
                Expanded(
                  child: _NavButton(
                    icon: Icons.more_horiz_rounded,
                    label: 'المزيد',
                    active: false,
                    activeColor: scheme.primary,
                    onTap: _showMoreSheet,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.onLongPress,
    this.isLoading = false,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final color =
        active ? activeColor : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 22,
                height: 22,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: activeColor,
                  ),
                ),
              )
            else
              Icon(icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplashOverlay extends StatelessWidget {
  const _SplashOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF1C2526),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Image.asset(
              'assets/icon.png',
              width: 96,
              height: 96,
              errorBuilder: (_, _, _) => const Icon(
                Icons.forum_rounded,
                size: 64,
                color: Color(0xFF2E8A7D),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'TwoStranger',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'جارٍ الاتصال بـ twostranger.com...',
            style: TextStyle(
              color: Color(0xFFB7C4C2),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 22),
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFF2E8A7D),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.isOffline,
    required this.onRetry,
    this.description,
  });

  final bool isOffline;
  final String? description;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surface,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isOffline ? Icons.wifi_off_rounded : Icons.cloud_off_rounded,
            size: 56,
            color: const Color(0xFFD96B43),
          ),
          const SizedBox(height: 16),
          Text(
            isOffline ? 'لا يوجد اتصال بالإنترنت' : 'تعذر تحميل الصفحة',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isOffline
                ? 'تحقق من اتصال Wi-Fi أو بيانات الهاتف ثم أعد المحاولة.'
                : 'حدث خطأ أثناء الاتصال بموقع twostranger.com.'
                    '${description != null && description!.isNotEmpty ? '\n($description)' : ''}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2E8A7D),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('إعادة المحاولة'),
          ),
        ],
      ),
    );
  }
}
