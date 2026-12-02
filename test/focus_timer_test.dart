import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamanyar/state/focus_timer.dart';

Future<void> waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Timer state is persisted to SharedPreferences; mock it so the
  // best-effort saves succeed instead of logging MissingPluginException.
  SharedPreferences.setMockInitialValues({});

  test('counts down while running', () async {
    final timer = FocusTimer(onSessionComplete: (_, _) {});
    timer.totalSeconds = 60;
    timer.remainingSeconds = 60;

    timer.start();
    await waitUntil(() => timer.remainingSeconds < 60);

    expect(timer.running, isTrue);
    expect(timer.remainingSeconds, lessThan(60));
    timer.dispose();
  });

  test('finishes a focus session and logs it', () async {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.selectedMinutes = 1;
    // NOTE: _finish logs the ACTUAL session length (totalSeconds), not the
    // preset. A 2-second session used to log 1 minute (the preset); now a
    // 120-second session with 2 seconds left logs 2 minutes.
    timer.totalSeconds = 120;
    timer.remainingSeconds = 2;

    timer.start();
    await waitUntil(() => !timer.running);

    expect(timer.running, isFalse);
    expect(timer.mode, FocusMode.rest);
    expect(timer.remainingSeconds, timer.breakMinutes * 60);
    expect(logged, [2]);
    timer.dispose();
  });

  test('pause freezes the remaining time', () async {
    final timer = FocusTimer(onSessionComplete: (_, _) {});
    timer.totalSeconds = 60;
    timer.remainingSeconds = 60;

    timer.start();
    await waitUntil(() => timer.remainingSeconds < 60);
    timer.pause();
    final frozen = timer.remainingSeconds;

    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(timer.remainingSeconds, frozen);
    expect(frozen, lessThan(60));
    timer.dispose();
  });

  test('picking a preset during a break starts a new focus session', () async {
    final timer = FocusTimer(onSessionComplete: (_, _) {});
    timer.mode = FocusMode.rest;
    timer.totalSeconds = timer.breakMinutes * 60;
    timer.remainingSeconds = timer.totalSeconds;

    timer.setPreset(45);

    expect(timer.mode, FocusMode.focus);
    expect(timer.selectedMinutes, 45);
    expect(timer.totalSeconds, 45 * 60);
    expect(timer.remainingSeconds, 45 * 60);
    timer.dispose();
  });

  test('finishing logs real minutes, not the preset', () async {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.selectedMinutes = 25;
    timer.totalSeconds = 180; // 3-minute session, preset says 25
    timer.remainingSeconds = 2;

    timer.start();
    await waitUntil(() => !timer.running);

    expect(logged, [3]);
    timer.dispose();
  });

  test('a 2-second session logs 0 minutes, not 1', () async {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.selectedMinutes = 1;
    timer.totalSeconds = 2;
    timer.remainingSeconds = 2;

    timer.start();
    await waitUntil(() => !timer.running);

    expect(logged, [0]);
    timer.dispose();
  });

  test('skip after 5+ focused minutes logs the partial minutes', () {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.totalSeconds = 25 * 60;
    timer.remainingSeconds = 20 * 60; // 5 minutes already focused

    timer.skip();

    expect(timer.mode, FocusMode.rest);
    expect(logged, [5]);
    timer.dispose();
  });

  test('skip under 5 focused minutes logs nothing', () {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.totalSeconds = 25 * 60;
    timer.remainingSeconds = 23 * 60; // only 2 minutes focused

    timer.skip();

    expect(timer.mode, FocusMode.rest);
    expect(logged, isEmpty);
    timer.dispose();
  });

  test('skip during a rest logs nothing', () {
    final logged = <int>[];
    final timer = FocusTimer(onSessionComplete: (m, _) => logged.add(m));
    timer.mode = FocusMode.rest;
    timer.totalSeconds = timer.breakMinutes * 60;
    timer.remainingSeconds = timer.totalSeconds;

    timer.skip();

    expect(timer.mode, FocusMode.focus);
    expect(logged, isEmpty);
    timer.dispose();
  });

  test('every 4th focus session is followed by a long break', () async {
    final timer = FocusTimer(onSessionComplete: (_, _) {});
    timer.completedFocusSessions = 3;
    timer.selectedMinutes = 1;
    timer.totalSeconds = 2;
    timer.remainingSeconds = 2;

    timer.start();
    await waitUntil(() => !timer.running);

    expect(timer.mode, FocusMode.rest);
    expect(timer.isLongBreak, isTrue);
    expect(timer.remainingSeconds, FocusTimer.longBreakMinutes * 60);
    timer.dispose();
  });
}
