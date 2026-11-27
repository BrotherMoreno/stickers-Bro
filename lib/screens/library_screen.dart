import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../services/sound_library.dart';

/// Fase 4: biblioteca de sonidos con buscador, categorías, favoritos e importación.
class LibraryScreen extends StatefulWidget {
  final bool pick; // true: al tocar "Usar" devuelve el sonido elegido
  const LibraryScreen({super.key, this.pick = false});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _player = AudioPlayer();
  String _q = '', _cat = 'Todos';
  final _lib = SoundLibrary.i;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.audio);
    final f = r?.files.single;
    if (f?.path == null) return;
    await _lib.importFile(f!.path!, f.name);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.pick ? 'Elegir sonido' : 'Biblioteca de sonidos'),
          actions: [IconButton(tooltip: 'Importar audio', icon: const Icon(Icons.upload_file), onPressed: _import)],
        ),
        body: ListenableBuilder(
          listenable: _lib,
          builder: (context, _) {
            final cats = ['Todos', 'Favoritos', ..._lib.categories];
            final items = _lib.all.where((s) {
              final okCat = _cat == 'Todos' || (_cat == 'Favoritos' ? _lib.isFav(s.id) : s.category == _cat);
              return okCat && s.name.toLowerCase().contains(_q.toLowerCase());
            }).toList();
            return Column(children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar sonido', border: OutlineInputBorder()),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final c in cats)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(label: Text(c), selected: _cat == c, onSelected: (_) => setState(() => _cat = c)),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: items.isEmpty
                    ? const Center(child: Text('No hay sonidos aquí'))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, k) {
                          final s = items[k];
                          return ListTile(
                            leading: IconButton(
                              icon: const Icon(Icons.play_circle),
                              onPressed: () async {
                                await _player.stop();
                                await _player.play(_lib.source(s));
                              },
                            ),
                            title: Text(s.name),
                            subtitle: Text(s.category),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                icon: Icon(_lib.isFav(s.id) ? Icons.star : Icons.star_border),
                                onPressed: () => _lib.toggleFav(s.id),
                              ),
                              if (widget.pick)
                                FilledButton(onPressed: () => Navigator.pop(context, s), child: const Text('Usar'))
                              else if (_lib.isImported(s))
                                IconButton(icon: const Icon(Icons.delete_outline), onPressed: () => _lib.remove(s)),
                            ]),
                          );
                        },
                      ),
              ),
            ]);
          },
        ),
      );
}
