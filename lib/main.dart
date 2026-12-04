import 'package:audionotebook/services/language_name_settings.dart';
import 'package:audionotebook/ui/home_page.dart';
import 'package:audionotebook/ui/settings_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logger/web.dart';

Logger logger = Logger();
final navigatorKey = GlobalKey<NavigatorState>();
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void main() => runApp(const MyApp());

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
    _loadLanguageName();
  }

  Future<void> _loadLanguageName() async {
    try {
      await languageNameSettings.load();
    } catch (error, stack) {
      logger.e(
        'Could not load language name settings',
        error: error,
        stackTrace: stack,
      );
      if (!mounted) return;
      void showError() {
        if (!mounted) return;
        scaffoldMessengerKey.currentState?.showSnackBar(
          SnackBar(content: Text('Could not load language name: $error')),
        );
      }

      if (scaffoldMessengerKey.currentState != null) {
        showError();
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) => showError());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PlatformMenuBar(
      menus: [
        PlatformMenu(
          label: 'Audio Notebook',
          menus: [
            PlatformMenuItemGroup(
              members: [
                PlatformMenuItem(
                  label: 'Settings…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.comma,
                    meta: true,
                  ),
                  onSelected: () {
                    final context = navigatorKey.currentContext;
                    if (context != null) showSettingsDialog(context);
                  },
                ),
              ],
            ),
            const PlatformProvidedMenuItem(
              type: PlatformProvidedMenuItemType.quit,
            ),
          ],
        ),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: scaffoldMessengerKey,
        title: 'Audio Notebook',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xffcf5b3b)),
          scaffoldBackgroundColor: const Color(0xfff5f0e8),
          // fontFamily: 'Georgia',
        ),
        home: const HomePage(),
      ),
    );
  }
}
