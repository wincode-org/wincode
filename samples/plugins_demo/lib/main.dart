import 'dart:typed_data';

import 'package:demo_assets/demo_assets.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const PluginsDemo());

/// Shows one value from each plugin, so that a device test can read them: the documents folder (path_provider, which
/// runs a native build hook), a number that survives a relaunch (shared_preferences), the version and build number the
/// device sees (package_info_plus), a link that opens in the browser (url_launcher), the local plugin's catalog image,
/// and the address the app was opened with through its own scheme (`pluginsdemo://...`).
class PluginsDemo extends StatelessWidget {
  const PluginsDemo({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Plugins Demo',
    theme: ThemeData(colorSchemeSeed: const Color(0xFF336699)),
    darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF336699), brightness: Brightness.dark),
    // Every route is this page: a link through the app's scheme arrives as a route (FlutterDeepLinkingEnabled).
    onGenerateRoute: (settings) =>
        MaterialPageRoute<void>(builder: (_) => DemoPage(openedWith: settings.name == '/' ? null : settings.name)),
  );
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key, this.openedWith});

  /// The route that the app was opened with through its scheme, or null.
  final String? openedWith;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  static const _countKey = 'count';
  String? _documents;
  int? _count;
  String? _version;
  Uint8List? _light;
  Uint8List? _dark;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final documents = await getApplicationDocumentsDirectory();
    final preferences = await SharedPreferences.getInstance();
    final info = await PackageInfo.fromPlatform();
    final light = await DemoAssets.image(dark: false);
    final dark = await DemoAssets.image(dark: true);
    if (!mounted) return;
    setState(() {
      _documents = documents.path;
      _count = preferences.getInt(_countKey) ?? 0;
      _version = '${info.version} (${info.buildNumber})';
      _light = light;
      _dark = dark;
    });
  }

  Future<void> _increment() async {
    final preferences = await SharedPreferences.getInstance();
    final next = (preferences.getInt(_countKey) ?? 0) + 1;
    await preferences.setInt(_countKey, next);
    setState(() => _count = next);
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String? value) => ListTile(title: Text(label), subtitle: Text(value ?? '…'));
    Widget image(Uint8List? png) => png == null ? const Text('no image') : Image.memory(png, width: 48, height: 48);
    return Scaffold(
      appBar: AppBar(title: const Text('Plugins Demo')),
      body: ListView(
        children: [
          row('Version and build', _version),
          row('Documents folder', _documents),
          row('Stored number (kept across launches)', _count?.toString()),
          ListTile(
            title: const Text('The local plugin\'s image, light and dark'),
            subtitle: Row(children: [image(_light), const SizedBox(width: 16), image(_dark)]),
          ),
          row('Opened with', widget.openedWith ?? 'not opened through pluginsdemo://'),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              children: [
                FilledButton(onPressed: _increment, child: const Text('Add one')),
                OutlinedButton(
                  onPressed: () => launchUrl(Uri.parse('https://example.com/'), mode: LaunchMode.externalApplication),
                  child: const Text('Open example.com'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
