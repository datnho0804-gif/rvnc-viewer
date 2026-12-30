import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:rvnc_viewer/data/services/rfb/adaptive_quality.dart';
import 'package:rvnc_viewer/data/services/rfb/dirty_region.dart';
import 'package:rvnc_viewer/domain/models/connection_models.dart';
import 'package:rvnc_viewer/ui/features/viewer/logic/remote_viewport.dart';
import 'package:rvnc_viewer/ui/features/viewer/logic/touch_controller.dart';
import 'package:rvnc_viewer/ui/features/viewer/logic/typing_buffer.dart';
import 'package:rvnc_viewer/ui/features/viewer/view_models/viewer_view_model.dart';

/// Writes down what the gestures asked for.
class _Log implements TouchActions {
  final List<String> events = <String>[];
  Offset moved = Offset.zero;
  Offset panned = Offset.zero;
  double zoomed = 1;
  int scrolled = 0;

  @override
  void moveBy(Offset delta) => moved += delta;
  @override
  void moveTo(Offset local) =>
      events.add('to ${local.dx.round()},${local.dy.round()}');
  @override
  void pressLeft() => events.add('press');
  @override
  void releaseLeft() => events.add('release');
  @override
  void clickLeft() => events.add('click');
  @override
  void clickRight() => events.add('right');
  @override
  void scroll(int steps) => scrolled += steps;
  @override
  void zoom(Offset focal, double factor) => zoomed *= factor;
  @override
  void zoomEnd() => events.add('zoomEnd');
  @override
  void pan(Offset delta) => panned += delta;
  @override
  void longPressFeedback() => events.add('hold');
}

/// Plays finger movements against a [TouchController].
class _Fingers {
  _Fingers(TouchMode mode) {
    touch = TouchController(log)..mode = mode;
  }

  final _Log log = _Log();
  late final TouchController touch;
  Duration now = Duration.zero;

  void wait(int ms) => now += Duration(milliseconds: ms);
  void down(int id, double x, double y) => touch.down(id, Offset(x, y), now);
  void up(int id, double x, double y) => touch.up(id, Offset(x, y), now);

  void drag(int id, Offset from, Offset to, {int steps = 10}) {
    for (var i = 1; i <= steps; i++) {
      wait(8);
      touch.move(id, Offset.lerp(from, to, i / steps)!, now);
    }
  }

  void tap(double x, double y) {
    down(1, x, y);
    wait(40);
    up(1, x, y);
  }
}

