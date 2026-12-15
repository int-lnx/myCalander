part of 'calendar_screen.dart';

class EventDataSource extends CalendarDataSource {
  AppState? appState;
  EventDataSource(List<dynamic> source, {this.appState}) {
    appointments = source;
  }

  @override
  DateTime getStartTime(int index) {
    final item = appointments![index];
    if (item is Event) {
      if (item.isAllDay) {
        return item.from.isUtc
            ? DateTime.utc(item.from.year, item.from.month, item.from.day)
            : DateTime(item.from.year, item.from.month, item.from.day);
      }
      if (!item.to.isAtSameMomentAs(item.from) &&
          (item.recurrenceRule == null || item.recurrenceRule!.isEmpty)) {
        final f = item.from;
        final msOffset = (index % 800) + 1;
        return f.isUtc
            ? DateTime.utc(
                f.year,
                f.month,
                f.day,
                f.hour,
                f.minute,
                0,
                msOffset,
              )
            : DateTime(f.year, f.month, f.day, f.hour, f.minute, 0, msOffset);
      }
      return item.from;
    }
    if (item is TaskItem) {
      final fromVal = item.from ?? DateTime.now();
      if (item.isAllDay) {
        return fromVal.isUtc
            ? DateTime.utc(fromVal.year, fromVal.month, fromVal.day)
            : DateTime(fromVal.year, fromVal.month, fromVal.day);
      }
      final toVal = item.to ?? fromVal.add(const Duration(hours: 1));
      if (!toVal.isAtSameMomentAs(fromVal) &&
          (item.recurrenceRule == null || item.recurrenceRule!.isEmpty)) {
        final msOffset = (index % 800) + 1;
        return fromVal.isUtc
            ? DateTime.utc(
                fromVal.year,
                fromVal.month,
                fromVal.day,
                fromVal.hour,
                fromVal.minute,
                0,
                msOffset,
              )
            : DateTime(
                fromVal.year,
                fromVal.month,
                fromVal.day,
                fromVal.hour,
                fromVal.minute,
                0,
                msOffset,
              );
      }
      return fromVal;
    }
    if (item is ProjectEvaluation) return item.sessionDate;
    if (item is DayNote) {
      return DateTime(item.date.year, item.date.month, item.date.day, 23, 59);
    }
    return DateTime.now();
  }

  @override
  DateTime getEndTime(int index) {
    final item = appointments![index];
    if (item is Event) {
      if (item.isAllDay) {
        final toVal = item.to;
        return toVal.isUtc
            ? DateTime.utc(toVal.year, toVal.month, toVal.day, 23, 59, 59)
            : DateTime(toVal.year, toVal.month, toVal.day, 23, 59, 59);
      }
      if (item.to.isAtSameMomentAs(item.from)) {
        return item.from.add(const Duration(minutes: 15));
      }
      return item.to;
    }
    if (item is TaskItem) {
      final fromVal = item.from ?? DateTime.now();
      if (item.isAllDay) {
        final toVal = item.to ?? fromVal;
        return toVal.isUtc
            ? DateTime.utc(toVal.year, toVal.month, toVal.day, 23, 59, 59)
            : DateTime(toVal.year, toVal.month, toVal.day, 23, 59, 59);
      }
      if (item.to != null) {
        if (item.to!.isAtSameMomentAs(fromVal)) {
          return fromVal.add(const Duration(minutes: 15));
        }
        return item.to!;
      }
      return fromVal.add(const Duration(hours: 1));
    }
    if (item is ProjectEvaluation) {
      return item.sessionDate.add(const Duration(hours: 1));
    }
    if (item is DayNote) {
      return DateTime(
        item.date.year,
        item.date.month,
        item.date.day,
        23,
        59,
        59,
      );
    }
    return DateTime.now();
  }

  @override
  String getSubject(int index) {
    final item = appointments![index];
    if (item is Event) return item.title;
    if (item is TaskItem) return item.title;
    if (item is ProjectEvaluation && appState != null) {
      try {
        final project = appState!.projects.firstWhere(
          (p) => p.id == item.projectId,
        );
        if (item.isSkipped) {
          return '📊 ${project.title}: Pas ${appState!.getPasCount(project.id, item.sessionDate)}';
        }
        String baseTitle;
        if (project.trackPercentage && item.performancePercent != null) {
          baseTitle = '📊 ${project.title}: %${item.performancePercent!.toStringAsFixed(0)}';
        } else if (project.trackNumeric) {
          baseTitle = '📊 ${project.title}: ${item.score.toStringAsFixed(0)} Puan';
        } else if (project.trackPercentage && item.score > 0 && item.durationHours == 0) {
          baseTitle = '📊 ${project.title}: %${item.score.toStringAsFixed(0)}';
        } else if (project.trackDuration && item.durationHours > 0) {
          baseTitle = '📊 ${project.title}: ${item.durationHours.toStringAsFixed(1)} sa';
        } else {
          baseTitle = '📊 ${project.title}';
        }
        if (item.isFailedByLimit) {
          return '$baseTitle (Pas ${appState!.getPasCount(project.id, item.sessionDate)})';
        }
        return baseTitle;
      } catch (_) {
        return '📊 Değerlendirme';
      }
    }
    if (item is DayNote) return item.note;
    return '';
  }

