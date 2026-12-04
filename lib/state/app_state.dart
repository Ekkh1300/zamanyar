import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/jalali.dart';
import '../models/models.dart';

class AppState extends ChangeNotifier {
  static const _storageKey = 'zamanyar_state_v1';

  /// Current on-disk schema. v1 had no version field and seeded fake data;
  /// v2 adds [version], [seededSubjects] and [breakMinutes].
  static const schemaVersion = 2;

  String name = '';
  ThemeMode themeMode = ThemeMode.dark;

  /// Rebuilt only when the theme changes (see main.dart).
  final ValueNotifier<ThemeMode> themeModeNotifier =
      ValueNotifier<ThemeMode>(ThemeMode.dark);

  int dailyGoalMinutes = 120;
  int breakMinutes = 5;
  List<Subject> subjects = [];
  List<TaskItem> tasks = [];
  List<FocusSession> sessions = [];

  /// True once the default subjects have been seeded. Guards against
  /// re-seeding them when the user deletes every subject on purpose.
  bool seededSubjects = false;

  bool loaded = false;

  /// Bumped whenever something worth celebrating happens.
  final ValueNotifier<int> celebration = ValueNotifier<int>(0);

  DateTime get today => dateOnly(DateTime.now());

  List<DateTime> get weekDays => List.generate(
        7,
        (i) => startOfWeek(today).add(Duration(days: i)),
      );

  Subject? subjectById(String? id) {
    if (id == null) return null;
    for (final s in subjects) {
      if (s.id == id) return s;
    }
    return null;
  }

  // ------------------------------------------------------------- persistence

  SharedPreferences? _prefsCache;
  Future<void> _saveChain = Future.value();

  Future<SharedPreferences> _prefs() async =>
      _prefsCache ??= await SharedPreferences.getInstance();

