/// Individual checklist task item in a note section.
class NoteTask {
  NoteTask({
    required this.id,
    required this.text,
    this.time,
    this.completed = false,
  });

  final String id;
  final String text;
  final String? time;
  final bool completed;

  NoteTask copyWith({
    String? id,
    String? text,
    String? time,
    bool? completed,
  }) {
    return NoteTask(
      id: id ?? this.id,
      text: text ?? this.text,
      time: time ?? this.time,
      completed: completed ?? this.completed,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'time': time,
    'completed': completed,
  };

  factory NoteTask.fromJson(Map<String, dynamic> json) => NoteTask(
    id: json['id']?.toString() ?? 'task_${DateTime.now().millisecondsSinceEpoch}',
    text: json['text']?.toString() ?? '',
    time: json['time']?.toString(),
    completed: json['completed'] as bool? ?? false,
  );
}

/// A grouped header section containing checklist tasks (matching user's reference).
class NoteSection {
  NoteSection({
    required this.id,
    required this.title,
    this.tasks = const [],
  });

  final String id;
  final String title;
  final List<NoteTask> tasks;

  NoteSection copyWith({
    String? id,
    String? title,
    List<NoteTask>? tasks,
  }) {
    return NoteSection(
      id: id ?? this.id,
      title: title ?? this.title,
      tasks: tasks ?? this.tasks,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'tasks': tasks.map((t) => t.toJson()).toList(),
  };

  factory NoteSection.fromJson(Map<String, dynamic> json) => NoteSection(
    id: json['id']?.toString() ?? 'sec_${DateTime.now().millisecondsSinceEpoch}',
    title: json['title']?.toString() ?? '',
    tasks: (json['tasks'] as List<dynamic>? ?? [])
        .map((t) => NoteTask.fromJson(t as Map<String, dynamic>))
        .toList(),
  );
}

/// Represents a Note or Todo item supporting 3 types:
/// 1) 'text': Title + paragraph body text
/// 2) 'todo': Checklists grouped by header sections with time markers (reference design)
/// 3) 'audio': Voice memo with playback controls and optional transcript
class TodoItem {
  TodoItem({
    required this.id,
    required this.title,
    this.dueDate = '',
    this.tag = 'General',
    this.amount,
    this.isCompleted = false,
    this.isSynced = false,
    this.type = 'todo',
    this.date,
    this.day,
    this.body = '',
    this.sections = const [],
    this.audioUri,
    this.audioDuration,
    this.colorIndex = 0,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  final String id;
  final String title;
  final String dueDate;
  final String tag;
  final double? amount;
  final bool isCompleted;
  final bool isSynced;
  final String type; // 'text', 'todo', 'audio'
  final String? date; // e.g. 11/18/2026
  final String? day;  // e.g. Wednesday
  final String body;  // For text & audio transcript
  final List<NoteSection> sections;
  final String? audioUri;
  final int? audioDuration; // Duration in seconds
  final int colorIndex;
  final DateTime updatedAt;

  int get totalTasksCount => sections.fold(0, (sum, s) => sum + s.tasks.length);
  int get completedTasksCount => sections.fold(0, (sum, s) => sum + s.tasks.where((t) => t.completed).length);

  double get progressPercentage {
    final total = totalTasksCount;
    if (total == 0) return isCompleted ? 1.0 : 0.0;
    return (completedTasksCount / total).clamp(0.0, 1.0);
  }

  TodoItem copyWith({
    String? id,
    String? title,
    String? dueDate,
    String? tag,
    double? amount,
    bool? isCompleted,
    bool? isSynced,
    String? type,
    String? date,
    String? day,
    String? body,
    List<NoteSection>? sections,
    String? audioUri,
    int? audioDuration,
    int? colorIndex,
    DateTime? updatedAt,
  }) {
    return TodoItem(
      id: id ?? this.id,
      title: title ?? this.title,
      dueDate: dueDate ?? this.dueDate,
      tag: tag ?? this.tag,
      amount: amount ?? this.amount,
      isCompleted: isCompleted ?? this.isCompleted,
      isSynced: isSynced ?? this.isSynced,
      type: type ?? this.type,
      date: date ?? this.date,
      day: day ?? this.day,
      body: body ?? this.body,
      sections: sections ?? this.sections,
      audioUri: audioUri ?? this.audioUri,
      audioDuration: audioDuration ?? this.audioDuration,
      colorIndex: colorIndex ?? this.colorIndex,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'dueDate': dueDate,
    'tag': tag,
    'amount': amount,
    'isCompleted': isCompleted,
    'isSynced': isSynced,
    'type': type,
    'date': date,
    'day': day,
    'body': body,
    'sections': sections.map((s) => s.toJson()).toList(),
    'audioUri': audioUri,
    'audioDuration': audioDuration,
    'colorIndex': colorIndex,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TodoItem.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'] as List<dynamic>? ?? [];
    return TodoItem(
      id: json['id']?.toString() ?? 'note_${DateTime.now().millisecondsSinceEpoch}',
      title: json['title']?.toString() ?? '',
      dueDate: json['dueDate']?.toString() ?? '',
      tag: json['tag']?.toString() ?? 'General',
      amount: (json['amount'] is num) ? (json['amount'] as num).toDouble() : null,
      isCompleted: json['isCompleted'] as bool? ?? false,
      isSynced: json['isSynced'] as bool? ?? false,
      type: json['type']?.toString() ?? 'todo',
      date: json['date']?.toString(),
      day: json['day']?.toString(),
      body: json['body']?.toString() ?? '',
      sections: rawSections
          .map((s) => NoteSection.fromJson(s as Map<String, dynamic>))
          .toList(),
      audioUri: json['audioUri']?.toString(),
      audioDuration: json['audioDuration'] is num ? (json['audioDuration'] as num).toInt() : null,
      colorIndex: json['colorIndex'] is num ? (json['colorIndex'] as num).toInt() : 0,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  /// Convert to backend MongoDB format
  Map<String, dynamic> toApiJson() {
    final now = DateTime.now();
    return {
      'localId': id,
      'title': title,
      'date': date ?? '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
      'type': type == 'todo' ? 'list' : type,
      'sections': sections.map((s) => s.toJson()).toList(),
      'body': body,
      'audioUri': audioUri,
      'audioDuration': audioDuration,
      'colorIndex': colorIndex,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  /// Create from backend MongoDB JSON response
  factory TodoItem.fromApiJson(Map<String, dynamic> json) {
    final localId = json['localId']?.toString() ??
        json['_id']?.toString() ??
        'local_note_${DateTime.now().millisecondsSinceEpoch}';
    final rawSections = json['sections'] as List<dynamic>? ?? [];
    final sectionsList = rawSections
        .map((s) => NoteSection.fromJson(s as Map<String, dynamic>))
        .toList();
    final typeStr = json['type']?.toString().toLowerCase() ?? 'todo';
    final normalizedType = typeStr == 'list' ? 'todo' : typeStr;

    final totalTasks = sectionsList.fold(0, (sum, s) => sum + s.tasks.length);
    final completedTasks = sectionsList.fold(0, (sum, s) => sum + s.tasks.where((t) => t.completed).length);

    return TodoItem(
      id: localId,
      title: json['title']?.toString() ?? '',
      type: normalizedType,
      date: json['date']?.toString(),
      day: json['day']?.toString(),
      dueDate: json['dueDate']?.toString() ?? (json['date']?.toString() ?? 'Today'),
      body: json['body']?.toString() ?? '',
      sections: sectionsList,
      audioUri: json['audioUri']?.toString(),
      audioDuration: json['audioDuration'] is num ? (json['audioDuration'] as num).toInt() : null,
      colorIndex: json['colorIndex'] is num ? (json['colorIndex'] as num).toInt() : 0,
      isCompleted: totalTasks > 0
          ? (completedTasks == totalTasks)
          : (json['completed'] == true || json['isCompleted'] == true),
      isSynced: true,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

/// Backward compatibility alias
typedef NoteItem = TodoItem;