  @override
  Color getColor(int index) {
    final item = appointments![index];
    if (item is Event) return Color(item.colorValue);
    if (item is TaskItem) return Color(item.colorValue);
    if (item is ProjectEvaluation && appState != null) {
      try {
        final project = appState!.projects.firstWhere(
          (p) => p.id == item.projectId,
        );
        return item.isSkipped ? Colors.red.shade400 : Color(project.colorValue);
      } catch (_) {}
    }
    if (item is DayNote) return Colors.teal.shade700;
    return Colors.blue;
  }

  @override
  bool isAllDay(int index) {
    final item = appointments![index];
    if (item is Event) return item.isAllDay;
    if (item is TaskItem) return item.isAllDay;
    if (item is DayNote) return false;
    return false;
  }

  @override
  Object? getId(int index) {
    final item = appointments![index];
    if (item is Event) return item.id;
    if (item is TaskItem) return item.id;
    if (item is DayNote) return 'daynote_${item.id}';
    return null;
  }

  @override
  String? getRecurrenceRule(int index) {
    final item = appointments![index];
    if (item is Event) return _sanitizeRRule(item.recurrenceRule, item.from);
    if (item is TaskItem) {
      return _sanitizeRRule(item.recurrenceRule, item.from ?? DateTime.now());
    }
    return null;
  }

  @override
  List<DateTime>? getRecurrenceExceptionDates(int index) {
    final item = appointments![index];
    if (item is Event) return item.recurrenceExceptionDates;
    if (item is TaskItem) return item.recurrenceExceptionDates;
    return null;
  }
}

class OccurrenceInfo {
  final dynamic originalItem;
  final String id;
  final DateTime from;
  final DateTime to;
  final DateTime fullFrom;
  final DateTime fullTo;
  final DateTime createdAt;
  OccurrenceInfo({
    required this.originalItem,
    required this.id,
    required this.from,
    required this.to,
    DateTime? fullFrom,
    DateTime? fullTo,
    DateTime? createdAt,
  }) : fullFrom = fullFrom ?? from,
       fullTo = fullTo ?? to,
       createdAt = createdAt ?? DateTime(1970);
}

enum _CardHitZone { topResize, bottomResize, body }

enum _InteractionMode { none, move, resizeTop, resizeBottom }

class _CardHitResult {
  final OccurrenceInfo occurrence;
  final _CardHitZone zone;
  final int dayIndex;
  final Rect cardRectInGrid;
  final Offset startGridPos;

  _CardHitResult({
    required this.occurrence,
    required this.zone,
    required this.dayIndex,
    required this.cardRectInGrid,
    required this.startGridPos,
  });
}

