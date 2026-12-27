import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../domain/link_resolver.dart';
import '../../domain/models.dart';
import '../../services/local_asset_server.dart';
import '../../state/reader_controller.dart';
import '../theme/reader_theme.dart';

class ReaderWebView extends StatefulWidget {
  const ReaderWebView({super.key, required this.controller, this.topInset = 0});
  final ReaderController controller;

  /// Height of a toolbar overlaying the top of the web view. The page reserves
  /// it as padding so the view itself never resizes when the toolbar toggles.
  final double topInset;

  @override
  State<ReaderWebView> createState() => _ReaderWebViewState();
}

class _ReaderWebViewState extends State<ReaderWebView> implements ReaderBridge {
  ReaderController get reader => widget.controller;
  late final _server = LocalAssetServer(() => reader.fs);
  late final _web = WebViewController();
  final _commands = <(int, String)>[];
  bool _ready = false, _failed = false;
  int _rendered = -1;
  double _availableWidth = 0, _screenWidth = 0, _shortestSide = 0;
  (double, double, double)? _layout;
  ReaderPreferences? _preferences;

  @override
  void initState() {
    super.initState();
    reader.bridge = this;
    _start();
  }

  Future<void> _start() async {
    try {
      await _server.start();
      if (!mounted) {
        await _server.close();
        return;
      }
      await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
      final readerUrl = _server.readerUrl.toString();
      await _web.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final url = request.url;
            if (url == 'about:blank' ||
                url == readerUrl ||
                url.startsWith('$readerUrl?') ||
                url.startsWith('$readerUrl#')) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() => _failed = true);
            }
          },
        ),
      );
      await _web.addJavaScriptChannel(
        'EggplantChannel',
        onMessageReceived: _receive,
      );
      await _web.loadRequest(_server.readerUrl);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _receive(JavaScriptMessage message) {
    if (!mounted) return;
    final data = jsonDecode(message.message) as Json;
    if (data['type'] == 'ready') {
      _ready = true;
      _rendered = -1;
      _sync();
    } else if (data['revision'] == reader.revision) {
      reader.handleMessage(data);
    }
  }

  // Coalesce layout, appearance and document changes while the shell loads.
  void _sync() {
    if (!mounted || !_ready || reader.atHome || _availableWidth <= 0) return;
    final prefs = reader.preferences;
    final layout = (_screenWidth, _availableWidth, widget.topInset);
    final opts = <String, dynamic>{
      'theme': prefs.isDark ? 'dark' : 'light',
      'fontSize': prefs.effectiveFontSize(_screenWidth),
      'maxWidth': prefs.comfortWidth && _screenWidth >= 600 && !reader.isSource
          ? 840
          : null,
      'topInset': widget.topInset,
      'gutter': _screenWidth < 600
          ? 16
          : _shortestSide < 600
          ? 20
          : _screenWidth < 1024
          ? 32
          : 48,
    };
    if (_rendered != reader.revision) {
      _rendered = reader.revision;
      opts.addAll({
        'revision': _rendered,
        'restoreState': reader.history.current?.state?.toJson(),
      });
      if (reader.isSource) {
        opts.addAll({
          'code': reader.content,
          'fileName': reader.relPath,
          'language': sourceLanguage(reader.relPath),
        });
        _send('renderSourceCode', opts);
      } else {
        opts.addAll({
          'markdown': reader.content,
          'baseUrl': _server.mediaBase(reader.relPath).toString(),
          'targetAnchor': reader.targetAnchor,
        });
        _send('renderDocument', opts);
      }
    } else if (_layout != layout || _preferences != prefs) {
      opts['resized'] = _layout != layout;
      _send('setAppearance', opts);
    }
    _layout = layout;
    _preferences = prefs;
    for (final (revision, script) in _commands) {
      if (revision == _rendered) unawaited(_web.runJavaScript(script));
    }
    _commands.clear();
  }

  void _send(String action, [Object? value]) {
    final script = 'window.EggplantBridge.$action(${jsonEncode(value)});';
    if (!_ready || _rendered != reader.revision) {
      _commands.add((reader.revision, script));
    } else {
      unawaited(_web.runJavaScript(script));
    }
  }

  @override
  void find(String action, [String? query]) => _send(action, query);

  @override
  Future<bool> scrollToHeading(String id) async {
    if (!_ready || _rendered != reader.revision) {
      _send('scrollToHeading', id);
      return true;
    }
    return await _web.runJavaScriptReturningResult(
          'window.EggplantBridge.scrollToHeading(${jsonEncode(id)})',
        ) ==
        true;
  }

  @override
  Future<ReadingState?> capture() async {
    if (!_ready || _rendered != reader.revision) return null;
    try {
      final raw = await _web.runJavaScriptReturningResult(
        'JSON.stringify(window.EggplantBridge.captureReadingState())',
      );
      final decoded = jsonDecode(raw as String);
      // Android wraps the JSON string once more than WebKit.
      return ReadingState.fromJson(
        decoded is String ? jsonDecode(decoded) : decoded,
      );
    } catch (_) {
      return null; // The last debounced snapshot survives platform teardown.
    }
  }

  @override
  void dispose() {
    if (identical(reader.bridge, this)) reader.bridge = null;
    unawaited(_server.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.readerColors;
    final size = MediaQuery.sizeOf(context);
    _screenWidth = size.width;
    _shortestSide = size.shortestSide;
    return ColoredBox(
      color: c.readerBg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _availableWidth = constraints.maxWidth;
          if (_failed) {
            return Center(
              child: Text(
                '阅读视图加载失败，请重新打开文档',
                style: TextStyle(color: c.danger),
              ),
            );
          }
          if (_rendered != reader.revision ||
              _layout != (_screenWidth, _availableWidth, widget.topInset) ||
              _preferences != reader.preferences) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
          }
          return WebViewWidget(controller: _web);
        },
      ),
    );
  }
}
