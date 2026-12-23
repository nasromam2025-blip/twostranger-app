import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/notification_service.dart';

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
            });
          },
          onPageFinished: (url) async {
            await _controller.runJavaScript(_notificationBridgeScript);
            if (!mounted) return;
            setState(() {
              _currentUrl = url;
              _initialLoading = false;
              _progress = 1.0;
            });
          },
          onWebResourceError: (error) {
            // Only show full-screen error for main frame load failures.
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
                      final uri = Uri.tryParse(_currentUrl) ?? Uri.parse(kHomeUrl);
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
                      'ملاحظة خصوصية: يعمل التطبيق كغلاف آمن لموقع twostranger.com، وتُحفظ المحادثات المحلية على جهازك فقط لمدة 7 أيام كما في الموقع. الإشعارات بالخلفية عند إغلاق التطبيق تحتاج ربطاً بخادم الموقع (FCM).',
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

                    if (_hasError)
                      _ErrorView(
                        isOffline: _isOffline,
                        description: _errorDescription,
                        onRetry: _reload,
                      ),

                    if (_initialLoading && !_hasError)
                      const _SplashOverlay(),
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
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _NavButton(
                  icon: Icons.forum_rounded,
                  label: 'الدردشة',
                  active: !_isOnNextPage,
                  activeColor: const Color(0xFF2E8A7D),
                  onTap: () => _loadUrl(kHomeUrl),
                ),
                _NavButton(
                  icon: Icons.mail_outline_rounded,
                  label: 'رسائل Next',
                  active: _isOnNextPage,
                  activeColor: const Color(0xFFD96B43),
                  onTap: () => _loadUrl(kNextUrl),
                ),
                _NavButton(
                  icon: Icons.refresh_rounded,
                  label: 'تحديث',
                  active: false,
                  activeColor: scheme.primary,
                  onTap: _reload,
                ),
                _NavButton(
                  icon: Icons.more_horiz_rounded,
                  label: 'المزيد',
                  active: false,
                  activeColor: scheme.primary,
                  onTap: _showMoreSheet,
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
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color =
        active ? activeColor : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 2),
            Text(
              label,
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
