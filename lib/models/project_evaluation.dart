import 'project.dart';
import 'tracking_value.dart';

class ProjectEvaluation {
  final String id;
  final String projectId;
  final DateTime sessionDate;
  final double score;
  final bool isSkipped;
  final double durationHours;
  final String? note;
  final String? stepId;
  final double? performancePercent;
  final bool isTimeless;
  final List<TrackingValue> trackingValues;
  final List<String> checkedSteps;
  final List<ProjectStep>? checkStepsSnapshot;
  final bool isFailedByLimit;
  final double? appliedLimit;
  final bool? appliedReverseLimit;

  const ProjectEvaluation({
    required this.id,
    required this.projectId,
    required this.sessionDate,
    required this.score,
    required this.isSkipped,
    required this.durationHours,
    this.note,
    this.stepId,
    this.performancePercent,
    this.isTimeless = false,
    this.trackingValues = const [],
    this.checkedSteps = const [],
    this.checkStepsSnapshot,
    this.isFailedByLimit = false,
    this.appliedLimit,
    this.appliedReverseLimit,
  });

  /// Pas geçilmiş veya kayıt anındaki proje limitinin altında/üstünde kalmışsa true döner.
  bool get isEffectivePas => isSkipped || isFailedByLimit;

  /// Limit durumunu döner:
  /// - 'FAIL'  : Limit başarısız (kırmızı)
  /// - 'EXACT' : Tam limitte (sarı/amber)
  /// - 'PASS'  : Limitin ötesinde başarılı (yeşil)
  /// - null    : Bu kayıtta limit uygulanmamış (veya Pas geçilmiş)
  String? getLimitStatus(Project project) {
    if (isSkipped) return null;
    if (isFailedByLimit) return 'FAIL';
    if (appliedLimit == null) return null;
    final metric = project.effectiveLimitMetric;
    double val;
    if (metric == 'PERCENTAGE') {
      val = performancePercent ?? score;
    } else if (metric == 'DURATION') {
      val = durationHours;
    } else {
      val = score;
    }
    if ((val - appliedLimit!).abs() < 0.001) {
      return 'EXACT';
    }
    return 'PASS';
  }

  /// Bu değerlendirmeye ait geçerli kontrol adımlarını döner.
  /// Eğer değerlendirme kaydedilirken checkStepsSnapshot alınmışsa onu döner.
  /// Aksi halde (legacy kayıtlar için) mevcut adımları ve geçmişte işaretlenmiş adımları birleştirir.
  List<ProjectStep> getEffectiveSteps(List<ProjectStep> currentProjectSteps) {
    if (checkStepsSnapshot != null && checkStepsSnapshot!.isNotEmpty) {
      return checkStepsSnapshot!;
    }
    final result = List<ProjectStep>.from(currentProjectSteps);
    for (final checked in checkedSteps) {
      if (!result.any((s) => s.title == checked)) {
        result.add(ProjectStep(title: checked));
      }
    }
    return result;
  }

  ProjectEvaluation copyWith({
    String? id,
    String? projectId,
    DateTime? sessionDate,
    double? score,
    bool? isSkipped,
    double? durationHours,
    String? note,
    String? stepId,
    double? performancePercent,
    bool? isTimeless,
    List<TrackingValue>? trackingValues,
    List<String>? checkedSteps,
    List<ProjectStep>? checkStepsSnapshot,
    bool? isFailedByLimit,
    double? appliedLimit,
    bool? appliedReverseLimit,
    bool clearNote = false,
    bool clearStepId = false,
    bool clearPerformancePercent = false,
    bool clearCheckStepsSnapshot = false,
    bool clearAppliedLimit = false,
  }) {
    return ProjectEvaluation(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      sessionDate: sessionDate ?? this.sessionDate,
      score: score ?? this.score,
      isSkipped: isSkipped ?? this.isSkipped,
      durationHours: durationHours ?? this.durationHours,
      note: clearNote ? null : (note ?? this.note),
      stepId: clearStepId ? null : (stepId ?? this.stepId),
      performancePercent: clearPerformancePercent ? null : (performancePercent ?? this.performancePercent),
      isTimeless: isTimeless ?? this.isTimeless,
      trackingValues: trackingValues ?? this.trackingValues,
      checkedSteps: checkedSteps ?? this.checkedSteps,
      checkStepsSnapshot: clearCheckStepsSnapshot ? null : (checkStepsSnapshot ?? this.checkStepsSnapshot),
      isFailedByLimit: isFailedByLimit ?? this.isFailedByLimit,
      appliedLimit: clearAppliedLimit ? null : (appliedLimit ?? this.appliedLimit),
      appliedReverseLimit: clearAppliedLimit ? null : (appliedReverseLimit ?? this.appliedReverseLimit),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'projectId': projectId,
      'sessionDate': sessionDate.toIso8601String(),
      'score': score,
      'isSkipped': isSkipped,
      'durationHours': durationHours,
      'note': note,
      'stepId': stepId,
      'performancePercent': performancePercent,
      'isTimeless': isTimeless,
      'trackingValues': trackingValues.map((v) => v.toJson()).toList(),
      'checkedSteps': checkedSteps,
      if (checkStepsSnapshot != null)
        'checkStepsSnapshot': checkStepsSnapshot!.map((v) => v.toJson()).toList(),
      'isFailedByLimit': isFailedByLimit,
      if (appliedLimit != null) 'appliedLimit': appliedLimit,
      if (appliedReverseLimit != null) 'appliedReverseLimit': appliedReverseLimit,
    };
  }

  factory ProjectEvaluation.fromJson(Map<String, dynamic> json) {
    List<TrackingValue> tValues = [];
    final rawTValues = json['trackingValues'];
    if (rawTValues is List) {
      tValues = rawTValues
          .map((v) => TrackingValue.fromJson(v as Map<String, dynamic>))
          .toList();
    }

    List<String> cSteps = [];
    if (json['checkedSteps'] is List) {
      cSteps = List<String>.from(json['checkedSteps']);
    }

    List<ProjectStep>? snapshotSteps;
    if (json['checkStepsSnapshot'] is List) {
      snapshotSteps = (json['checkStepsSnapshot'] as List)
          .map((v) => ProjectStep.fromJson(v as Map<String, dynamic>))
          .toList();
    } else if (json['checkSteps'] is List) {
      snapshotSteps = (json['checkSteps'] as List)
          .map((v) => ProjectStep.fromJson(v as Map<String, dynamic>))
          .toList();
    }

    return ProjectEvaluation(
      id: json['id'] as String? ?? '',
      projectId: json['projectId'] as String? ?? '',
      sessionDate: DateTime.parse(json['sessionDate'] as String),
      score: (json['score'] as num?)?.toDouble() ?? 0.0,
      isSkipped: json['isSkipped'] as bool? ?? false,
      durationHours: (json['durationHours'] as num?)?.toDouble() ?? 0.0,
      note: json['note'] as String?,
      stepId: json['stepId'] as String?,
      performancePercent: (json['performancePercent'] as num?)?.toDouble(),
      isTimeless: json['isTimeless'] as bool? ?? false,
      trackingValues: tValues,
      checkedSteps: cSteps,
      checkStepsSnapshot: snapshotSteps,
      isFailedByLimit: json['isFailedByLimit'] as bool? ?? false,
      appliedLimit: (json['appliedLimit'] as num?)?.toDouble(),
      appliedReverseLimit: json['appliedReverseLimit'] as bool?,
    );
  }
}
