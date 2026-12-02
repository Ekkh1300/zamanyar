import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum FocusMode { focus, rest }

/// Pomodoro engine.
///
/// The timer state is persisted (SharedPreferences key
/// `zamanyar_timer_v1`) so a killed app can restore it on start — see
/// [saveTimerState]/[restoreTimerState]. There is deliberately NO
/// foreground service / notification plugin: when the app is frozen the
/// timer cannot keep running in the background, so a long gap is treated
/// as an interruption instead of silently finishing the session.
class FocusTimer extends ChangeNotifier {
  FocusTimer({required this.onSessionComplete});

  final void Function(int minutes, String? subjectId) onSessionComplete;

  static const timerStorageKey = 'zamanyar_timer_v1';

  /// After every 4 completed focus sessions the break is a long one.
  static const longBreakAfterSessions = 4;
  static const longBreakMinutes = 15;

  static const presets = <int>[10, 15, 25, 45, 60];

  int selectedMinutes = 25;
  int breakMinutes = 5;
  FocusMode mode = FocusMode.focus;
  String? subjectId;
  int totalSeconds = 25 * 60;
  int remainingSeconds = 25 * 60;
  bool running = false;

  /// Focus sessions completed since the last long break (persisted).
  int completedFocusSessions = 0;

  /// True when the current rest is the long break after 4 sessions.
  bool isLongBreak = false;

  /// True when a session was stopped because the app was away for longer
  /// than the remaining time + 10 minutes. The focus page shows a chip
  /// telling the user to press play to continue.
  bool wasInterrupted = false;

  Timer? _timer;
  DateTime? _lastTick;
  double _fractionalSeconds = 0;
  DateTime? _lastPersistedAt;

  double get progress {
    if (totalSeconds == 0) return 0;
    return (1 - remainingSeconds / totalSeconds).clamp(0.0, 1.0);
  }

  bool get isFocus => mode == FocusMode.focus;

  int get _currentBreakMinutes =>
      isLongBreak ? longBreakMinutes : breakMinutes;

  void setSubject(String? id) {
    subjectId = id;
    notifyListeners();
  }

  void setBreakMinutes(int minutes) {
    breakMinutes = minutes.clamp(1, 30);
    if (!isFocus && !isLongBreak) {
      totalSeconds = breakMinutes * 60;
      remainingSeconds = totalSeconds;
    }
    saveTimerState();
    notifyListeners();
  }

  void setPreset(int minutes) {
    if (running) return;
    selectedMinutes = minutes;
    wasInterrupted = false;
    // Picking a length while resting starts a new focus session instead of
    // keeping the break mode with a focus-sized duration.
    mode = FocusMode.focus;
    isLongBreak = false;
    _fractionalSeconds = 0;
    totalSeconds = minutes * 60;
    remainingSeconds = totalSeconds;
    saveTimerState();
    notifyListeners();
  }

  void toggle() => running ? pause() : start();

  void start() {
    if (running) return;
    if (remainingSeconds <= 0) reset();
    running = true;
    wasInterrupted = false;
    _lastTick = DateTime.now();
    _fractionalSeconds = 0;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    HapticFeedback.selectionClick();
    saveTimerState();
    notifyListeners();
  }

  void pause() {
    if (!running) return;
    running = false;
    _timer?.cancel();
    saveTimerState();
    notifyListeners();
  }

  void reset() {
    running = false;
    _timer?.cancel();
    _fractionalSeconds = 0;
    totalSeconds = (isFocus ? selectedMinutes : _currentBreakMinutes) * 60;
    remainingSeconds = totalSeconds;
    saveTimerState();
    notifyListeners();
  }

  void skip() {
    if (isFocus) {
      // Log the part that was actually focused, if it is worth logging.
      final elapsedSeconds = totalSeconds - remainingSeconds;
      final elapsedMinutes = elapsedSeconds ~/ 60;
      final subject = subjectId;
      running = false;
      _timer?.cancel();
      _fractionalSeconds = 0;
      _enterRest();
      if (elapsedMinutes >= 5) {
        onSessionComplete(elapsedMinutes, subject);
      }
    } else {
      running = false;
      _timer?.cancel();
      _fractionalSeconds = 0;
      _enterFocus();
    }
    saveTimerState();
    notifyListeners();
  }

  void _tick() {
    final now = DateTime.now();
    final deltaMs = now.difference(_lastTick ?? now).inMilliseconds;
    _lastTick = now;

    // The app was frozen / killed for a while. If the gap is longer than
    // what was left plus a 10-minute grace period, the session did not
    // really happen — stop it instead of finishing it.
    if (deltaMs > (remainingSeconds + 600) * 1000) {
      _interrupt();
      return;
    }

    // Cap a single tick at 60s, then pause: a multi-minute gap (e.g. the
    // phone slept) must never be counted as focus time in one jump.
    var cappedMs = deltaMs;
    var pauseAfterTick = false;
    if (cappedMs > 60 * 1000) {
      cappedMs = 60 * 1000;
      pauseAfterTick = true;
    }

    _fractionalSeconds += cappedMs / 1000;
    final whole = _fractionalSeconds.floor();
    if (whole > 0) {
      _fractionalSeconds -= whole;
      final next = remainingSeconds - whole;
      if (next <= 0) {
        remainingSeconds = 0;
        _finish();
        return;
      }
      remainingSeconds = next;
    }
    if (pauseAfterTick) {
      pause();
      return;
    }
    // Persist at most every 30s while ticking, so a kill loses little.
    if (_lastPersistedAt == null ||
        now.difference(_lastPersistedAt!).inSeconds >= 30) {
      _lastPersistedAt = now;
      saveTimerState();
    }
    notifyListeners();
  }

