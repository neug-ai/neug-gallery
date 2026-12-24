import 'dart:math' as math;

/// SFace vectors are compared by cosine similarity. Keep this threshold
/// conservative until it can be calibrated on photos from the target device.
class FaceMatcher {
  static const threshold = .50;
  static const margin = .05;
  static const maxSamples = 8;

  static List<double> normalize(List<double> vector) {
    final length = math.sqrt(
      vector.fold<double>(0, (sum, value) => sum + value * value),
    );
    if (!length.isFinite || length == 0) return const [];
    return vector.map((value) => value / length).toList(growable: false);
  }

  static double similarity(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) return -1;
    var score = 0.0;
    for (var i = 0; i < a.length; i++) {
      score += a[i] * b[i];
    }
    return score;
  }

  static void addSample(Map<int, List<List<double>>> representatives, int personId, List<double> vector) {
    final samples = representatives.putIfAbsent(personId, () => []);
    // shortcut: keep a few distinct poses; use a quality-aware index for very large libraries.
    if (samples.length < maxSamples && samples.every((sample) => similarity(sample, vector) < .85)) samples.add(vector);
  }

  static int? match(
    List<double> vector,
    Map<int, List<List<double>>> representatives,
    Set<int> excluded,
  ) {
    int? bestId;
    var best = -1.0;
    var second = -1.0;
    for (final entry in representatives.entries) {
      if (excluded.contains(entry.key)) continue;
      final score = entry.value.map((sample) => similarity(vector, sample)).fold<double>(-1, math.max);
      if (score > best) {
        second = best;
        best = score;
        bestId = entry.key;
      } else if (score > second) {
        second = score;
      }
    }
    return best >= threshold && best - second >= margin ? bestId : null;
  }
}
