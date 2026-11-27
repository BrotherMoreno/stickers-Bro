import 'dart:async';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class EditParams {
  final String videoPath;
  final double start, duration, audioStart, volume;
  final String? text, audioPath;
  final bool keepOriginalAudio;
  const EditParams({
    required this.videoPath,
    required this.start,
    required this.duration,
    this.text,
    this.audioPath,
    this.audioStart = 0,
    this.keepOriginalAudio = true,
    this.volume = 1,
  });
}

typedef Progress = void Function(double value, String label);

/// Conversión a sticker animado (WebP 512x512 <= 500 KB), audio y video de respaldo.
/// Optimizado: pocos reintentos, método WebP rápido, WebP y audio en paralelo y progreso en vivo.
class FfmpegService {
  static const maxBytes = 500 * 1024;
  // (fps, calidad) de más a menos pesado; casi siempre alcanza con el primero.
  static const _tries = [(12, 50), (10, 38), (10, 28), (8, 20)];

  static String get _font => Platform.isIOS
      ? '/System/Library/Fonts/Supplemental/Arial.ttf'
      : '/system/fonts/Roboto-Regular.ttf';

  static Future<Directory> _dir() async {
    final d = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'stickers'));
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _name(String ext) => 'st_${DateTime.now().millisecondsSinceEpoch}.$ext';

  static String _vf(String? text, int fps) {
    final f = <String>[
      'crop=min(iw\\,ih):min(iw\\,ih)',
      'scale=512:512:flags=fast_bilinear',
      'fps=$fps',
    ];
    if (text != null && text.isNotEmpty) {
      final t = text.replaceAll(RegExp(r"[\\':,%;\[\]]"), '');
      f.add("drawtext=fontfile=$_font:text='$t':fontcolor=white:fontsize=44:"
          "borderw=3:bordercolor=black:x=(w-text_w)/2:y=h-text_h-24");
    }
    return f.join(',');
  }

  /// Ejecuta FFmpeg en segundo plano y reporta el avance (0..1) según el tiempo procesado.
  static Future<bool> _run(List<String> args, {double seconds = 0, void Function(double)? onProgress}) async {
    final done = Completer<bool>();
    await FFmpegKit.executeWithArgumentsAsync(
      args,
      (session) async {
        final ok = ReturnCode.isSuccess(await session.getReturnCode());
        if (!done.isCompleted) done.complete(ok);
      },
      null,
      (stat) {
        if (onProgress != null && seconds > 0) {
          onProgress(((stat.getTime() / 1000) / seconds).clamp(0.0, 1.0).toDouble());
        }
      },
    );
    return done.future;
  }

  static Future<bool> _hasAudio(String path) async {
    final s = await FFprobeKit.getMediaInformation(path);
    final streams = s.getMediaInformation()?.getStreams() ?? [];
    return streams.any((x) => x.getType() == 'audio');
  }

  /// Sticker animado. Baja calidad/fps solo si hace falta para entrar en 500 KB.
  static Future<({String path, bool fits})?> exportWebp(EditParams e, {Progress? onProgress}) async {
    final out = p.join((await _dir()).path, _name('webp'));
    for (var i = 0; i < _tries.length; i++) {
      final (fps, q) = _tries[i];
      final label = i == 0 ? 'Creando sticker' : 'Reduciendo peso (intento ${i + 1}/${_tries.length})';
      final ok = await _run([
        '-y', '-threads', '0', '-ss', '${e.start}', '-t', '${e.duration}', '-i', e.videoPath,
        '-vf', _vf(e.text, fps), '-an',
        '-vcodec', 'libwebp', '-lossless', '0', '-q:v', '$q',
        '-compression_level', '3', '-loop', '0', '-preset', 'default', out,
      ], seconds: e.duration, onProgress: (v) => onProgress?.call(v, label));
      if (!ok) return null;
      if (await File(out).length() <= maxBytes) {
        onProgress?.call(1, label);
        return (path: out, fits: true);
      }
    }
    return (path: out, fits: false);
  }

  /// Audio final (original y/o sonido externo, mezclados). null si no hay audio.
  static Future<String?> exportAudio(EditParams e, {void Function(double)? onProgress}) async {
    final orig = e.keepOriginalAudio && await _hasAudio(e.videoPath);
    final ext = e.audioPath != null;
    if (!orig && !ext) {
      onProgress?.call(1);
      return null;
    }
    final out = p.join((await _dir()).path, _name('m4a'));
    final d = '${e.duration}';
    final args = <String>['-y', '-ss', '${e.start}', '-t', d, '-i', e.videoPath];
    if (ext) args.addAll(['-ss', '${e.audioStart}', '-i', e.audioPath!]);
    if (orig && ext) {
      args.addAll([
        '-filter_complex',
        '[1:a]volume=${e.volume}[a1];[0:a][a1]amix=inputs=2:duration=longest[a]',
        '-map', '[a]',
      ]);
    } else if (ext) {
      args.addAll(['-map', '1:a', '-af', 'volume=${e.volume}']);
    } else {
      args.addAll(['-map', '0:a']);
    }
    args.addAll(['-vn', '-t', d, '-c:a', 'aac', '-b:a', '96k', out]);
    final ok = await _run(args, seconds: e.duration, onProgress: onProgress);
    onProgress?.call(1);
    return ok ? out : null;
  }

  /// Video cuadrado con sonido (opcional, respaldo).
  static Future<String?> exportVideo(EditParams e, String? audio, {void Function(double)? onProgress}) async {
    final out = p.join((await _dir()).path, _name('mp4'));
    final args = <String>['-y', '-threads', '0', '-ss', '${e.start}', '-t', '${e.duration}', '-i', e.videoPath];
    if (audio != null) args.addAll(['-i', audio]);
    args.addAll(['-map', '0:v', '-vf', _vf(e.text, 24)]);
    if (audio != null) {
      args.addAll(['-map', '1:a', '-c:a', 'copy', '-shortest']);
    } else {
      args.add('-an');
    }
    args.addAll(['-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-preset', 'ultrafast', '-crf', '30', out]);
    final ok = await _run(args, seconds: e.duration, onProgress: onProgress);
    return ok ? out : null;
  }
}
