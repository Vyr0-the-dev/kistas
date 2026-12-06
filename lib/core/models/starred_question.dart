class StarredQuestion {
  const StarredQuestion({
    required this.id,
    required this.subject,
    required this.topic,
    required this.imagePaths,
    required this.createdAt,
    this.bookName = '',
    this.note = '',
    this.tags = const [],
  });

  final String id;
  final String subject;
  final String topic;
  final String bookName;
  final String note;
  final List<String> tags;
  final List<String> imagePaths;
  final DateTime createdAt;

  StarredQuestion copyWith({
    String? id,
    String? subject,
    String? topic,
    String? bookName,
    String? note,
    List<String>? tags,
    List<String>? imagePaths,
    DateTime? createdAt,
  }) {
    return StarredQuestion(
      id: id ?? this.id,
      subject: subject ?? this.subject,
      topic: topic ?? this.topic,
      bookName: bookName ?? this.bookName,
      note: note ?? this.note,
      tags: tags ?? this.tags,
      imagePaths: imagePaths ?? this.imagePaths,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'subject': subject,
      'topic': topic,
      'bookName': bookName,
      'note': note,
      'tags': tags,
      'imagePaths': imagePaths,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory StarredQuestion.fromJson(Map<String, dynamic> json) {
    final rawPaths = json['imagePaths'];
    final paths = <String>[];
    if (rawPaths is List) {
      for (final item in rawPaths) {
        if (item is String && item.trim().isNotEmpty) {
          paths.add(item);
        }
      }
    }

    final rawTags = json['tags'];
    final parsedTags = <String>[];
    if (rawTags is List) {
      for (final item in rawTags) {
        if (item is String && item.trim().isNotEmpty) {
          parsedTags.add(item.trim());
        }
      }
    }

    return StarredQuestion(
      id: json['id']?.toString() ??
          'star-${DateTime.now().microsecondsSinceEpoch}',
      subject: json['subject']?.toString() ?? '',
      topic: json['topic']?.toString() ?? '',
      bookName: json['bookName']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      tags: parsedTags,
      imagePaths: paths,
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
              DateTime.now(),
    );
  }
}