class _CalendarInteractionGestureRecognizer
    extends OneSequenceGestureRecognizer {
  _CardHitResult? Function(Offset globalPos) onHitTest;
  bool Function(_CardHitResult hit) isCardManipulated;
  void Function(_CardHitResult hit) onActivateManipulation;
  VoidCallback onClearManipulation;
  void Function(_CardHitResult hit, Offset downGlobalPos) onInteractionStart;
  void Function(Offset currentGlobalPos) onInteractionUpdate;
  void Function(Offset upGlobalPos) onInteractionEnd;
  VoidCallback onInteractionCancel;
  void Function(_CardHitResult hit) onCardTap;
  VoidCallback onLockScroll;
  VoidCallback onUnlockScroll;
  void Function(OccurrenceInfo occ) onFocusItem;

  int? _activePointer;
  Offset? _downGlobalPos;
  _CardHitResult? _currentHit;
  bool _isDragging = false;
  bool _holdActivated = false;
  bool _wasAlreadyManipulatedOnDown = false;
  Timer? _holdTimer;

  _CalendarInteractionGestureRecognizer({
    required this.onHitTest,
    required this.isCardManipulated,
    required this.onActivateManipulation,
    required this.onClearManipulation,
    required this.onInteractionStart,
    required this.onInteractionUpdate,
    required this.onInteractionEnd,
    required this.onInteractionCancel,
    required this.onCardTap,
    required this.onLockScroll,
    required this.onUnlockScroll,
    required this.onFocusItem,
  });

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) {
      return;
    }
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      return;
    }
    final hit = onHitTest(event.position);
    if (hit == null) {
      onClearManipulation();
      return;
    }

    _activePointer = event.pointer;
    _downGlobalPos = event.position;
    _currentHit = hit;
    _isDragging = false;
    onFocusItem(hit.occurrence);
    startTrackingPointer(event.pointer, event.transform);

    if (isCardManipulated(hit)) {
      _wasAlreadyManipulatedOnDown = true;
      _holdActivated = true;
      onLockScroll();
      resolve(GestureDisposition.accepted);
    } else {
      onClearManipulation();
      _wasAlreadyManipulatedOnDown = false;
      _holdActivated = false;
      _holdTimer?.cancel();
      _holdTimer = Timer(const Duration(milliseconds: 380), () {
        if (_activePointer == null || _currentHit == null) return;
        _holdActivated = true;
        onActivateManipulation(_currentHit!);
        onLockScroll();
        resolve(GestureDisposition.accepted);
      });
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;

    if (event is PointerMoveEvent) {
      if (_downGlobalPos == null || _currentHit == null) return;
      final double dist = (event.position - _downGlobalPos!).distance;

      if (!_holdActivated) {
        if (dist > 8.0) {
          _holdTimer?.cancel();
          _holdTimer = null;
          final int p = event.pointer;
          _cleanup();
          stopTrackingPointer(p);
          resolve(GestureDisposition.rejected);
        }
        return;
      }

      if (!_isDragging) {
        if (dist > 4.0) {
          _isDragging = true;
          if (event.kind != PointerDeviceKind.mouse) {
            HapticFeedback.selectionClick();
          }
          onInteractionStart(_currentHit!, _downGlobalPos!);
          onInteractionUpdate(event.position);
        }
      } else {
        onInteractionUpdate(event.position);
      }
    } else if (event is PointerUpEvent) {
      _holdTimer?.cancel();
      _holdTimer = null;
      final bool wasDragging = _isDragging;
      final bool wasHoldActivated = _holdActivated;
      final bool wasAlreadyManipulated = _wasAlreadyManipulatedOnDown;
      final _CardHitResult? hit = _currentHit;
      final int p = event.pointer;
      _cleanup();
      stopTrackingPointer(p);
      onUnlockScroll();
      if (wasDragging) {
        onInteractionEnd(event.position);
      } else if (!wasHoldActivated && hit != null) {
        resolve(GestureDisposition.accepted);
        onCardTap(hit);
      } else if (wasHoldActivated && wasAlreadyManipulated && hit != null) {
        onClearManipulation();
        onCardTap(hit);
      }
    } else if (event is PointerCancelEvent) {
      _holdTimer?.cancel();
      _holdTimer = null;
      final bool wasDragging = _isDragging;
      final int p = event.pointer;
      _cleanup();
      stopTrackingPointer(p);
      onUnlockScroll();
      if (wasDragging) {
        onInteractionCancel();
      }
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  void _cleanup() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _activePointer = null;
    _downGlobalPos = null;
    _currentHit = null;
    _isDragging = false;
    _holdActivated = false;
    _wasAlreadyManipulatedOnDown = false;
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _holdTimer = null;
    onUnlockScroll();
    super.dispose();
  }

  @override
  String get debugDescription => 'calendarInteraction';
}

class _MarchingAntsBorderPainter extends CustomPainter {
  final Animation<double> animation;
  final double borderRadius;
  final double strokeWidth = 2.5;
  final double dashWidth = 6.0;
  final double dashSpace = 4.0;

