import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../services/sticker_store.dart';

/// Fase 5: stickers guardados por pack, con vista previa del sonido y envío.
class MyStickersScreen extends StatefulWidget {
  const MyStickersScreen({super.key});
  @override
  State<MyStickersScreen> createState() => _MyStickersScreenState();
}

class _MyStickersScreenState extends State<MyStickersScreen> {
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _share(StickerItem s, String what) async {
    switch (what) {
      case 'sticker':
        await Share.shareXFiles([
          XFile(s.webp, mimeType: 'image/webp'),
          if (s.audio != null) XFile(s.audio!, mimeType: 'audio/mp4'),
        ]);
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
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.share),
                        label: const Text('Compartir pack'),
                        onPressed: () => Share.shareXFiles([for (final s in e.value) XFile(s.webp, mimeType: 'image/webp')]),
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
                            onSelected: (v) => _share(s, v),
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'sticker', child: Text(s.audio != null ? 'Compartir sticker + audio' : 'Compartir sticker')),
                              if (s.video != null) const PopupMenuItem(value: 'video', child: Text('Compartir video con sonido')),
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
