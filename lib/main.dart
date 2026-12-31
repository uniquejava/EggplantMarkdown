import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'services/persistence_store.dart';
import 'services/window_chrome.dart';
import 'state/reader_controller.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/reader_screen.dart';
import 'ui/theme/reader_theme.dart';
import 'ui/widgets/windows_title_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final reader = ReaderController(await PersistenceStore.open());
  runApp(EggplantMarkdown(controller: reader));
  await reader.initialize();
}

class EggplantMarkdown extends StatefulWidget {
  const EggplantMarkdown({
    super.key,
    required this.controller,
    this.webViewBuilder,
  });
  final ReaderController controller;
  final WidgetBuilder? webViewBuilder;
  @override
  State<EggplantMarkdown> createState() => _EggplantMarkdownState();
}

class _EggplantMarkdownState extends State<EggplantMarkdown>
    with WidgetsBindingObserver {
  ReaderController get reader => widget.controller;
  late bool _dark, _home;
  @override
  void initState() {
    super.initState();
    _dark = reader.preferences.isDark;
    _home = reader.atHome;
    unawaited(WindowChrome.syncAppearance(isDark: _dark));
    reader.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
  }

  void _changed() {
    if (_dark == reader.preferences.isDark && _home == reader.atHome) return;
    final darkChanged = _dark != reader.preferences.isDark;
    setState(() {
      _dark = reader.preferences.isDark;
      _home = reader.atHome;
    });
    if (darkChanged) {
      unawaited(WindowChrome.syncAppearance(isDark: _dark));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(reader.checkCurrentFileUpdated());
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(reader.capture());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    reader.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode = _dark ? ThemeMode.dark : ThemeMode.light;
    return ShadApp.custom(
      theme: ReaderTheme.lightShadTheme(),
      darkTheme: ReaderTheme.darkShadTheme(),
      themeMode: mode,
      appBuilder: (context) => MaterialApp(
        title: 'EggplantMarkdown',
        debugShowCheckedModeBanner: false,
        theme: ReaderTheme.lightMaterialTheme(),
        darkTheme: ReaderTheme.darkMaterialTheme(),
        themeMode: mode,
        builder: (context, child) => ShadAppBuilder(
          child: ReaderMetrics.windows
              ? WindowsFrame(home: _home, child: child!)
              : child,
        ),
        home: _home
            ? HomeScreen(controller: reader)
            : ReaderScreen(
                controller: reader,
                webViewBuilder: widget.webViewBuilder,
              ),
      ),
    );
  }
}