  _MarchingAntsBorderPainter({required this.animation, this.borderRadius = 6.0})
    : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        math.max(0.0, size.width - strokeWidth),
        math.max(0.0, size.height - strokeWidth),
      ),
      Radius.circular(borderRadius),
    );

    final Path path = Path()..addRRect(rrect);

    final Paint basePaint = Paint()
      ..color = Colors.black87
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, basePaint);

    final Paint dashPaint = Paint()
      ..color = Colors.amberAccent
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final double period = dashWidth + dashSpace;
    final double phase = animation.value * period;
    final Path dashedPath = Path();

    for (final PathMetric metric in path.computeMetrics()) {
      final double totalLen = metric.length;
      if (totalLen <= 0) continue;
      double start = -period + (phase % period);
      while (start < totalLen) {
        final double extractStart = math.max(0.0, start);
        final double extractEnd = math.min(totalLen, start + dashWidth);
        if (extractEnd > extractStart) {
          dashedPath.addPath(
            metric.extractPath(extractStart, extractEnd),
            Offset.zero,
          );
        }
        start += period;
      }
    }

    canvas.drawPath(dashedPath, dashPaint);
  }

  @override
  bool shouldRepaint(covariant _MarchingAntsBorderPainter oldDelegate) {
    return oldDelegate.animation != animation ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashSpace != dashSpace;
  }
}

class _CalendarHistorySnapshot {
  final List<Event> events;
  final List<TaskItem> tasks;
  final Map<String, String> eventJsonById;
  final Map<String, String> taskJsonById;

  _CalendarHistorySnapshot({
    required this.events,
    required this.tasks,
    required this.eventJsonById,
    required this.taskJsonById,
  });

  factory _CalendarHistorySnapshot.capture(AppState appState) {
    final evs = List<Event>.from(appState.events);
    final tks = List<TaskItem>.from(appState.tasks);
    return _CalendarHistorySnapshot(
      events: evs,
      tasks: tks,
      eventJsonById: {for (final e in evs) e.id: jsonEncode(e.toJson())},
      taskJsonById: {for (final t in tks) t.id: jsonEncode(t.toJson())},
    );
  }
}

class _CalendarUndoEntry {
  final String message;
  final VoidCallback onUndo;
  final VoidCallback? onRedo;

  _CalendarUndoEntry({
    required this.message,
    required this.onUndo,
    this.onRedo,
  });
}

class DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double dashWidth;
  final double dashSpace;
  final double borderRadius;
  final bool isSolid;

  DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.dashWidth = 4.0,
    this.dashSpace = 3.0,
    this.borderRadius = 6.0,
    this.isSolid = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final RRect rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(borderRadius),
    );

    final Path path = Path()..addRRect(rrect);

    if (isSolid) {
      canvas.drawPath(path, paint);
    } else {
      final Path dashedPath = Path();
      double distance = 0.0;
      for (final PathMetric measurePath in path.computeMetrics()) {
        while (distance < measurePath.length) {
          dashedPath.addPath(
            measurePath.extractPath(distance, distance + dashWidth),
            Offset.zero,
          );
          distance += dashWidth + dashSpace;
        }
      }
      canvas.drawPath(dashedPath, paint);
    }
  }

  @override
  bool shouldRepaint(covariant DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dashWidth != dashWidth ||
        oldDelegate.dashSpace != dashSpace ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.isSolid != isSolid;
  }
}

class _AllDayGridLinesPainter extends CustomPainter {
  final int numDays;
  final double timeRulerWidth;
  final bool isDark;

  _AllDayGridLinesPainter({
    required this.numDays,
    required this.timeRulerWidth,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= timeRulerWidth || size.height <= 4.0) return;

    final Paint hPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.grey.shade400.withValues(alpha: 0.28)
      ..strokeWidth = 0.7;

    final Paint vPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.grey.shade400.withValues(alpha: 0.22)
      ..strokeWidth = 0.6;

    // Yatay satır çizgileri (tüm gün görev/etkinlik satırlarına hizalı ~22px aralık)
    const double rowStep = 22.0;
    for (double y = rowStep; y < size.height - 6.0; y += rowStep) {
      canvas.drawLine(Offset(timeRulerWidth, y), Offset(size.width, y), hPaint);
    }

    // Dikey gün sütun ayırıcıları
    final double colWidth = (size.width - timeRulerWidth) / numDays;
    canvas.drawLine(
      Offset(timeRulerWidth, 0),
      Offset(timeRulerWidth, size.height),
      vPaint,
    );
    if (numDays > 1 && colWidth > 0) {
      for (int i = 1; i < numDays; i++) {
        final double x = timeRulerWidth + i * colWidth;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), vPaint);
      }
    }

    // Alt sınır çizgisi (tüm gün alanını saat ızgarasından zarifçe ayırır)
    final Paint bottomPaint = Paint()
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.grey.shade300
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(0, size.height - 0.4),
      Offset(size.width, size.height - 0.4),
      bottomPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _AllDayGridLinesPainter oldDelegate) {
    return oldDelegate.numDays != numDays ||
        oldDelegate.timeRulerWidth != timeRulerWidth ||
        oldDelegate.isDark != isDark;
  }
}
