import 'package:audionotebook/ui/home_page.dart';
import 'package:audionotebook/ui/settings_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:logger/web.dart';

Logger logger = Logger();
final navigatorKey = GlobalKey<NavigatorState>();

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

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
