// Dựng sẵn âm thanh hệ thống thành tệp WAV, giống hệt hàm sfx() của web (public/app.js: THEMES, SEQ, note, whoosh, sfxBus).
// Web tổng hợp bằng WebAudio ngay trên máy; app phát tệp đã dựng sẵn ở assets/sfx/<bộ>_<loại>.wav.
// Chạy lại khi web đổi âm: dart run tool/gen_sfx.dart
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const sr = 24000; // đủ cho hoạ âm cao nhất (1318.51 × 5.4 ≈ 7.1 kHz), tệp nhỏ
final rnd = math.Random(7);

class Theme {
  const Theme(this.type, this.partials, this.dur, this.g, [this.attack = 0.005]);
  final String type;
  final List<List<double>> partials;
  final double dur, g, attack;
}

const themes = {
  'bex': Theme('sine', [[1, 1], [2.76, 0.26], [5.4, 0.07]], 0.95, 0.17),
  'soft': Theme('sine', [[1, 1], [2, 0.12]], 0.55, 0.15, 0.025),
  'retro': Theme('square', [[1, 1]], 0.16, 0.06),
};

const seq = <String, Object>{
  'join': [[523.25, 0], [659.25, 0.08], [783.99, 0.16], [1046.5, 0.25]],
  'leave': [[783.99, 0], [587.33, 0.1], [392, 0.2]],
  'peer': [[880, 0], [1174.66, 0.09]],
  'peerLeft': [[659.25, 0], [493.88, 0.1]],
  'msg': 'pop',
  'dm': [[987.77, 0], [1318.51, 0.11]],
  'mute': [[440, 0], [330, 0.06]],
  'unmute': [[330, 0], [494, 0.06]],
  'deafen': [[392, 0], [262, 0.07], [196, 0.14]],
  'undeafen': [[262, 0], [392, 0.07], [523.25, 0.14]],
  'screen': 'whoosh',
  'screenOff': [[659.25, 0], [440, 0.09]],
  'remind': [[1046.5, 0], [1318.51, 0.16], [1046.5, 0.32], [1318.51, 0.48]],
  'done': [[659.25, 0], [987.77, 0.09]],
  'success': [[523.25, 0], [659.25, 0.07], [783.99, 0.14], [1046.5, 0.21], [1318.51, 0.3]],
  'error': [[311.13, 0], [233.08, 0.13]],
  'rec': [[880, 0], [880, 0.22], [1174.66, 0.44]], // AI biên bản họp: bắt đầu ghi âm
};

/// exponentialRampToValueAtTime của WebAudio: từ a tới b trong khoảng [0, len].
double ramp(double a, double b, double x, double len) => a * math.pow(b / a, (x / len).clamp(0, 1));

/// Sóng vuông giới hạn dải (như OscillatorNode 'square'), chuẩn hoá đỉnh về 1.
double Function(double) squareWave(double f) {
  final n = <int>[for (var k = 1; k * f < sr / 2; k += 2) k];
  double raw(double ph) => n.fold(0.0, (s, k) => s + math.sin(k * ph) / k);
  var peak = 1e-9;
  for (var i = 0; i < 512; i++) {
    peak = math.max(peak, raw(2 * math.pi * i / 512).abs());
  }
  return (ph) => raw(ph) / peak;
}

void note(Float64List out, {required double f, required double t, double dur = 0.5, String type = 'sine', double g = 0.2, List<List<double>> partials = const [[1, 1]], double attack = 0.005, double? glide}) {
  for (final [mul, pg] in partials) {
    final peak = math.max(0.0002, g * pg), end = dur * (mul > 1 ? 0.6 : 1), stop = dur + 0.05;
    final wave = type == 'square' ? squareWave(f * mul) : math.sin;
    var ph = 0.0;
    final i0 = (t * sr).round();
    for (var i = 0; i < stop * sr && i0 + i < out.length; i++) {
      final x = i / sr;
      final fr = glide != null && x < 0.07 ? ramp(f * mul * glide, f * mul, x, 0.07) : f * mul;
      final a = x < attack ? ramp(0.0001, peak, x, attack) : x < end ? ramp(peak, 0.0001, x - attack, end - attack) : 0.0001;
      out[i0 + i] += wave(ph) * a;
      ph += 2 * math.pi * fr / sr;
    }
  }
}

