import 'dart:math' as math;

import '../core/jalali.dart';

enum TaskPriority {
  low('کم', 1),
  medium('متوسط', 2),
  high('مهم', 3);

  const TaskPriority(this.label, this.weight);
  final String label;
  final int weight;

  static TaskPriority fromWeight(int? weight) {
    return TaskPriority.values.firstWhere(
      (p) => p.weight == weight,
      orElse: () => TaskPriority.medium,
    );
  }
}

/// Recurrence of a task. Stored as [TaskRecurrence.name] in JSON;
/// a missing value in old data means [none].
enum TaskRecurrence {
  none('بدون تکرار'),
  daily('روزانه'),
  weekly('هفتگی');

  const TaskRecurrence(this.label);
  final String label;

  static TaskRecurrence fromName(String? name) {
    return TaskRecurrence.values.firstWhere(
      (r) => r.name == name,
      orElse: () => TaskRecurrence.none,
    );
  }
}

/// Local alias: the `dateKey` field on TaskItem/FocusSession shadows the
/// top-level `dateKey()` function inside those classes, so formatting a
/// [DateTime] goes through this helper there.
String _keyOf(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

int _idCounter = 0;

/// Unique-enough id without a uuid dependency: timestamp + a process-wide
/// counter (so tight loops such as seeding never collide) + randomness.
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}_${math.Random().nextInt(1 << 32)}';

/// Shared goal-progress ratio used by home, stats and the subjects manager.
/// A goal of 0 means "no goal set", so the ratio is 0 — never 100%.
double goalRatio(int minutes, int goalMinutes) {
  if (goalMinutes <= 0) return 0.0;
  return (minutes / goalMinutes).clamp(0.0, 1.0);
}

/// Defensive id read: a missing / non-string / empty id is repaired with a
/// fresh id instead of throwing and wiping the whole list.
String _safeId(Map<String, dynamic> json) {
  final id = json['id'];
  if (id is String && id.isNotEmpty) return id;
  return newId();
}

int _safeInt(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

String _safeString(dynamic value, String fallback) {
  if (value is String) return value;
  return fallback;
}

class Subject {
  const Subject({
    required this.id,
    required this.name,
    required this.color,
    this.weeklyGoalMinutes = 180,
  });

  final String id;
  final String name;
  final int color;
  final int weeklyGoalMinutes;

  Subject copyWith({String? name, int? color, int? weeklyGoalMinutes}) {
    return Subject(
      id: id,
      name: name ?? this.name,
      color: color ?? this.color,
      weeklyGoalMinutes: weeklyGoalMinutes ?? this.weeklyGoalMinutes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'weeklyGoal': weeklyGoalMinutes,
      };

  factory Subject.fromJson(Map<String, dynamic> json) => Subject(
        id: _safeId(json),
        name: _safeString(json['name'], 'درس'),
        color: _safeInt(json['color'], 0xFF7C6CFF),
        weeklyGoalMinutes: _safeInt(json['weeklyGoal'], 180),
      );
}

class TaskItem {
  const TaskItem({
    required this.id,
    required this.title,
    required this.dateKey,
    this.subjectId,
    this.priority = TaskPriority.medium,
    this.time,
    this.durationMinutes = 30,
    this.done = false,
    this.createdAt,
    this.completedAt,
    this.note = '',
    this.recurrence = TaskRecurrence.none,
  });

  final String id;
  final String title;
  final String dateKey;
  final String? subjectId;
  final TaskPriority priority;
  final String? time; // "HH:mm" — optional
  final int durationMinutes;
  final bool done;
  final DateTime? createdAt;
  final DateTime? completedAt;
  final String note;
  final TaskRecurrence recurrence;

  bool get isToday => dateKey == todayKey();

  /// Date key of the next occurrence after completing this task,
  /// or null when the task does not recur.
  String? nextRecurrenceKey() {
    switch (recurrence) {
      case TaskRecurrence.none:
        return null;
      case TaskRecurrence.daily:
        return _keyOf(fromKey(dateKey).add(const Duration(days: 1)));
      case TaskRecurrence.weekly:
        return _keyOf(fromKey(dateKey).add(const Duration(days: 7)));
    }
  }

  TaskItem copyWith({
    String? title,
    String? dateKey,
    Object? subjectId = _sentinel,
    TaskPriority? priority,
    Object? time = _sentinel,
    int? durationMinutes,
    bool? done,
    Object? completedAt = _sentinel,
    String? note,
    TaskRecurrence? recurrence,
  }) {
    return TaskItem(
      id: id,
      title: title ?? this.title,
      dateKey: dateKey ?? this.dateKey,
      subjectId: identical(subjectId, _sentinel)
          ? this.subjectId
          : subjectId as String?,
      priority: priority ?? this.priority,
      time: identical(time, _sentinel) ? this.time : time as String?,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      done: done ?? this.done,
      createdAt: createdAt,
      completedAt: identical(completedAt, _sentinel)
          ? this.completedAt
          : completedAt as DateTime?,
      note: note ?? this.note,
      recurrence: recurrence ?? this.recurrence,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'date': dateKey,
        'subject': subjectId,
        'priority': priority.weight,
        'time': time,
        'duration': durationMinutes,
        'done': done,
        'createdAt': createdAt?.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
        'note': note,
        'recurrence': recurrence.name,
      };

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    final rawDate = json['date'];
    final parsedDate = rawDate is String ? tryFromKey(rawDate) : null;
    return TaskItem(
      id: _safeId(json),
      title: _safeString(json['title'], ''),
      dateKey: parsedDate == null ? todayKey() : _keyOf(parsedDate),
      subjectId: json['subject'] as String?,
      priority: TaskPriority.fromWeight(
        json['priority'] is num ? (json['priority'] as num).toInt() : null,
      ),
      time: json['time'] as String?,
      durationMinutes: _safeInt(json['duration'], 30),
      done: json['done'] is bool ? json['done'] as bool : false,
      createdAt: DateTime.tryParse(
        json['createdAt'] is String ? json['createdAt'] as String : '',
      ),
      completedAt: DateTime.tryParse(
        json['completedAt'] is String ? json['completedAt'] as String : '',
      ),
      note: _safeString(json['note'], ''),
      recurrence: TaskRecurrence.fromName(
        json['recurrence'] is String ? json['recurrence'] as String : null,
      ),
    );
  }
}

class FocusSession {
  const FocusSession({
    required this.id,
    required this.dateKey,
    required this.minutes,
    required this.endedAt,
    this.subjectId,
  });

  final String id;
  final String dateKey;
  final int minutes;
  final DateTime endedAt;
  final String? subjectId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': dateKey,
        'minutes': minutes,
        'endedAt': endedAt.toIso8601String(),
        'subject': subjectId,
      };

  factory FocusSession.fromJson(Map<String, dynamic> json) {
    final rawDate = json['date'];
    final parsedDate = rawDate is String ? tryFromKey(rawDate) : null;
    return FocusSession(
      id: _safeId(json),
      dateKey: parsedDate == null ? todayKey() : _keyOf(parsedDate),
      minutes: _safeInt(json['minutes'], 0),
      endedAt: DateTime.tryParse(
            json['endedAt'] is String ? json['endedAt'] as String : '',
          ) ??
          DateTime.now(),
      subjectId: json['subject'] as String?,
    );
  }
}

const _sentinel = Object();
