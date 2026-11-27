import 'package:flutter/material.dart';
import 'screens/editor_screen.dart';
import 'screens/library_screen.dart';
import 'screens/my_stickers_screen.dart';
import 'services/sound_library.dart';
import 'services/sticker_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SoundLibrary.i.load();
  await StickerStore.i.load();
  runApp(const StickerSonidoApp());
}

class StickerSonidoApp extends StatelessWidget {
  const StickerSonidoApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'StickerSonido',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: Brightness.dark),
        ),
        home: const Home(),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _i = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: IndexedStack(index: _i, children: const [EditorScreen(), LibraryScreen(), MyStickersScreen()]),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _i,
          onDestinationSelected: (v) => setState(() => _i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.movie_edit), label: 'Crear'),
            NavigationDestination(icon: Icon(Icons.library_music), label: 'Sonidos'),
            NavigationDestination(icon: Icon(Icons.collections), label: 'Mis stickers'),
          ],
        ),
      );
}