void whoosh(Float64List out, double t, [double dur = 0.42]) {
  const q = 1.4;
  var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
  final i0 = (t * sr).round();
  for (var i = 0; i < dur * sr; i++) {
    final x = i / sr;
    final w0 = 2 * math.pi * ramp(280, 4200, x, dur) / sr, al = math.sin(w0) / (2 * q), a0 = 1 + al;
    final s = rnd.nextDouble() * 2 - 1;
    final y = (al * s - al * x2 + 2 * math.cos(w0) * y1 - (1 - al) * y2) / a0; // BiquadFilterNode 'bandpass'
    x2 = x1;
    x1 = s;
    y2 = y1;
    y1 = y;
    final a = x < dur * 0.35 ? ramp(0.0001, 0.14, x, dur * 0.35) : ramp(0.14, 0.0001, x - dur * 0.35, dur * 0.65);
    out[i0 + i] += y * a;
  }
}

/// Tiếng vang nhẹ của sfxBus: ConvolverNode (normalize mặc định) với nhiễu tắt dần 1.3 giây, trộn 20%.
final Float64List ir = () {
  final len = (sr * 1.3).floor();
  final d = Float64List(len);
  var pow2 = 0.0;
  for (var i = 0; i < len; i++) {
    d[i] = (rnd.nextDouble() * 2 - 1) * math.pow(1 - i / len, 3.4);
    pow2 += d[i] * d[i];
  }
  final scale = 1 / math.sqrt(pow2 / len) * math.pow(10, -58 * 0.05) * 44100 / sr; // Reverb::CalculateNormalizationScale
  for (var i = 0; i < len; i++) {
    d[i] *= scale * 0.2;
  }
  return d;
}();

Float64List render(String kind, Theme th) {
  final dry = Float64List((2.0 * sr).round());
  final s = seq[kind]!;
  if (s == 'pop') {
    note(dry, f: 740, t: 0, dur: 0.18, g: 0.22, glide: 1.8);
    note(dry, f: 1480, t: 0.05, dur: 0.12, g: 0.05);
  } else if (s == 'whoosh') {
    whoosh(dry, 0);
    note(dry, f: 783.99, t: 0.3, dur: th.dur, type: th.type, g: th.g, partials: th.partials, attack: th.attack);
    note(dry, f: 1174.66, t: 0.4, dur: th.dur, type: th.type, g: th.g * 0.8, partials: th.partials, attack: th.attack);
  } else {
    final short = const ['mute', 'unmute', 'deafen', 'undeafen'].contains(kind);
    for (final [f, dt] in (s as List).cast<List<num>>()) {
      note(dry, f: f.toDouble(), t: dt.toDouble(), dur: short ? math.min(0.25, th.dur) : th.dur, type: th.type, g: th.g * (short ? 0.85 : 1), partials: th.partials, attack: th.attack);
    }
  }
  var n = dry.length;
  while (n > 0 && dry[n - 1] == 0) {
    n--;
  }
  final out = Float64List(n + ir.length);
  for (var i = 0; i < n; i++) {
    final x = dry[i];
    out[i] += x;
    if (x == 0) continue;
    for (var j = 0; j < ir.length; j++) {
      out[i + j] += x * ir[j];
    }
  }
  for (var i = 0; i < out.length; i++) {
    out[i] *= 0.9; // nút gain của web ở âm lượng 100%; app chỉnh âm lượng lúc phát
  }
  var end = out.length;
  while (end > 0 && out[end - 1].abs() < 1.5e-4) {
    end--;
  }
  return Float64List.sublistView(out, 0, end);
}

Uint8List wav(Float64List x) {
  final b = ByteData(44 + x.length * 2);
  void str(int o, String s) => s.codeUnits.asMap().forEach((i, c) => b.setUint8(o + i, c));
  str(0, 'RIFF');
  b.setUint32(4, 36 + x.length * 2, Endian.little);
  str(8, 'WAVEfmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, sr, Endian.little);
  b.setUint32(28, sr * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  str(36, 'data');
  b.setUint32(40, x.length * 2, Endian.little);
  for (var i = 0; i < x.length; i++) {
    b.setInt16(44 + i * 2, (x[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  final dir = Directory('assets/sfx')..createSync(recursive: true);
  for (final MapEntry(key: name, value: th) in themes.entries) {
    for (final kind in seq.keys) {
      final x = render(kind, th);
      assert(x.every((v) => v.abs() <= 1), '$name/$kind bị vỡ tiếng');
      File('${dir.path}/${name}_$kind.wav').writeAsBytesSync(wav(x));
      stdout.writeln('${name}_$kind.wav ${(x.length / sr).toStringAsFixed(2)}s đỉnh ${x.fold(0.0, (m, v) => math.max(m, v.abs())).toStringAsFixed(3)}');
    }
  }
}
