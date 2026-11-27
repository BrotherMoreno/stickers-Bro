import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StickerItem {
  final String id, name, pack, webp;
  final String? audio, video;
  const StickerItem({required this.id, required this.name, required this.pack, required this.webp, this.audio, this.video});

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'pack': pack, 'webp': webp, 'audio': audio, 'video': video};
  factory StickerItem.fromJson(Map<String, dynamic> j) => StickerItem(
      id: j['id'], name: j['name'], pack: j['pack'], webp: j['webp'], audio: j['audio'], video: j['video']);
}

/// Fase 5: stickers creados, organizados por pack (almacenamiento local).
class StickerStore extends ChangeNotifier {
  StickerStore._();
  static final i = StickerStore._();
  final List<StickerItem> _items = [];

  Map<String, List<StickerItem>> get byPack {
    final m = <String, List<StickerItem>>{};
    for (final s in _items.reversed) {
      m.putIfAbsent(s.pack, () => []).add(s);
    }
    return m;
  }

  Future<void> load() async {
    final sp = await SharedPreferences.getInstance();
    for (final raw in sp.getStringList('stickers') ?? []) {
      final s = StickerItem.fromJson(jsonDecode(raw));
      if (await File(s.webp).exists()) _items.add(s);
    }
  }

  Future<void> _save() async {
    final sp = await SharedPreferences.getInstance();
    await sp.setStringList('stickers', _items.map((s) => jsonEncode(s.toJson())).toList());
    notifyListeners();
  }

  Future<void> add(StickerItem s) async {
    _items.add(s);
    await _save();
  }

  Future<void> remove(StickerItem s) async {
    _items.removeWhere((x) => x.id == s.id);
    for (final path in [s.webp, s.audio, s.video]) {
      if (path == null) continue;
      try {
        await File(path).delete();
      } catch (_) {}
    }
    await _save();
  }
}
