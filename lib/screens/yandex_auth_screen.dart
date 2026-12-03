import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/yandex_auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/terminal_button.dart';

/// Yandex OAuth implicit-flow screen.
class YandexAuthScreen extends StatefulWidget {
  const YandexAuthScreen({super.key});

  @override
  State<YandexAuthScreen> createState() => _YandexAuthScreenState();
}

class _YandexAuthScreenState extends State<YandexAuthScreen> {
  static const String _authUrl =
      'https://oauth.yandex.ru/authorize?response_type=token&client_id=23cabbbdc6cd418abb4b39c32c41195d';

  late final WebViewController _controller;
  int _progress = 0;
  bool _loading = true;
  bool _tokenHandled = false;
  bool _backgroundApplied = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (!mounted) return;
            setState(() {
              _progress = progress;
              _loading = progress < 100;
            });
          },
          onPageStarted: (String url) {
            unawaited(_handleUrl(url));
          },
          onPageFinished: (String url) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _progress = 100;
            });
            unawaited(_handleUrl(url));
            unawaited(_inspectCurrentLocation());
          },
          onUrlChange: (UrlChange change) {
            unawaited(_handleUrl(change.url));
          },
          onNavigationRequest: (NavigationRequest request) {
            if (_extractToken(request.url) != null) {
              unawaited(_handleUrl(request.url));
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (WebResourceError error) {
            if (!mounted || !(error.isForMainFrame ?? true)) return;
            setState(() {
              _loading = false;
              _error = error.description;
            });
          },
        ),
      )
      ..loadRequest(Uri.parse(_authUrl));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backgroundApplied) return;
    _backgroundApplied = true;
    unawaited(
      _controller.setBackgroundColor(Theme.of(context).scaffoldBackgroundColor),
    );
  }

  Future<void> _inspectCurrentLocation() async {
    if (_tokenHandled) return;
    try {
      final Object result = await _controller.runJavaScriptReturningResult(
        'window.location.href',
      );
      final String raw = result.toString().replaceAll('"', '');
      await _handleUrl(raw);
    } catch (_) {
      // URL observation through NavigationDelegate is the primary path.
    }
  }

  Future<void> _handleUrl(String? url) async {
    if (url == null || _tokenHandled) return;

    final String? token = _extractToken(url);
    if (token == null) {
      final String? oauthError = _extractValue(url, 'error');
      if (oauthError != null && mounted) {
        setState(() {
          _error = 'OAUTH ERROR // $oauthError';
          _loading = false;
        });
      }
      return;
    }

    _tokenHandled = true;
    try {
      await YandexAuthService.instance.saveToken(token);
      if (!mounted) return;
      Navigator.of(context).pop(token);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'TOKEN STORAGE FAILED // $error';
        _tokenHandled = false;
      });
    }
  }

  String? _extractToken(String url) {
    if (!url.contains('access_token=')) return null;

    final Uri? uri = Uri.tryParse(url);
    if (uri != null) {
      final Map<String, String> query = <String, String>{
        ...uri.queryParameters,
      };
      if (uri.fragment.isNotEmpty) {
        try {
          query.addAll(Uri.splitQueryString(uri.fragment));
        } on FormatException {
          // Fall through to the regex below.
        }
      }
      final String? token = query['access_token'];
      if (token != null && token.trim().isNotEmpty) return token.trim();
    }

    final RegExpMatch? match = RegExp(
      r'access_token=([^&#]+)',
    ).firstMatch(url);
    if (match == null) return null;
    final String raw = Uri.decodeComponent(match.group(1) ?? '');
    return raw.trim().isEmpty ? null : raw.trim();
  }

  String? _extractValue(String url, String key) {
    final Uri? uri = Uri.tryParse(url);
    if (uri != null) {
      if (uri.queryParameters[key] != null) return uri.queryParameters[key];
      if (uri.fragment.isNotEmpty) {
        try {
          final Map<String, String> fragment = Uri.splitQueryString(
            uri.fragment,
          );
          if (fragment[key] != null) return fragment[key];
        } on FormatException {
          // Ignore malformed fragments.
        }
      }
    }

    final RegExpMatch? match = RegExp(
      '$key=([^&#]+)',
    ).firstMatch(url);
    if (match == null) return null;
    return Uri.decodeComponent(match.group(1) ?? '');
  }

  void _retry() {
    setState(() {
      _error = null;
      _loading = true;
      _progress = 0;
    });
    unawaited(_controller.loadRequest(Uri.parse(_authUrl)));
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Row(
                children: <Widget>[
                  TerminalIconButton(
                    icon: Icons.arrow_back,
                    tooltip: 'Cancel authorization',
                    size: 36,
                    iconSize: 18,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'YANDEX // AUTH',
                          style: AppType.pixel(
                            size: 30,
                            height: 0.95,
                            color: colors.textPrimary,
                            letterSpacing: 1.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'MUSIC IMPORT / OAUTH',
                          style: AppType.mono(
                            size: 7,
                            color: colors.accentPink.withValues(alpha: 0.7),
                            letterSpacing: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${_progress.clamp(0, 100)}%',
                    style: AppType.mono(
                      size: 8,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (_loading)
              LinearProgressIndicator(
                value: _progress <= 0 ? null : _progress / 100,
                minHeight: 2,
                color: colors.accentCyan,
                backgroundColor: colors.accentCyan.withValues(alpha: 0.08),
              ),
            if (_error != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                color: colors.bgOverlay,
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _error!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(
                          size: 8,
                          color: colors.accentPink,
                        ),
                      ),
                    ),
                    TerminalButton(
                      label: '[ RETRY ]',
                      compact: true,
                      onPressed: _retry,
                    ),
                  ],
                ),
              ),
            Expanded(
              child: ClipRect(
                child: WebViewWidget(controller: _controller),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
