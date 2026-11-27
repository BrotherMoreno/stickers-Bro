import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';
import '../services/ffmpeg_service.dart';
import '../services/sound_library.dart';
import '../services/sticker_store.dart';
import 'library_screen.dart';

/// Fases 1-3: recorte, cuadro 512x512, texto, audio (grabar/importar/biblioteca) y exportación.
class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key});
  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  static const maxDur = 10.0;
  final _picker = ImagePicker();
  final _player = AudioPlayer();
  final _rec = AudioRecorder();
  final _text = TextEditingController();
  final _pack = TextEditingController(text: 'Mis stickers');
  VideoPlayerController? _vc;
  String? _videoPath, _audioPath, _audioName;
  double _videoDur = 0, _audioDur = 0, _audioStart = 0, _volume = 1;
  RangeValues _range = const RangeValues(0, 5);
  bool _keepOriginal = true, _alsoVideo = false, _recording = false, _busy = false;
  double _progress = 0;
  String _stage = '';
  Timer? _stop;

  double get _dur => _range.end - _range.start;

  @override
  void dispose() {
    _stop?.cancel();
    _vc?.dispose();
    _player.dispose();
    _rec.dispose();
    _text.dispose();
    _pack.dispose();
    super.dispose();
  }

  void _msg(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _pickVideo() async {
    final x = await _picker.pickVideo(source: ImageSource.gallery);
    if (x == null) return;
    await _vc?.dispose();
    final c = VideoPlayerController.file(File(x.path));
    await c.initialize();
    final d = c.value.duration.inMilliseconds / 1000;
    setState(() {
      _vc = c;
      _videoPath = x.path;
      _videoDur = d;
      _range = RangeValues(0, d < maxDur ? d : maxDur);
    });
  }

  void _onRange(RangeValues v) {
    var s = v.start, e = v.end;
    if (e - s > maxDur) {
      if (s != _range.start) {
        e = s + maxDur;
      } else {
        s = e - maxDur;
      }
    }
    setState(() => _range = RangeValues(s, e));
  }

  Future<void> _setAudio(String path, String name) async {
    await _player.setSource(DeviceFileSource(path));
    final d = await _player.getDuration();
    setState(() {
      _audioPath = path;
      _audioName = name;
      _audioStart = 0;
      _audioDur = (d?.inMilliseconds ?? 0) / 1000;
    });
  }

  Future<void> _fromLibrary() async {
    final s = await Navigator.push<SoundItem>(
        context, MaterialPageRoute(builder: (_) => const LibraryScreen(pick: true)));
    if (s == null) return;
    await _setAudio(await SoundLibrary.i.filePath(s), s.name);
  }

  Future<void> _importAudio() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.audio);
    final f = r?.files.single;
    if (f?.path == null) return;
    await _setAudio(f!.path!, f.name);
  }

  Future<void> _toggleRec() async {
    if (_recording) {
      final path = await _rec.stop();
      setState(() => _recording = false);
      if (path != null) await _setAudio(path, 'Mi grabación');
      return;
    }
    if (!await _rec.hasPermission()) {
      _msg('Permiso de micrófono denegado');
      return;
    }
    final dir = await getTemporaryDirectory();
    await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc),
        path: p.join(dir.path, 'rec_${DateTime.now().millisecondsSinceEpoch}.m4a'));
    setState(() => _recording = true);
  }

  Future<void> _preview() async {
    final c = _vc;
    if (c == null) return;
    _stop?.cancel();
    await _player.stop();
    await c.seekTo(Duration(milliseconds: (_range.start * 1000).round()));
    await c.setVolume(_keepOriginal ? 1 : 0);
    await c.play();
    if (_audioPath != null) {
      await _player.setVolume(_volume);
      await _player.play(DeviceFileSource(_audioPath!),
          position: Duration(milliseconds: (_audioStart * 1000).round()));
    }
    _stop = Timer(Duration(milliseconds: (_dur * 1000).round()), () {
      c.pause();
      _player.stop();
    });
  }

  Future<void> _create() async {
    if (_videoPath == null) return _msg('Elige un video primero');
    if (_dur < 0.5) return _msg('El clip debe durar al menos 0.5 s');
    final t = _text.text.trim();
    final e = EditParams(
      videoPath: _videoPath!,
      start: _range.start,
      duration: _dur,
      text: t.isEmpty ? null : t,
      audioPath: _audioPath,
      audioStart: _audioStart,
      keepOriginalAudio: _keepOriginal,
      volume: _volume,
    );
    setState(() {
      _busy = true;
      _progress = 0;
      _stage = 'Preparando…';
    });
    double wp = 0, ap = 0;
    void tick(String stage) {
      if (!mounted) return;
      final v = 0.9 * wp + 0.1 * ap;
      setState(() {
        if (v > _progress) _progress = v; // el avance nunca retrocede
        _stage = stage;
      });
    }

    try {
      // WebP y audio se procesan al mismo tiempo para ahorrar tiempo.
      final (webp, audio) = await (
        FfmpegService.exportWebp(e, onProgress: (v, label) {
          wp = v;
          tick(label);
        }),
        FfmpegService.exportAudio(e, onProgress: (v) {
          ap = v;
          tick(_stage);
        }),
      ).wait;
      if (webp == null) return _msg('No se pudo convertir el video');
      String? video;
      if (_alsoVideo) {
        if (mounted) setState(() => _stage = 'Creando video con sonido');
        video = await FfmpegService.exportVideo(e, audio, onProgress: (v) {
          if (mounted) setState(() => _progress = 0.9 + 0.1 * v);
        });
      }
      if (mounted) setState(() => _progress = 1);
      final pack = _pack.text.trim().isEmpty ? 'Mis stickers' : _pack.text.trim();
      await StickerStore.i.add(StickerItem(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: t.isEmpty ? 'Sticker ${p.basenameWithoutExtension(webp.path).substring(3)}' : t,
        pack: pack,
        webp: webp.path,
        audio: audio,
        video: video,
      ));
      _msg(webp.fits
          ? 'Sticker creado. Búscalo en "Mis stickers"'
          : 'Creado, pero pesa más de 500 KB: acorta el clip para que WhatsApp lo acepte');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _previewBox() {
    final c = _vc;
    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: Colors.black,
          child: c == null
              ? Center(
                  child: FilledButton.icon(
                      onPressed: _pickVideo, icon: const Icon(Icons.video_library), label: const Text('Elegir video')))
              : Stack(fit: StackFit.expand, children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(width: c.value.size.width, height: c.value.size.height, child: VideoPlayer(c)),
                  ),
                  if (_text.text.trim().isNotEmpty)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(_text.text,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                                shadows: [Shadow(blurRadius: 4, color: Colors.black)])),
                      ),
                    ),
                ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasVideo = _vc != null;
    return ListView(padding: const EdgeInsets.all(16), children: [
      _previewBox(),
      const SizedBox(height: 8),
      if (hasVideo) ...[
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _pickVideo, icon: const Icon(Icons.swap_horiz), label: const Text('Cambiar video'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(onPressed: _preview, icon: const Icon(Icons.play_arrow), label: const Text('Vista previa'))),
        ]),
        const SizedBox(height: 8),
        Text('Recorte: ${_range.start.toStringAsFixed(1)} s → ${_range.end.toStringAsFixed(1)} s  (${_dur.toStringAsFixed(1)} s, máx. 10 s)'),
        RangeSlider(values: _range, min: 0, max: _videoDur, onChanged: _onRange),
      ],
      const SizedBox(height: 8),
      TextField(
        controller: _text,
        decoration: const InputDecoration(labelText: 'Texto sobre el sticker (opcional)', border: OutlineInputBorder()),
        onChanged: (_) => setState(() {}),
      ),
      const Divider(height: 32),
      Text('Sonido', style: Theme.of(context).textTheme.titleMedium),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Conservar audio original del video'),
        value: _keepOriginal,
        onChanged: (v) => setState(() => _keepOriginal = v),
      ),
      Wrap(spacing: 8, children: [
        ActionChip(avatar: const Icon(Icons.library_music), label: const Text('Biblioteca'), onPressed: _fromLibrary),
        ActionChip(avatar: const Icon(Icons.audio_file), label: const Text('Importar'), onPressed: _importAudio),
        ActionChip(
            avatar: Icon(_recording ? Icons.stop : Icons.mic, color: _recording ? Colors.red : null),
            label: Text(_recording ? 'Detener' : 'Grabar voz'),
            onPressed: _toggleRec),
      ]),
      if (_audioPath != null) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.graphic_eq),
          title: Text(_audioName ?? 'Audio'),
          trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _audioPath = null)),
        ),
        if (_audioDur > _dur) ...[
          Text('Inicio del sonido: ${_audioStart.toStringAsFixed(1)} s'),
          Slider(value: _audioStart.clamp(0, _audioDur - _dur), min: 0, max: _audioDur - _dur, onChanged: (v) => setState(() => _audioStart = v)),
        ],
        Text('Volumen: ${(_volume * 100).round()}%'),
        Slider(value: _volume, min: 0, max: 2, onChanged: (v) => setState(() => _volume = v)),
      ],
      const Divider(height: 32),
      TextField(controller: _pack, decoration: const InputDecoration(labelText: 'Pack', border: OutlineInputBorder())),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Crear también video con sonido (respaldo)'),
        value: _alsoVideo,
        onChanged: (v) => setState(() => _alsoVideo = v ?? true),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: _busy ? null : _create,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.auto_awesome),
        label: Text(_busy ? 'Procesando… ${(_progress * 100).round()}%' : 'Crear sticker'),
      ),
      if (_busy) ...[
        const SizedBox(height: 12),
        LinearProgressIndicator(value: _progress, minHeight: 10, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 6),
        Text('${(_progress * 100).round()}% · $_stage', textAlign: TextAlign.center),
      ],
    ]);
  }
}
