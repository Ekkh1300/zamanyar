import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamanyar/core/jalali.dart';
import 'package:zamanyar/models/models.dart';
import 'package:zamanyar/state/app_state.dart';

const _key = 'zamanyar_state_v1';

Future<AppState> loadWith(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  final state = AppState();
  await state.load();
  return state;
}

String stateJson({
  int? version,
  List<Map<String, dynamic>> subjects = const [],
  List<dynamic> tasks = const [],
  List<dynamic> sessions = const [],
  String name = '',
  bool? seededSubjects,
}) {
  final map = <String, dynamic>{
    'name': name,
    'theme': 'dark',
    'goal': 120,
    'subjects': subjects,
    'tasks': tasks,
    'sessions': sessions,
  };
  if (version != null) map['version'] = version;
  if (seededSubjects != null) map['seededSubjects'] = seededSubjects;
  return jsonEncode(map);
}

Map<String, dynamic> subjectJson({
  Object? id = 'sub-1',
  Object? name = 'ریاضی',
  Object? color = 0xFF7C6CFF,
  Object? goal = 180,
}) =>
    {'id': id, 'name': name, 'color': color, 'weeklyGoal': goal};

Map<String, dynamic> taskJson({
  Object? id = 't-1',
  Object? title = 'کار خوب',
  String date = '2026-12-02',
  Object? done = false,
}) =>
    {
      'id': id,
      'title': title,
      'date': date,
      'subject': null,
      'priority': 2,
      'time': null,
      'duration': 30,
      'done': done,
      'createdAt': null,
      'completedAt': null,
      'note': '',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('fresh install: only 3 default subjects, no tasks/sessions, v2', () async {
    final state = await loadWith({});
    expect(state.subjects.length, 3);
    expect(
      state.subjects.map((s) => s.name),
      ['ریاضی', 'فیزیک', 'زبان انگلیسی'],
    );
    expect(state.tasks, isEmpty);
    expect(state.sessions, isEmpty);
    expect(state.todayFocus, 0);
    expect(state.streak, 0);
    final exported = jsonDecode(state.exportJson()) as Map<String, dynamic>;
    expect(exported['version'], 2);
    expect(exported['seededSubjects'], true);
  });

  test('corrupt item is repaired/skipped, good items are kept', () async {
    final raw = stateJson(
      version: 2,
      seededSubjects: true,
      subjects: [
        subjectJson(id: 123, name: 456), // bad id + bad name -> repaired
      ],
      tasks: [
        taskJson(),
        taskJson(id: 999, title: 'با شناسهٔ خراب'), // bad id -> new id
        'not-a-map', // skipped entirely
        taskJson(id: 't-bad-date', title: 'با تاریخ خراب', date: '2026-13-45'),
      ],
    );
    final state = await loadWith({_key: raw});
    expect(state.tasks.length, 3);
    expect(state.tasks.map((t) => t.title),
        containsAll(['کار خوب', 'با شناسهٔ خراب', 'با تاریخ خراب']));
    expect(state.tasks.every((t) => t.id.isNotEmpty), isTrue);
    expect(
      state.tasks.firstWhere((t) => t.title == 'با تاریخ خراب').dateKey,
      todayKey(),
    );
    expect(state.subjects.length, 1);
    expect(state.subjects.first.name, 'درس');
  });

  test('fully corrupt JSON is backed up, not lost', () async {
    final state = await loadWith({_key: '{this is not json'});
    expect(state.subjects.length, 3);
    expect(state.tasks, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    final backups = prefs
        .getKeys()
        .where((k) => k.startsWith('$_key.corrupt.'))
        .toList();
    expect(backups.length, 1);
    expect(prefs.getString(backups.first), '{this is not json');
  });

  test('v1 -> v2 migration marks seeded subjects and bumps version', () async {
    final raw = stateJson(
      subjects: [subjectJson()],
      tasks: [taskJson()],
    ); // no version, no seededSubjects
    final state = await loadWith({_key: raw});
    expect(state.tasks.length, 1);
    expect(state.subjects.length, 1);
    final exported = jsonDecode(state.exportJson()) as Map<String, dynamic>;
    expect(exported['version'], 2);
    expect(exported['seededSubjects'], true);
  });

  test('clearAllData truly empties tasks and sessions', () async {
    final state = await loadWith({});
    state.name = 'احسان';
    state.addTask(
      TaskItem(
        id: newId(),
        title: 'تست',
        dateKey: todayKey(),
        createdAt: DateTime.now(),
      ),
    );
    state.logFocus(minutes: 25, subjectId: 'sub-math');
    expect(state.tasks.length, 1);
    expect(state.sessions.length, 1);

    state.clearAllData();
    expect(state.tasks, isEmpty);
    expect(state.sessions, isEmpty);
    expect(state.subjects.length, 3);
    expect(state.name, 'احسان'); // kept
    expect(state.todayFocus, 0);
  });

  test('1000 newIds are unique', () {
    final ids = {for (var i = 0; i < 1000; i++) newId()};
    expect(ids.length, 1000);
  });

  test('deleteSubject nulls the subject on tasks and sessions', () async {
    final state = await loadWith({});
    final subject = Subject(id: newId(), name: 'شیمی', color: 0xFF0000FF);
    state.addSubject(subject);
    state.addTask(
      TaskItem(
        id: newId(),
        title: 'کار شیمی',
        dateKey: todayKey(),
        subjectId: subject.id,
        createdAt: DateTime.now(),
      ),
    );
    state.logFocus(minutes: 10, subjectId: subject.id);

    state.deleteSubject(subject.id);
    expect(state.subjects.any((s) => s.id == subject.id), isFalse);
    expect(state.tasks.first.subjectId, isNull);
    expect(state.sessions.first.subjectId, isNull);
  });

  test('weekly average divides by elapsed days, not by 7', () async {
    final state = AppState();
    final elapsed = state.weekElapsedDays;
    expect(elapsed, greaterThanOrEqualTo(1));
    expect(elapsed, lessThanOrEqualTo(7));
    for (var i = 0; i < elapsed; i++) {
      state.sessions.add(
        FocusSession(
          id: newId(),
          dateKey: dateKey(state.weekDays[i]),
          minutes: 60,
          endedAt: DateTime.now(),
        ),
      );
    }
    expect(state.weekFocusTotal, 60 * elapsed);
    expect(state.weekDailyAverage, 60);
  });

  test('nextRecurrence: daily +1, weekly +7, none null', () {
    const base = '2026-12-02';
    final daily = TaskItem(
      id: 'a',
      title: 'x',
      dateKey: base,
      recurrence: TaskRecurrence.daily,
    );
    final weekly = TaskItem(
      id: 'b',
      title: 'x',
      dateKey: base,
      recurrence: TaskRecurrence.weekly,
    );
    const none = TaskItem(id: 'c', title: 'x', dateKey: base);
    expect(daily.nextRecurrenceKey(), '2026-12-03');
    expect(weekly.nextRecurrenceKey(), '2026-12-09');
    expect(none.nextRecurrenceKey(), isNull);
  });

  test('completing a recurring task creates its next occurrence', () async {
    final state = await loadWith({});
    final task = TaskItem(
      id: newId(),
      title: 'روزانه',
      dateKey: todayKey(),
      recurrence: TaskRecurrence.daily,
      createdAt: DateTime.now(),
    );
    state.addTask(task);
    state.toggleTask(task.id);
    expect(state.tasks.length, 2);
    final next = state.tasks.firstWhere((t) => t.id != task.id);
    expect(next.done, isFalse);
    expect(next.dateKey, dateKey(DateTime.now().add(const Duration(days: 1))));
    expect(next.recurrence, TaskRecurrence.daily);
  });

  test('goalRatio: goal 0 -> 0, capped at 1', () {
    expect(goalRatio(50, 0), 0.0);
    expect(goalRatio(0, 100), 0.0);
    expect(goalRatio(50, 100), 0.5);
    expect(goalRatio(150, 100), 1.0);
  });

  test('heatmap level: tasks alone never reach level 2', () {
    final tasksOnly = AppState();
    tasksOnly.tasks.add(
      TaskItem(
        id: newId(),
        title: 'a',
        dateKey: todayKey(),
        done: true,
        completedAt: DateTime.now(),
        createdAt: DateTime.now(),
      ),
    );
    expect(tasksOnly.activityLevel(DateTime.now()), 1);

    final focused = AppState();
    focused.sessions.add(
      FocusSession(
        id: newId(),
        dateKey: todayKey(),
        minutes: 20,
        endedAt: DateTime.now(),
      ),
    );
    expect(focused.activityLevel(DateTime.now()), 2);

    expect(AppState().activityLevel(DateTime.now()), 0);
  });

  test('export/import round-trip', () async {
    final state = await loadWith({});
    state.setName('احسان');
    state.addTask(
      TaskItem(
        id: newId(),
        title: 'مهم',
        dateKey: todayKey(),
        recurrence: TaskRecurrence.weekly,
        createdAt: DateTime.now(),
      ),
    );
    state.logFocus(minutes: 45, subjectId: 'sub-math');

    final json = state.exportJson();
    final restored = AppState();
    expect(restored.tryImportJson(json), isTrue);
    expect(restored.name, 'احسان');
    expect(restored.tasks.length, 1);
    expect(restored.tasks.first.recurrence, TaskRecurrence.weekly);
    expect(restored.sessions.length, 1);
    expect(restored.subjects.length, 3);
  });

  test('corrupt import does not wipe data', () async {
    final state = await loadWith({});
    state.addTask(
      TaskItem(
        id: newId(),
        title: 'نگه‌دار',
        dateKey: todayKey(),
        createdAt: DateTime.now(),
      ),
    );
    expect(state.tryImportJson('{broken json'), isFalse);
    expect(state.tryImportJson('[]'), isFalse);
    expect(state.tasks.length, 1);
    expect(state.tasks.first.title, 'نگه‌دار');
  });
}
