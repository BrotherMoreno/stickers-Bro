import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../services/sticker_store.dart';

class _WebpInfo {
  final int w, h, frames, minMs, totalMs;
  final bool animated;
  const _WebpInfo(this.w, this.h, this.animated, this.frames, this.minMs, this.totalMs);
}

/// Lee la cabecera de un WebP: tamaño, si está animado, fotogramas y duración.
_WebpInfo? _parseWebp(Uint8List b) {
  if (b.length < 20 || String.fromCharCodes(b.sublist(0, 4)) != 'RIFF' || String.fromCharCodes(b.sublist(8, 12)) != 'WEBP') {
    return null;
  }
  final bd = ByteData.sublistView(b);
  var pos = 12, w = 0, h = 0, frames = 0, total = 0, minMs = 1 << 30;
  var anim = false;
  while (pos + 8 <= b.length) {
    final tag = String.fromCharCodes(b.sublist(pos, pos + 4));
    final size = bd.getUint32(pos + 4, Endian.little);
    final d = pos + 8;
    if (tag == 'VP8X' && d + 10 <= b.length) {
      anim = (b[d] & 0x02) != 0;
      w = 1 + (b[d + 4] | (b[d + 5] << 8) | (b[d + 6] << 16));
      h = 1 + (b[d + 7] | (b[d + 8] << 8) | (b[d + 9] << 16));
    } else if (tag == 'VP8 ' && w == 0 && d + 10 <= b.length) {
      w = (b[d + 6] | (b[d + 7] << 8)) & 0x3fff;
      h = (b[d + 8] | (b[d + 9] << 8)) & 0x3fff;
    } else if (tag == 'ANMF' && d + 16 <= b.length) {
      final ms = b[d + 12] | (b[d + 13] << 8) | (b[d + 14] << 16);
      frames++;
      total += ms;
      if (ms < minMs) minMs = ms;
    }
    pos = d + size + (size & 1);
  }
  return _WebpInfo(w, h, anim, frames, frames == 0 ? 0 : minMs, total);
}

