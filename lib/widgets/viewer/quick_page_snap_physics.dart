import 'package:flutter/widgets.dart';

// Used only by China photo browsing with PageView.pageSnapping disabled.
// The photo follows the finger; only the remaining distance is animated.
class QuickPageSnapPhysics extends ScrollPhysics {
  const new({super.parent});

  static const double flickVelocity = 500;

  @override
  QuickPageSnapPhysics applyTo(ScrollPhysics? ancestor) => QuickPageSnapPhysics(parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (position.outOfRange || position.viewportDimension <= 0) {
      return super.createBallisticSimulation(position, velocity);
    }

    final pageExtent = position.viewportDimension * (position is PageMetrics ? position.viewportFraction : 1);
    final page = position is PageMetrics ? position.page! : position.pixels / pageExtent;
    final isFling = velocity.abs() >= flickVelocity;
    final targetPage = (page + (isFling ? velocity.sign * .5 : 0)).round();
    final targetPixels = (targetPage * pageExtent).clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    final remaining = (targetPixels - position.pixels).abs();
    if (remaining < toleranceFor(position).distance) return null;

    // The distance remaining after release determines the duration. A quick
    // flick settles faster, and every simulation ends at an exact page offset.
    final remainingPages = (remaining / pageExtent).clamp(0.0, 1.0);
    final milliseconds = isFling ? 55 + 95 * remainingPages : 60 + 125 * remainingPages;
    return _BoundedPageSimulation(
      start: position.pixels,
      end: targetPixels,
      durationSeconds: milliseconds / 1000,
    );
  }
}

class _BoundedPageSimulation extends Simulation {
  final double start;
  final double end;
  final double durationSeconds;

  new({required this.start, required this.end, required this.durationSeconds});

  @override
  double x(double time) {
    final progress = (time / durationSeconds).clamp(0.0, 1.0);
    final eased = 1 - (1 - progress) * (1 - progress);
    return start + (end - start) * eased;
  }

  @override
  double dx(double time) {
    if (time >= durationSeconds) return 0;
    return 2 * (end - start) * (1 - time / durationSeconds) / durationSeconds;
  }

  @override
  bool isDone(double time) => time >= durationSeconds;
}
