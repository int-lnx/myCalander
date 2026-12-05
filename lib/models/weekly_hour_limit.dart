class WeeklyHourLimit {
  final String id;
  final String title;
  final double targetHours;

  /// Bağlantı tipi: 'CATEGORY' | 'PROJECT' | 'KEYWORD'
  final String linkType;
  final String? linkedCategory;
  final String? linkedProjectId;
  final String? linkedKeyword;
  final int colorValue;

  const WeeklyHourLimit({
    required this.id,
    required this.title,
    required this.targetHours,
    this.linkType = 'CATEGORY',
    this.linkedCategory,
    this.linkedProjectId,
    this.linkedKeyword,
    this.colorValue = 0xFF2196F3,
  });

  WeeklyHourLimit copyWith({
    String? id,
    String? title,
    double? targetHours,
    String? linkType,
    String? linkedCategory,
    String? linkedProjectId,
    String? linkedKeyword,
    int? colorValue,
    bool clearCategory = false,
    bool clearProject = false,
    bool clearKeyword = false,
  }) {
    return WeeklyHourLimit(
      id: id ?? this.id,
      title: title ?? this.title,
      targetHours: targetHours ?? this.targetHours,
      linkType: linkType ?? this.linkType,
      linkedCategory: clearCategory ? null : (linkedCategory ?? this.linkedCategory),
      linkedProjectId: clearProject ? null : (linkedProjectId ?? this.linkedProjectId),
      linkedKeyword: clearKeyword ? null : (linkedKeyword ?? this.linkedKeyword),
      colorValue: colorValue ?? this.colorValue,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'targetHours': targetHours,
      'linkType': linkType,
      'linkedCategory': linkedCategory,
      'linkedProjectId': linkedProjectId,
      'linkedKeyword': linkedKeyword,
      'colorValue': colorValue,
    };
  }

  factory WeeklyHourLimit.fromJson(Map<String, dynamic> json) {
    return WeeklyHourLimit(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      targetHours: (json['targetHours'] as num?)?.toDouble() ?? 1.0,
      linkType: json['linkType'] as String? ?? 'CATEGORY',
      linkedCategory: json['linkedCategory'] as String?,
      linkedProjectId: json['linkedProjectId'] as String?,
      linkedKeyword: json['linkedKeyword'] as String?,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF2196F3,
    );
  }
}

