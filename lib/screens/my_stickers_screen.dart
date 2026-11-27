import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/sticker_store.dart';

/// Fase 5: stickers guardados por pack. "Agregar a WhatsApp" los instala como stickers reales
/// (API oficial de packs de WhatsApp). El sonido se envía aparte como audio.
class MyStickersScreen extends StatefulWidget {
  const MyStickersScreen({super.key});
  @override
  State<MyStickersScreen> createState() => _MyStickersScreenState();
}

class _MyStickersScreenState extends State<MyStickersScreen> {
  static const _ch = MethodChannel('stickersonido/whatsapp');
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  void _msg(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _addToWhatsApp(String pack, List<StickerItem> items) async {
    try {
      final ok = <StickerItem>[];
      for (final s in items) {
        if (await File(s.webp).length() <= 500 * 1024) ok.add(s);
      }
      if (ok.length < 3) {
        _msg('WhatsApp pide mínimo 3 stickers (de hasta 500 KB) por pack. Tienes ${ok.length}.');
        return;
      }
      final use = ok.take(30).toList();
      final root = Directory(p.join((await getApplicationSupportDirectory()).path, 'wa'));
      final id = 'p_${pack.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
      final dir = Directory(p.join(root.path, id));
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);

      final list = <Map<String, String>>[];
      for (var i = 0; i < use.length; i++) {
        final name = 's$i.webp';
        await File(use[i].webp).copy(p.join(dir.path, name));
        list.add({'file': name, 'emoji': '😀', 'text': use[i].name});
      }

      // Icono del pack: PNG 96x96 con el primer cuadro del primer sticker.
      final bytes = await File(use.first.webp).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 96, targetHeight: 96);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      await File(p.join(dir.path, 'tray.png')).writeAsBytes(png!.buffer.asUint8List());

      // packs.json lo lee el ContentProvider nativo (conserva los otros packs).
      final jf = File(p.join(root.path, 'packs.json'));
      final packs = <Map<String, dynamic>>[];
      if (await jf.exists()) {
        for (final e in jsonDecode(await jf.readAsString()) as List) {
          if (e['id'] != id) packs.add(Map<String, dynamic>.from(e));
        }
      }
      packs.add({
        'id': id,
        'name': pack,
        'publisher': 'StickerSonido',
        'tray': 'tray.png',
        'version': DateTime.now().millisecondsSinceEpoch.toString(),
        'stickers': list,
      });
      await jf.writeAsString(jsonEncode(packs));

      await _ch.invokeMethod('addPack', {'id': id, 'name': pack});
    } on PlatformException catch (e) {
      _msg(e.message ?? 'No se pudo abrir WhatsApp');
    } catch (e) {
      _msg('Error: $e');
    }
  }

  Future<void> _menu(StickerItem s, String what) async {
    switch (what) {
      case 'audio':
        await Share.shareXFiles([XFile(s.audio!, mimeType: 'audio/mp4')]);
      case 'img':
        await Share.shareXFiles([XFile(s.webp, mimeType: 'image/webp')]);
      case 'video':
        await Share.shareXFiles([XFile(s.video!, mimeType: 'video/mp4')]);
      case 'delete':
        await StickerStore.i.remove(s);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Mis stickers')),
        body: ListenableBuilder(
          listenable: StickerStore.i,
          builder: (context, _) {
            final packs = StickerStore.i.byPack;
            if (packs.isEmpty) return const Center(child: Text('Aún no has creado stickers'));
            return ListView(children: [
              for (final e in packs.entries)
                ExpansionTile(
                  initiallyExpanded: true,
                  title: Text('${e.key} (${e.value.length})'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: FilledButton.icon(
                        icon: const Icon(Icons.add_reaction),
                        label: const Text('Agregar pack a WhatsApp (stickers)'),
                        onPressed: () => _addToWhatsApp(e.key, e.value),
                      ),
                    ),
                    for (final s in e.value)
                      ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(File(s.webp), width: 56, height: 56, fit: BoxFit.cover),
                        ),
                        title: Text(s.name),
                        subtitle: Text(s.audio != null ? 'Con sonido' : 'Sin sonido'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (s.audio != null)
                            IconButton(
                              icon: const Icon(Icons.volume_up),
                              onPressed: () async {
                                await _player.stop();
                                await _player.play(DeviceFileSource(s.audio!));
                              },
                            ),
                          PopupMenuButton<String>(
                            onSelected: (v) => _menu(s, v),
                            itemBuilder: (_) => [
                              if (s.audio != null) const PopupMenuItem(value: 'audio', child: Text('Enviar sonido (audio)')),
                              const PopupMenuItem(value: 'img', child: Text('Enviar como imagen')),
                              if (s.video != null) const PopupMenuItem(value: 'video', child: Text('Enviar video con sonido')),
                              const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                            ],
                          ),
                        ]),
                      ),
                  ],
                ),
            ]);
          },
        ),
      );
}
