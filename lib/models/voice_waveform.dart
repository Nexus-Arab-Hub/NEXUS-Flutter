import 'dart:math' as math;
import 'dart:typed_data';

const _waveformBars = 24;

/// Stores recent microphone levels separately from the full-note envelope.
/// Merge neighboring peaks as the recording grows so memory stays bounded.
class VoiceWaveformCapture {
  final _recent = <double>[];
  final _peaks = <double>[];
  int _samplesPerPeak = 1;
  int _samplesInPeak = 0;
  int _sampleCount = 0;

  List<double>? addDecibels(double decibels) {
    if (!decibels.isFinite) return null;
    final level = ((decibels + 55) / 55).clamp(0.0, 1.0);
    _sampleCount++;
    _recent.add(level);
    if (_recent.length > _waveformBars) _recent.removeAt(0);

    if (_samplesInPeak == 0) {
      if (_peaks.length == 512) {
        for (var i = 0; i < 256; i++) {
          _peaks[i] = math.max(_peaks[i * 2], _peaks[i * 2 + 1]);
        }
        _peaks.removeRange(256, _peaks.length);
        _samplesPerPeak *= 2;
      }
      _peaks.add(level);
    } else {
      _peaks[_peaks.length - 1] = math.max(_peaks.last, level);
    }
    _samplesInPeak = (_samplesInPeak + 1) % _samplesPerPeak;
    return List.unmodifiable(_recent);
  }

  Uint8List? finish({int minimumSamples = 3}) {
    if (_sampleCount < minimumSamples) return null;
    if (_peaks.length <= _waveformBars) return encodeVoiceWaveform(_peaks);
    return encodeVoiceWaveform([
      for (var bar = 0; bar < _waveformBars; bar++)
        _peaks
            .sublist(
              bar * _peaks.length ~/ _waveformBars,
              (bar + 1) * _peaks.length ~/ _waveformBars,
            )
            .reduce(math.max),
    ]);
  }
}

Uint8List? encodeVoiceWaveform(List<double>? levels) {
  if (levels == null || levels.isEmpty || levels.any((n) => !n.isFinite)) {
    return null;
  }
  return Uint8List.fromList([
    for (final level in levels.take(64)) (level.clamp(0.0, 1.0) * 255).round(),
  ]);
}

List<double>? decodeVoiceWaveform(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty || bytes.length > 64) return null;
  return [for (final level in bytes) level / 255];
}

/// The bars of two recordings joined into one, each taking the share of the
/// width that its length has. Null when neither has bars.
List<double>? joinVoiceWaveforms(
  List<double>? first,
  Duration firstLength,
  List<double>? second,
  Duration secondLength,
) {
  final total = firstLength.inMicroseconds + secondLength.inMicroseconds;
  if ((first == null && second == null) || total <= 0) return first ?? second;
  final split = firstLength.inMicroseconds / total;
  double at(List<double>? bars, double position) => bars == null || bars.isEmpty
      ? 0
      : bars[(position * bars.length).floor().clamp(0, bars.length - 1)];
  return [
    for (var i = 0; i < _waveformBars; i++)
      if ((i + .5) / _waveformBars case final x)
        x < split ? at(first, x / split) : at(second, (x - split) / (1 - split)),
  ];
}
