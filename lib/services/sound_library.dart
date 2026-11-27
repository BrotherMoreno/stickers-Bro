import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoundItem {
  final String id, name, category, path; // path: asset relativo a assets/ o ruta de archivo
  final bool isAsset;
  const SoundItem(this.id, this.name, this.category, this.path, {this.isAsset = false});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'category': category, 'path': path};
  factory SoundItem.fromJson(Map<String, dynamic> j) =>
      SoundItem(j['id'], j['name'], j['category'], j['path']);
}

/// Fase 4: biblioteca de sonidos (propios, libres de derechos) + importados + favoritos.
class SoundLibrary extends ChangeNotifier {
  SoundLibrary._();
  static final i = SoundLibrary._();

  static const _builtIn = <SoundItem>[
    SoundItem('b_boing', 'Boing', 'Divertidos', 'sounds/boing.wav', isAsset: true),
    SoundItem('b_burbuja', 'Burbuja', 'Divertidos', 'sounds/burbuja.wav', isAsset: true),
    SoundItem('b_pop', 'Pop', 'Divertidos', 'sounds/pop.wav', isAsset: true),
    SoundItem('b_tada', 'Tadá', 'Divertidos', 'sounds/tada.wav', isAsset: true),
    SoundItem('b_moneda', 'Moneda', 'Divertidos', 'sounds/moneda.wav', isAsset: true),
    SoundItem('b_whoosh', 'Whoosh', 'Efectos', 'sounds/whoosh.wav', isAsset: true),
    SoundItem('b_golpe', 'Golpe', 'Efectos', 'sounds/golpe.wav', isAsset: true),
    SoundItem('b_laser', 'Láser', 'Efectos', 'sounds/laser.wav', isAsset: true),
    SoundItem('b_aplausos', 'Aplausos', 'Efectos', 'sounds/aplausos.wav', isAsset: true),
    SoundItem('b_bip', 'Bip', 'Alertas', 'sounds/bip.wav', isAsset: true),
    SoundItem('b_alerta', 'Alerta', 'Alertas', 'sounds/alerta.wav', isAsset: true),
    SoundItem('b_sirena', 'Sirena', 'Alertas', 'sounds/sirena.wav', isAsset: true),
  ];

  final List<SoundItem> _imported = [];
  final Set<String> _favs = {};

  List<SoundItem> get all => [..._builtIn, ..._imported];
  List<String> get categories => {...all.map((s) => s.category)}.toList();
  bool isImported(SoundItem s) => _imported.any((x) => x.id == s.id);
  bool isFav(String id) => _favs.contains(id);

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    _favs.addAll(sp.getStringList('fav_sounds') ?? []);
    for (final raw in sp.getStringList('imported_sounds') ?? []) {
      final s = SoundItem.fromJson(jsonDecode(raw));
      if (await File(s.path).exists()) _imported.add(s);
    }
  }

  Future<void> _save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList('fav_sounds', _favs.toList());
    await sp.setStringList('imported_sounds', _imported.map((s) => jsonEncode(s.toJson())).toList());
    notifyListeners();
  }

  Future<void> toggleFav(String id) async {
    _favs.contains(id) ? _favs.remove(id) : _favs.add(id);
    await _save();
  }

  Future<void> importFile(String path, String name) async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'sounds'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final id = 'i_${DateTime.now().millisecondsSinceEpoch}';
    final dest = p.join(dir.path, '$id${p.extension(path)}');
    await File(path).copy(dest);
    _imported.add(SoundItem(id, p.basenameWithoutExtension(name), 'Importados', dest));
    await _save();
  }

  Future<void> remove(SoundItem s) async {
    _imported.removeWhere((x) => x.id == s.id);
    _favs.remove(s.id);
    try {
      await File(s.path).delete();
    } catch (_) {}
    await _save();
  }

  Source source(SoundItem s) => s.isAsset ? AssetSource(s.path) : DeviceFileSource(s.path);

  /// Ruta real en disco (los assets se copian a la carpeta temporal para usarlos con FFmpeg).
  Future<String> filePath(SoundItem s) async {
    if (!s.isAsset) return s.path;
    final tmp = await getTemporaryDirectory();
    final f = File(p.join(tmp.path, p.basename(s.path)));
    if (!await f.exists()) {
      final d = await rootBundle.load('assets/${s.path}');
      await f.writeAsBytes(d.buffer.asUint8List());
    }
    return f.path;
  }
}