/// Fase 5: stickers guardados por pack. "Agregar a WhatsApp" los instala como stickers reales
/// (API oficial de packs de WhatsApp) tras comprobar los requisitos. El sonido se envía aparte.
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

  Future<void> _showReport(String title, String report) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: SelectableText(report, style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: report)),
            child: const Text('Copiar'),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar')),
        ],
      ),
    );
  }

  /// Revisa un sticker contra los requisitos de WhatsApp para packs animados.
  Future<(String, List<String>)> _checkSticker(String name, File f) async {
    final bytes = await f.readAsBytes();
    final kb = (bytes.length / 1024).toStringAsFixed(0);
    final bad = <String>[];
    if (bytes.length > 500 * 1024) bad.add('pesa más de 500 KB');
    final info = _parseWebp(bytes);
    if (info == null) {
      bad.add('no es un WebP válido');
      return ('$name: $kb KB', bad);
    }
    if (info.w != 512 || info.h != 512) bad.add('tamaño ${info.w}x${info.h} (debe ser 512x512)');
    if (!info.animated || info.frames < 2) bad.add('no está animado (fotogramas: ${info.frames})');
    if (info.frames > 0 && info.minMs < 8) bad.add('un fotograma dura ${info.minMs} ms (mínimo 8)');
    if (info.totalMs > 10000) bad.add('dura ${(info.totalMs / 1000).toStringAsFixed(1)} s (máximo 10)');
    final tipo = info.animated ? 'animado' : 'estático';
    final seg = (info.totalMs / 1000).toStringAsFixed(1);
    return ('$name: $kb KB · ${info.w}x${info.h} · $tipo · ${info.frames} fotogramas · mín ${info.minMs} ms · total $seg s', bad);
  }

  /// Copia los archivos al almacenamiento que lee WhatsApp, los valida y prueba el proveedor nativo.
  Future<({String id, String report, bool ok})?> _prepare(String pack, List<StickerItem> items) async {
    if (items.length < 3) {
      _msg('WhatsApp pide mínimo 3 stickers por pack. Tienes ${items.length}.');
      return null;
    }
    final use = items.take(30).toList();
    final root = Directory(p.join((await getApplicationSupportDirectory()).path, 'wa'));
    final id = 'p_${pack.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
    final dir = Directory(p.join(root.path, id));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final rep = StringBuffer('Pack: $pack ($id)\nStickers: ${use.length}\n');
    var ok = true;
    final list = <Map<String, String>>[];
    for (var i = 0; i < use.length; i++) {
      final name = 's$i.webp';
      final dest = File(p.join(dir.path, name));
      await File(use[i].webp).copy(dest.path);
      list.add({'file': name, 'emoji': '😀', 'text': use[i].name});
      final (line, bad) = await _checkSticker('#${i + 1} $name', dest);
      rep.writeln(line);
      for (final b in bad) {
        rep.writeln('   ✗ $b');
        ok = false;
      }
    }

    // Icono del pack: PNG 96x96 con el primer cuadro del primer sticker.
    final bytes = await File(use.first.webp).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final src = frame.image;
    // Se reduce a mano a 96x96 (el tamaño de decodificación no se respeta en WebP animados).
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawImageRect(
      src,
      ui.Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
      const ui.Rect.fromLTWH(0, 0, 96, 96),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final small = await rec.endRecording().toImage(96, 96);
    final png = await small.toByteData(format: ui.ImageByteFormat.png);
    final tray = File(p.join(dir.path, 'tray.png'));
    await tray.writeAsBytes(png!.buffer.asUint8List());
    final pb = ByteData.sublistView(await tray.readAsBytes());
    final tw = pb.getUint32(16), th = pb.getUint32(20);
    final trayKb = ((await tray.length()) / 1024).toStringAsFixed(1);
    rep.writeln('Icono tray.png: $trayKb KB · ${tw}x$th');
    if (tw != 96 || th != 96) {
      rep.writeln('   ✗ el icono debe ser 96x96');
      ok = false;
    }
    if (await tray.length() > 50 * 1024) {
      rep.writeln('   ✗ el icono pesa más de 50 KB');
      ok = false;
    }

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

    // Pruebas del proveedor nativo desde la propia app (lo mismo que hará WhatsApp).
    rep.writeln('\n-- Proveedor nativo --');
    try {
      final native = await _ch.invokeMethod<String>('diagnose') ?? '';
      rep.write(native);
      if (native.contains('ERROR')) ok = false;
    } catch (e) {
      rep.writeln('ERROR: diagnóstico nativo no disponible ($e)');
      ok = false;
    }
    return (id: id, report: rep.toString(), ok: ok);
  }

  Future<void> _addToWhatsApp(String pack, List<StickerItem> items) async {
    try {
      final r = await _prepare(pack, items);
      if (r == null) return;
      if (!r.ok) {
        await _showReport('WhatsApp rechazaría este pack', r.report);
        return;
      }
      await _ch.invokeMethod('addPack', {'id': r.id, 'name': pack});
    } on PlatformException catch (e) {
      _msg(e.message ?? 'No se pudo abrir WhatsApp');
    } catch (e) {
      _msg('Error: $e');
    }
  }

  Future<void> _diagnose(String pack, List<StickerItem> items) async {
    try {
      final r = await _prepare(pack, items);
      if (r == null) return;
      await _showReport(r.ok ? 'Diagnóstico: todo en orden' : 'Diagnóstico: hay problemas', r.report);
    } catch (e) {
      await _showReport('Diagnóstico: error', '$e');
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
                      child: Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          FilledButton.icon(
                            icon: const Icon(Icons.add_reaction),
                            label: const Text('Agregar pack a WhatsApp (stickers)'),
                            onPressed: () => _addToWhatsApp(e.key, e.value),
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.bug_report_outlined),
                            label: const Text('Diagnóstico'),
                            onPressed: () => _diagnose(e.key, e.value),
                          ),
                        ],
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