  Future<void> load() async {
    final prefs = await _prefs();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('state is not a JSON object');
        }
        _hydrate(decoded);
      } catch (_) {
        // Never wipe the user's data silently: keep the corrupt blob under
        // a timestamped key, then start from a clean (empty) state.
        try {
          final stamp = DateTime.now().millisecondsSinceEpoch;
          await prefs.setString(
            '$_storageKey.corrupt.$stamp',
            raw,
          );
        } catch (e) {
          debugPrint('zamanyar: could not back up corrupt state: $e');
        }
        _seed();
      }
    } else {
      _seed();
      await _persist();
    }
    loaded = true;
    notifyListeners();
  }

  void _hydrate(Map<String, dynamic> json) {
    final storedVersion = json['version'] is num
        ? (json['version'] as num).toInt()
        : 1;
    if (storedVersion < schemaVersion) {
      _migrate(json, storedVersion);
    }
    name = json['name'] is String ? json['name'] as String : '';
    themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == json['theme'],
      orElse: () => ThemeMode.dark,
    );
    themeModeNotifier.value = themeMode;
    dailyGoalMinutes = json['goal'] is num
        ? (json['goal'] as num).toInt()
        : 120;
    breakMinutes = json['breakMinutes'] is num
        ? (json['breakMinutes'] as num).toInt().clamp(1, 30)
        : 5;
    seededSubjects = json['seededSubjects'] is bool
        ? json['seededSubjects'] as bool
        : false;
    subjects = _readList<Subject>(json['subjects'], Subject.fromJson);
    tasks = _readList<TaskItem>(json['tasks'], TaskItem.fromJson);
    sessions = _readList<FocusSession>(json['sessions'], FocusSession.fromJson);
    if (subjects.isEmpty && !seededSubjects) {
      _seedSubjects();
      seededSubjects = true;
    }
  }

  /// Reads one list defensively: non-list values become empty, non-Map
  /// items are skipped, and a single bad item never kills the whole list
  /// (fromJson itself repairs bad ids/dates instead of throwing).
  List<T> _readList<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw is! List) return <T>[];
    final out = <T>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      try {
        out.add(fromJson(item));
      } catch (e) {
        debugPrint('zamanyar: skipped corrupt item: $e');
      }
    }
    return out;
  }

  /// v1 -> v2: v1 stored no version and no [seededSubjects] flag. If the
  /// user already had subjects, they were seeded once, so mark the flag
  /// to stop the old "empty subjects => re-seed" behaviour from bringing
  /// deleted defaults back.
  void _migrate(Map<String, dynamic> json, int fromVersion) {
    if (fromVersion < 2) {
      final existing = json['subjects'];
      json['seededSubjects'] =
          existing is List && existing.isNotEmpty ? true : false;
      json['version'] = schemaVersion;
    }
  }

  Map<String, dynamic> toJson() => {
        'version': schemaVersion,
        'name': name,
        'theme': themeMode.name,
        'goal': dailyGoalMinutes,
        'breakMinutes': breakMinutes,
        'seededSubjects': seededSubjects,
        'subjects': subjects.map((s) => s.toJson()).toList(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'sessions': sessions.map((s) => s.toJson()).toList(),
      };

  /// Full JSON for export. Import uses [tryImportJson].
  String exportJson() => jsonEncode(toJson());

  /// Imports a JSON string previously produced by [exportJson].
  /// Returns false (and leaves the current data untouched) when the
  /// string is not valid state JSON, so a corrupt import never wipes data.
  bool tryImportJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      // Validate by hydrating a throwaway copy first.
      final candidate = AppState();
      candidate._hydrate(decoded);
      name = candidate.name;
      themeMode = candidate.themeMode;
      themeModeNotifier.value = themeMode;
      dailyGoalMinutes = candidate.dailyGoalMinutes;
      breakMinutes = candidate.breakMinutes;
      seededSubjects = candidate.seededSubjects;
      subjects = candidate.subjects;
      tasks = candidate.tasks;
      sessions = candidate.sessions;
      _changed();
      return true;
    } catch (e) {
      debugPrint('zamanyar: import failed: $e');
      return false;
    }
  }

  /// Saves are chained: a later save always runs after the earlier one
  /// finishes, so two rapid changes can no longer be written out of order.
  /// Errors are logged instead of crashing the app.
  Future<void> _persist() {
    _saveChain = _saveChain.then((_) async {
      try {
        final prefs = await _prefs();
        await prefs.setString(_storageKey, jsonEncode(toJson()));
      } catch (e) {
        debugPrint('zamanyar: failed to save state: $e');
      }
    });
    return _saveChain;
  }

  void _changed() {
    _persist();
    notifyListeners();
  }

  void _seedSubjects() {
    subjects = [
      const Subject(
        id: 'sub-math',
        name: 'ریاضی',
        color: 0xFF7C6CFF,
        weeklyGoalMinutes: 300,
      ),
      const Subject(
        id: 'sub-physics',
        name: 'فیزیک',
        color: 0xFF5AA9FF,
        weeklyGoalMinutes: 240,
      ),
      const Subject(
        id: 'sub-english',
        name: 'زبان انگلیسی',
        color: 0xFF2FE3B4,
        weeklyGoalMinutes: 180,
      ),
    ];
  }

  /// Fresh install / corrupt-state recovery: only the three default
  /// subjects. No sample tasks, no fake focus sessions — the first-run
  /// stats must be the user's own (all zero).
  void _seed() {
    name = '';
    _seedSubjects();
    seededSubjects = true;
    tasks = [];
    sessions = [];
  }

  // ---------------------------------------------------------------- queries

  List<TaskItem> tasksOn(String key) {
    final list = tasks.where((t) => t.dateKey == key).toList();
    list.sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      final at = a.time ?? '99:99';
      final bt = b.time ?? '99:99';
      final byTime = at.compareTo(bt);
      if (byTime != 0) return byTime;
      return (a.createdAt ?? DateTime.now())
          .compareTo(b.createdAt ?? DateTime.now());
    });
    return list;
  }

  List<TaskItem> get todayTasks => tasksOn(todayKey());

  /// Every task, oldest first — used by the "All tasks" view.
  List<TaskItem> get allTasksSorted {
    final list = List<TaskItem>.of(tasks);
    list.sort((a, b) {
      final byDate = a.dateKey.compareTo(b.dateKey);
      if (byDate != 0) return byDate;
      final byTime = (a.time ?? '99:99').compareTo(b.time ?? '99:99');
      if (byTime != 0) return byTime;
      return (a.createdAt ?? DateTime.now())
          .compareTo(b.createdAt ?? DateTime.now());
    });
    return list;
  }

  List<TaskItem> get upcomingTasks {
    final now = DateTime.now();
    final key = todayKey();
    final current = '${two(now.hour)}:${two(now.minute)}';
    return tasks
        .where((t) =>
            !t.done &&
            (t.dateKey == key ? (t.time == null || t.time!.compareTo(current) >= 0) : true) &&
            t.dateKey.compareTo(key) >= 0)
        .toList()
      ..sort((a, b) {
        final byDate = a.dateKey.compareTo(b.dateKey);
        if (byDate != 0) return byDate;
        return (a.time ?? '99:99').compareTo(b.time ?? '99:99');
      });
  }

  TaskItem? get nextTask {
    final list = upcomingTasks;
    return list.isEmpty ? null : list.first;
  }

  int focusMinutesOn(String key) => sessions
      .where((s) => s.dateKey == key)
      .fold(0, (sum, s) => sum + s.minutes);

  int sessionsOn(String key) =>
      sessions.where((s) => s.dateKey == key).length;

  int tasksDoneOn(String key) => tasks
      .where((t) =>
          t.done &&
          t.completedAt != null &&
          dateKey(t.completedAt!) == key)
      .length;

  bool _activeOn(DateTime d) {
    final key = dateKey(d);
    return focusMinutesOn(key) > 0 || tasksDoneOn(key) > 0;
  }

  /// قانون پیوستگی: اگر امروز هنوز فعالیتی ثبت نشده، شمارش از دیروز شروع
  /// می‌شود (یک روز غیبت بخشیده می‌شود)؛ بعد به عقب می‌رویم تا جایی که
  /// هر روز فعالیت داشته باشد.
  int get streak {
    var cursor = today;
    if (!_activeOn(cursor)) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    var count = 0;
    while (_activeOn(cursor) && count < 3650) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  int get todayFocus => focusMinutesOn(todayKey());

  int get todayPlanned => todayTasks.fold(0, (s, t) => s + t.durationMinutes);

  int get todayDoneTasks => todayTasks.where((t) => t.done).length;

  List<int> get weekFocus => weekDays
      .map((d) => focusMinutesOn(dateKey(d)))
      .toList(growable: false);

  int get weekFocusTotal => weekFocus.fold(0, (a, b) => a + b);

  int get weekTasksDone => weekDays
      .map((d) => tasksDoneOn(dateKey(d)))
      .fold(0, (a, b) => a + b);

  /// Days of the current (Saturday-first) week that have already passed,
  /// today included. Used so the weekly average is not diluted by future
  /// days of the week that have not happened yet.
  int get weekElapsedDays => Jalali.weekIndex(today) + 1;

  /// Average focus per elapsed day of this week (not divided by 7).
  int get weekDailyAverage =>
      (weekFocusTotal / weekElapsedDays).round();

  /// Heatmap level (0-4). Focus minutes decide the level; tasks alone can
  /// only ever reach level 1, so a day of ticking tasks without focusing
  /// never looks like a strong focus day.
  int activityLevel(DateTime day) {
    final key = dateKey(day);
    final focus = focusMinutesOn(key);
    final done = tasksDoneOn(key);
    if (focus == 0 && done == 0) return 0;
    if (focus == 0) return 1;
    if (focus < 15) return 1;
    if (focus < 35) return 2;
    if (focus < 60) return 3;
    return 4;
  }

  int get totalFocusMinutes =>
      sessions.fold(0, (sum, s) => sum + s.minutes);

  int get completedTasksTotal => tasks.where((t) => t.done).length;

  Map<String, int> subjectMinutesSince(DateTime from) {
    final result = <String, int>{};
    for (final s in sessions) {
      if (fromKey(s.dateKey).isBefore(dateOnly(from))) continue;
      final key = s.subjectId ?? 'none';
      result[key] = (result[key] ?? 0) + s.minutes;
    }
    return result;
  }

  // ---------------------------------------------------------------- mutations

  void addTask(TaskItem task) {
    tasks.add(task);
    _changed();
  }

  void updateTask(TaskItem task) {
    final i = tasks.indexWhere((t) => t.id == task.id);
    if (i == -1) return;
    tasks[i] = task;
    _changed();
  }

  void toggleTask(String id) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i == -1) return;
    final task = tasks[i];
    final nowDone = !task.done;
    tasks[i] = task.copyWith(
      done: nowDone,
      completedAt: nowDone ? DateTime.now() : null,
    );
    if (nowDone) {
      // Completing a recurring task schedules its next occurrence.
      final nextKey = task.nextRecurrenceKey();
      if (nextKey != null) {
        tasks.add(
          TaskItem(
            id: newId(),
            title: task.title,
            dateKey: nextKey,
            subjectId: task.subjectId,
            priority: task.priority,
            time: task.time,
            durationMinutes: task.durationMinutes,
            note: task.note,
            recurrence: task.recurrence,
            createdAt: DateTime.now(),
          ),
        );
      }
    }
    _persist();
    if (nowDone && todayTasks.isNotEmpty && todayTasks.every((t) => t.done)) {
      celebration.value++;
    }
    notifyListeners();
  }

  void deleteTask(String id) {
    tasks.removeWhere((t) => t.id == id);
    _changed();
  }

  void moveTaskToDate(String id, String key) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i == -1) return;
    tasks[i] = tasks[i].copyWith(dateKey: key);
    _changed();
  }

  void addSubject(Subject subject) {
    subjects.add(subject);
    _changed();
  }

  void updateSubject(Subject subject) {
    final i = subjects.indexWhere((s) => s.id == subject.id);
    if (i == -1) return;
    subjects[i] = subject;
    _changed();
  }

  void deleteSubject(String id) {
    subjects.removeWhere((s) => s.id == id);
    for (var i = 0; i < tasks.length; i++) {
      if (tasks[i].subjectId == id) {
        tasks[i] = tasks[i].copyWith(subjectId: null);
      }
    }
    for (var i = 0; i < sessions.length; i++) {
      if (sessions[i].subjectId == id) {
        sessions[i] = FocusSession(
          id: sessions[i].id,
          dateKey: sessions[i].dateKey,
          minutes: sessions[i].minutes,
          endedAt: sessions[i].endedAt,
        );
      }
    }
    _changed();
  }

  void logFocus({required int minutes, String? subjectId}) {
    sessions.add(
      FocusSession(
        id: newId(),
        dateKey: todayKey(),
        minutes: minutes,
        endedAt: DateTime.now(),
        subjectId: subjectId,
      ),
    );
    _changed();
  }

  void setName(String value) {
    name = value.trim();
    _changed();
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    themeModeNotifier.value = mode;
    _changed();
  }

  void setDailyGoal(int minutes) {
    dailyGoalMinutes = minutes;
    _changed();
  }

  void setBreakMinutes(int minutes) {
    breakMinutes = minutes.clamp(1, 30);
    _changed();
  }

  void clearAllData() {
    final keepName = name;
    final keepTheme = themeMode;
    final keepGoal = dailyGoalMinutes;
    final keepBreak = breakMinutes;
    tasks = [];
    sessions = [];
    _seedSubjects();
    seededSubjects = true;
    name = keepName;
    themeMode = keepTheme;
    themeModeNotifier.value = keepTheme;
    dailyGoalMinutes = keepGoal;
    breakMinutes = keepBreak;
    _changed();
  }
}