void main() {
  group('TouchController as a touchpad', () {
    late _Fingers f;
    setUp(() => f = _Fingers(TouchMode.touchpad));
    tearDown(() => f.touch.dispose());

    test('clicks the moment a finger lifts, twice for a double tap', () {
      f.tap(50, 50);
      expect(f.log.events, <String>['click']);
      f.wait(90);
      f.tap(53, 52);
      expect(f.log.events, <String>['click', 'click']);
    });

    test('a swipe moves the pointer without clicking', () {
      f.down(1, 100, 100);
      f.drag(1, const Offset(100, 100), const Offset(180, 100));
      f.up(1, 180, 100);
      expect(f.log.events, isEmpty);
      expect(f.log.moved.dx, greaterThan(50));
      expect(f.log.moved.dy, 0);
    });

    test('fast swipes travel further than slow ones', () {
      f.down(1, 0, 0);
      f.drag(1, Offset.zero, const Offset(100, 0), steps: 5);
      final fast = f.log.moved.dx;
      f.up(1, 100, 0);
      f.wait(1000);
      f.log.moved = Offset.zero;
      f.down(1, 0, 0);
      f.drag(1, Offset.zero, const Offset(100, 0), steps: 80);
      expect(fast, greaterThan(f.log.moved.dx * 2));
    });

    test('tap, then swipe drags', () {
      f.tap(50, 50);
      f.wait(100);
      f.down(1, 50, 50);
      f.drag(1, const Offset(50, 50), const Offset(120, 50));
      f.up(1, 120, 50);
      expect(f.log.events, <String>['click', 'press', 'release']);
    });

    testWidgets('hold, then swipe drags; hold and lift right-clicks',
        (tester) async {
      f.down(1, 50, 50);
      await tester.pump(const Duration(milliseconds: 450));
      f.wait(450);
      f.drag(1, const Offset(50, 50), const Offset(120, 50));
      f.up(1, 120, 50);
      expect(f.log.events, <String>['hold', 'press', 'release']);

      f.log.events.clear();
      f.wait(1000);
      f.down(1, 50, 50);
      await tester.pump(const Duration(milliseconds: 450));
      f.wait(450);
      f.up(1, 50, 50);
      expect(f.log.events, <String>['hold', 'right']);
    });

    test('two-finger tap right-clicks once', () {
      f.down(1, 50, 50);
      f.wait(20);
      f.down(2, 120, 50);
      f.wait(60);
      f.up(1, 50, 50);
      f.wait(15);
      f.up(2, 120, 50);
      expect(f.log.events, <String>['right']);
    });

    test('two-finger swipe turns the wheel the way the page moves', () {
      f.down(1, 50, 300);
      f.down(2, 120, 300);
      for (var y = 300.0; y >= 180; y -= 6) {
        f.wait(8);
        f.touch
          ..move(1, Offset(50, y), f.now)
          ..move(2, Offset(120, y), f.now);
      }
      f.up(1, 50, 180);
      f.up(2, 120, 180);
      // Fingers up: the page goes on, which is a positive wheel step.
      expect(f.log.scrolled, inInclusiveRange(4, 5));
      expect(f.log.events, isEmpty);
    });

    test('pinching zooms and does not click', () {
      f.down(1, 100, 100);
      f.down(2, 200, 100);
      for (var d = 0.0; d <= 100; d += 5) {
        f.wait(8);
        f.touch
          ..move(1, Offset(100 - d / 2, 100), f.now)
          ..move(2, Offset(200 + d / 2, 100), f.now);
      }
      f.up(1, 50, 100);
      f.up(2, 250, 100);
      expect(f.log.zoomed, greaterThan(1.5));
      expect(f.log.scrolled, 0);
      expect(f.log.events, <String>['zoomEnd']);
    });

    test('a lost touch lets the button go', () {
      f.tap(50, 50);
      f.wait(60);
      f.down(1, 50, 50);
      f.drag(1, const Offset(50, 50), const Offset(90, 50));
      f.touch.cancel(1);
      expect(f.log.events.last, 'release');
    });
  });

  group('TouchController touching directly', () {
    late _Fingers f;
    setUp(() => f = _Fingers(TouchMode.direct));
    tearDown(() => f.touch.dispose());

    test('taps where touched', () {
      f.tap(30, 40);
      expect(f.log.events, <String>['to 30,40', 'click']);
    });

    test('a double tap lands twice on the same spot', () {
      f.tap(30, 40);
      f.wait(100);
      f.tap(38, 44);
      expect(f.log.events, <String>['to 30,40', 'click', 'click']);
    });

    test('drags from where the finger first touched', () {
      f.down(1, 10, 10);
      f.drag(1, const Offset(10, 10), const Offset(60, 10), steps: 5);
      f.up(1, 60, 10);
      expect(f.log.events.take(3), <String>['to 10,10', 'to 10,10', 'press']);
      expect(f.log.events.last, 'release');
      expect(f.log.events, contains('to 60,10'));
    });

    test('two fingers move a zoomed-in picture instead of scrolling', () {
      f.touch.viewOverflows = true;
      f.down(1, 50, 300);
      f.down(2, 120, 300);
      for (var y = 300.0; y >= 200; y -= 10) {
        f.touch
          ..move(1, Offset(50, y), f.now)
          ..move(2, Offset(120, y), f.now);
      }
      expect(f.log.scrolled, 0);
      expect(f.log.panned.dy, lessThan(-60));
    });
  });

  test('watching only never clicks', () {
    final f = _Fingers(TouchMode.viewOnly);
    f.tap(10, 10);
    f.down(1, 0, 0);
    f.drag(1, Offset.zero, const Offset(50, 0));
    f.up(1, 50, 0);
    expect(f.log.events, isEmpty);
    expect(f.log.panned.dx, greaterThan(30));
    f.touch.dispose();
  });

  group('RemoteViewport', () {
    RemoteViewport wide() => RemoteViewport()
      ..layout(const Size(400, 300), pixelRatio: 2)
      ..setRemoteSize(1920, 1080);

    test('fits and centres the whole screen', () {
      final v = wide();
      expect(v.displayRect.width, closeTo(400, 0.01));
      expect(v.displayRect.center.dy, closeTo(150, 0.01));
      expect(v.overflows, isFalse);
      expect(v.toRemote(const Offset(200, 150)).dx, closeTo(960, 1));
    });

    test('1:1 shows one remote pixel per physical pixel', () {
      final v = wide()..setMode(ScalingMode.actualSize);
      expect(v.scale, 0.5);
    });

    test('zooms around the fingers and stays inside its area', () {
      final v = wide()..zoomAt(const Offset(200, 150), 4);
      final before = v.toRemote(const Offset(300, 100));
      v.zoomAt(const Offset(300, 100), 1.5);
      final after = v.toRemote(const Offset(300, 100));
      expect((after - before).distance, lessThan(1));

      v.panBy(const Offset(5000, 5000));
      expect(v.displayRect.left, 0);
      expect(v.displayRect.top, 0);
      v.panBy(const Offset(-9000, -9000));
      expect(v.displayRect.right, closeTo(400, 0.01));
      expect(v.displayRect.bottom, closeTo(300, 0.01));
    });

    test('follows the pointer when zoomed in', () {
      final v = wide()..zoomAt(Offset.zero, 6);
      const corner = Offset(1919, 1079);
      v.keepVisible(corner);
      expect((Offset.zero & v.view).contains(v.toLocal(corner)), isTrue);
    });

    test('keeps the picture size when the keyboard covers part of it', () {
      final v = RemoteViewport()
        ..layout(const Size(400, 300))
        ..setRemoteSize(1200, 900);
      final before = v.scale;
      v.layout(const Size(400, 120), fitArea: const Size(400, 300));
      expect(v.scale, before);
      expect(v.overflows, isTrue);
    });
  });

  group('TypingBuffer', () {
    late TypingBuffer typing;
    late String field;
    setUp(() {
      typing = TypingBuffer();
      field = typing.initialValue.text;
    });

    /// Replays texts the keyboard puts into the field after each key.
    String play(List<String> steps) {
      var remote = '';
      for (final step in steps) {
        final change = typing.update(field + step);
        remote = remote.substring(0, remote.length - change.backspaces);
        remote += change.text;
      }
      return remote;
    }

    test('sends Telex tone marks as a correction', () {
      expect(play(<String>['t', 'ti', 'tie', 'tiê', 'tiên', 'tiêng', 'tiếng']),
          'tiếng');
    });

    test('handles suggestions and paste', () {
      expect(play(<String>['ch', 'chạy ', 'chạy máy nén khí ']),
          'chạy máy nén khí ');
    });

    test('backspace works in an empty field', () {
      final change = typing.update(field.substring(1));
      expect(change.backspaces, 1);
      expect(change.text, isEmpty);
    });

    test('is not reset in the middle of a word', () {
      final long = field + 'a' * 200;
      expect(
        typing.shouldReset(
          TextEditingValue(
            text: long,
            composing: TextRange(start: long.length - 3, end: long.length),
          ),
        ),
        isFalse,
      );
      expect(typing.shouldReset(TextEditingValue(text: long)), isTrue);
    });
  });

  group('DirtyRegion', () {
    test('joins neighbours and keeps distant changes apart', () {
      final region = DirtyRegion()
        ..add(const PixelRect(0, 0, 64, 64), 1920, 1080)
        ..add(const PixelRect(64, 0, 64, 64), 1920, 1080)
        ..add(const PixelRect(1800, 1000, 32, 32), 1920, 1080);
      expect(region.take(), <PixelRect>[
        const PixelRect(0, 0, 128, 64),
        const PixelRect(1800, 1000, 32, 32),
      ]);
      expect(region.isEmpty, isTrue);
    });

    test('clips to the screen', () {
      final region = DirtyRegion()
        ..add(const PixelRect(-10, 1070, 50, 50), 1920, 1080)
        ..add(const PixelRect(3000, 0, 10, 10), 1920, 1080);
      expect(region.take(), <PixelRect>[const PixelRect(0, 1070, 40, 10)]);
    });
  });

  test('automatic quality drops on a slow link and comes back', () {
    final q = AdaptiveQuality();
    const chunk = 200 * 1024;
    int micros(double mbps) => (chunk * 8 / mbps).round();

    expect(q.addSample(bytes: chunk, waitedMicros: micros(50)), isNull);
    expect(
      q.addSample(bytes: chunk, waitedMicros: micros(1)),
      QualityPreset.medium,
    );
    // Between the two limits nothing changes.
    expect(q.addSample(bytes: chunk, waitedMicros: micros(5)), isNull);
    expect(
      q.addSample(bytes: chunk, waitedMicros: micros(20)),
      QualityPreset.high,
    );
    // Small updates carry no information.
    expect(q.addSample(bytes: 900, waitedMicros: 5000000), isNull);
  });

  test('matches the desktop to whole or half screen pixels', () {
    // Tablet: 3200 pixels wide become 1600, exactly two per remote pixel.
    expect(
      ViewerViewModel.matchingDesktopSize(const Size(1600, 1000), 2),
      (1600, 1000),
    );
    // Small area: one to one.
    expect(
      ViewerViewModel.matchingDesktopSize(const Size(400, 380), 2.75),
      (1100, 1044),
    );
  });
}