  void _interrupt() {
    running = false;
    _timer?.cancel();
    wasInterrupted = true;
    saveTimerState();
    notifyListeners();
  }

  void _finish() {
    running = false;
    _timer?.cancel();
    if (isFocus) {
      // Log the ACTUAL session length (totalSeconds), not the preset:
      // the two differ when the timer was started with a custom length.
      final minutes = (totalSeconds / 60).round();
      final subject = subjectId;
      HapticFeedback.heavyImpact();
      // Cycle count is updated here, before entering the rest, so the
      // 4th session is followed by the long break.
      completedFocusSessions++;
      isLongBreak = completedFocusSessions % longBreakAfterSessions == 0;
      _enterRest();
      saveTimerState();
      onSessionComplete(minutes, subject);
    } else {
      HapticFeedback.mediumImpact();
      _enterFocus();
      saveTimerState();
    }
    notifyListeners();
  }

  void _enterRest() {
    mode = FocusMode.rest;
    totalSeconds = _currentBreakMinutes * 60;
    remainingSeconds = totalSeconds;
  }

  void _enterFocus() {
    mode = FocusMode.focus;
    isLongBreak = false;
    totalSeconds = selectedMinutes * 60;
    remainingSeconds = totalSeconds;
  }

  // ------------------------------------------------------------ persistence

  Map<String, dynamic> toStateJson() => {
        'mode': mode.name,
        'remainingSeconds': remainingSeconds,
        'totalSeconds': totalSeconds,
        'selectedMinutes': selectedMinutes,
        'breakMinutes': breakMinutes,
        'completedFocusSessions': completedFocusSessions,
        'isLongBreak': isLongBreak,
        'subjectId': subjectId,
        'running': running,
        // While running, startedAt is "now" together with the current
        // remaining time, so restore can subtract the away-time exactly.
        'startedAt': running ? DateTime.now().toIso8601String() : null,
        'wasInterrupted': wasInterrupted,
      };

  void fromStateJson(Map<String, dynamic> json) {
    mode = FocusMode.values.firstWhere(
      (m) => m.name == json['mode'],
      orElse: () => FocusMode.focus,
    );
    totalSeconds = json['totalSeconds'] is num
        ? (json['totalSeconds'] as num).toInt()
        : selectedMinutes * 60;
    remainingSeconds = json['remainingSeconds'] is num
        ? (json['remainingSeconds'] as num).toInt()
        : totalSeconds;
    selectedMinutes = json['selectedMinutes'] is num
        ? (json['selectedMinutes'] as num).toInt()
        : 25;
    breakMinutes = json['breakMinutes'] is num
        ? (json['breakMinutes'] as num).toInt().clamp(1, 30)
        : 5;
    completedFocusSessions = json['completedFocusSessions'] is num
        ? (json['completedFocusSessions'] as num).toInt()
        : 0;
    isLongBreak = json['isLongBreak'] is bool
        ? json['isLongBreak'] as bool
        : false;
    subjectId = json['subjectId'] as String?;
    wasInterrupted = json['wasInterrupted'] is bool
        ? json['wasInterrupted'] as bool
        : false;
  }

  /// Best-effort save; failures (e.g. no storage in tests) are swallowed.
  Future<void> saveTimerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(timerStorageKey, jsonEncode(toStateJson()));
    } catch (e) {
      debugPrint('zamanyar: could not save timer state: $e');
    }
  }

  /// Restores the timer after an app restart. A timer that was running
  /// comes back paused with the away-time subtracted; if the away-time
  /// exceeds what was left + 10 minutes it is marked interrupted instead.
  Future<void> restoreTimerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(timerStorageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final wasRunning = decoded['running'] == true;
      fromStateJson(decoded);
      running = false;
      _timer?.cancel();
      if (wasRunning) {
        final startedRaw = decoded['startedAt'];
        final startedAt = startedRaw is String
            ? DateTime.tryParse(startedRaw)
            : null;
        if (startedAt != null) {
          final awaySeconds =
              DateTime.now().difference(startedAt).inSeconds;
          if (awaySeconds > remainingSeconds + 600) {
            wasInterrupted = true;
          } else if (awaySeconds > 0) {
            remainingSeconds = (remainingSeconds - awaySeconds)
                .clamp(0, totalSeconds)
                .toInt();
            // If the away-time consumed the whole remainder, keep 0:
            // pressing play resets to a fresh session (start() handles it).
          }
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('zamanyar: could not restore timer state: $e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
