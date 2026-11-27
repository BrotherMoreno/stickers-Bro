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

/// Fases 1-3: conversión a sticker animado (WebP 512x512 <= 500 KB), audio y video de respaldo.
class FfmpegService {
  static const maxBytes = 500 * 1024;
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
      'scale=512:512:flags=lanczos',
      'fps=$fps',
    ];
    if (text != null && text.isNotEmpty) {
      final t = text.replaceAll(RegExp(r"[\\':,%;\[\]]"), '');
      f.add("drawtext=fontfile=$_font:text='$t':fontcolor=white:fontsize=44:"
          "borderw=3:bordercolor=black:x=(w-text_w)/2:y=h-text_h-24");
    }
    return f.join(',');
  }

  static Future<bool> _run(List<String> args) async {
    final s = await FFmpegKit.executeWithArguments(args);
    return ReturnCode.isSuccess(await s.getReturnCode());
  }

  static Future<bool> _hasAudio(String path) async {
    final s = await FFprobeKit.getMediaInformation(path);
    final streams = s.getMediaInformation()?.getStreams() ?? [];
    return streams.any((x) => x.getType() == 'audio');
  }

  /// Sticker animado. Baja calidad/fps hasta entrar en 500 KB.
  static Future<({String path, bool fits})?> exportWebp(EditParams e) async {
    final out = p.join((await _dir()).path, _name('webp'));
    for (final fps in [15, 12, 10]) {
      for (final q in [60, 45, 30, 20]) {
        final ok = await _run([
          '-y', '-ss', '${e.start}', '-t', '${e.duration}', '-i', e.videoPath,
          '-vf', _vf(e.text, fps), '-an',
          '-vcodec', 'libwebp', '-lossless', '0', '-q:v', '$q',
          '-compression_level', '6', '-loop', '0', '-preset', 'default', out,
        ]);
        if (!ok) return null;
        if (await File(out).length() <= maxBytes) return (path: out, fits: true);
      }
    }
    return (path: out, fits: false);
  }

  /// Audio final (original del video y/o sonido externo, mezclados). null si no hay audio.
  static Future<String?> exportAudio(EditParams e) async {
    final orig = e.keepOriginalAudio && await _hasAudio(e.videoPath);
    final ext = e.audioPath != null;
    if (!orig && !ext) return null;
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
    args.addAll(['-vn', '-t', d, '-c:a', 'aac', '-b:a', '128k', out]);
    return await _run(args) ? out : null;
  }

  /// Video cuadrado con sonido (plan B si WhatsApp no acepta audio en el sticker).
  static Future<String?> exportVideo(EditParams e, String? audio) async {
    final out = p.join((await _dir()).path, _name('mp4'));
    final args = <String>['-y', '-ss', '${e.start}', '-t', '${e.duration}', '-i', e.videoPath];
    if (audio != null) args.addAll(['-i', audio]);
    args.addAll(['-map', '0:v', '-vf', _vf(e.text, 24)]);
    if (audio != null) {
      args.addAll(['-map', '1:a', '-c:a', 'copy', '-shortest']);
    } else {
      args.add('-an');
    }
    args.addAll(['-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-preset', 'veryfast', '-crf', '28', out]);
    return await _run(args) ? out : null;
  }
}
