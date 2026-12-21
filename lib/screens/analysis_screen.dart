import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../models/event.dart';
import '../models/project.dart';
import '../models/weekly_hour_limit.dart';
import '../utils/id_generator.dart';
import '../utils/recurrence_helper.dart';

class _LimitRowDraft {
  final String id;
  final TextEditingController titleCtrl;
  final TextEditingController hoursCtrl;
  final TextEditingController keywordCtrl;
  String linkType; // 'CATEGORY' | 'PROJECT' | 'KEYWORD'
  String? linkedCategory;
  String? linkedProjectId;
  int colorValue;

  _LimitRowDraft({
    required this.id,
    required String title,
    required double targetHours,
    required this.linkType,
    this.linkedCategory,
    this.linkedProjectId,
    String? linkedKeyword,
    required this.colorValue,
  })  : titleCtrl = TextEditingController(text: title),
        hoursCtrl = TextEditingController(
          text: targetHours % 1 == 0
              ? targetHours.toStringAsFixed(0)
              : targetHours.toStringAsFixed(1),
        ),
        keywordCtrl = TextEditingController(text: linkedKeyword ?? '');

  void dispose() {
    titleCtrl.dispose();
    hoursCtrl.dispose();
    keywordCtrl.dispose();
  }
}

class _EventSpan {
  final Event event;
  final DateTime from;
  final DateTime to;

  const _EventSpan({
    required this.event,
    required this.from,
    required this.to,
  });
}

class AnalysisScreen extends StatefulWidget {
  const AnalysisScreen({super.key});

  @override
  State<AnalysisScreen> createState() => _AnalysisScreenState();
}

class _AnalysisScreenState extends State<AnalysisScreen> {
  DateTime _focusedDate = DateTime.now();
  String _timeRange = 'Haftalık'; // 'Günlük', 'Haftalık', 'Aylık'
  Timer? _liveClockTimer;

  @override
  void initState() {
    super.initState();
    _liveClockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _liveClockTimer?.cancel();
    super.dispose();
  }

  /// Seçili tarihin içinde bulunduğu takvim haftasının 7 gününü döndürür
  /// (`firstDayOfWeek`: 1=Pazartesi, 6=Cumartesi, 7=Pazar).
  List<DateTime> _getCalendarWeekDays(DateTime date, int firstDayOfWeek) {
    final normalized = DateTime(date.year, date.month, date.day);
    final diff = (normalized.weekday - firstDayOfWeek + 7) % 7;
    final weekStart = normalized.subtract(Duration(days: diff));
    return List.generate(7, (i) => weekStart.add(Duration(days: i)));
  }

  /// Seçili tarihin içinde bulunduğu takvim ayının günlerini döndürür.
  List<DateTime> _getMonthDays(DateTime date) {
    final daysInMonth = DateUtils.getDaysInMonth(date.year, date.month);
    return List.generate(
      daysInMonth,
      (i) => DateTime(date.year, date.month, i + 1),
    );
  }

  String _formatDateRange(List<DateTime> days) {
    final start = days.first;
    final end = days.last;
    const months = [
      '', 'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
      'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
    ];
    if (start.year == end.year &&
        start.month == end.month &&
        start.day == end.day) {
      return '${start.day} ${months[start.month]} ${start.year}';
    }
    if (start.month == end.month && start.year == end.year) {
      return '${start.day} - ${end.day} ${months[start.month]} ${start.year}';
    }
    return '${start.day} ${months[start.month]} - ${end.day} ${months[end.month]} ${end.year}';
  }

  /// Belirli bir tarih aralığına düşen tüm saatli etkinlikleri
  /// (tekrarlı etkinliklerin kopyaları dahil) üretir.
  List<_EventSpan> _expandEventsForRange(
    List<Event> events,
    DateTime rangeStart,
    DateTime rangeEnd,
  ) {
    final List<_EventSpan> spans = [];
    for (final e in events) {
      if (e.isAllDay) continue;
      final duration = e.to.difference(e.from);
      if (duration.inMinutes <= 0) continue;

      if (e.recurrenceRule != null && e.recurrenceRule!.isNotEmpty) {
        try {
          final occurrences = RecurrenceHelper.getOccurrences(
            rrule: e.recurrenceRule!,
            startDate: e.from,
            specificStartDate: rangeStart.subtract(const Duration(days: 1)),
            specificEndDate: rangeEnd.add(const Duration(days: 1)),
          );
          for (final occ in occurrences) {
            final isException = e.recurrenceExceptionDates?.any(
                  (ex) =>
                      ex.year == occ.year &&
                      ex.month == occ.month &&
                      ex.day == occ.day,
                ) ??
                false;
            if (isException) continue;
            final occEnd = occ.add(duration);
            if (!occEnd.isBefore(rangeStart) && !occ.isAfter(rangeEnd)) {
              spans.add(_EventSpan(event: e, from: occ, to: occEnd));
            }
          }
        } catch (_) {
          if (!e.to.isBefore(rangeStart) && !e.from.isAfter(rangeEnd)) {
            spans.add(_EventSpan(event: e, from: e.from, to: e.to));
          }
        }
      } else {
        if (!e.to.isBefore(rangeStart) && !e.from.isAfter(rangeEnd)) {
          spans.add(_EventSpan(event: e, from: e.from, to: e.to));
        }
      }
    }
    return spans;
  }

  double _getSpanHoursForDay(_EventSpan span, DateTime day) {
    final dayStart = DateTime(day.year, day.month, day.day, 0, 0, 0);
    final dayEnd = DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    if (span.to.isBefore(dayStart) || span.from.isAfter(dayEnd)) {
      return 0.0;
    }
    final start = span.from.isBefore(dayStart) ? dayStart : span.from;
    final end = span.to.isAfter(dayEnd) ? dayEnd : span.to;
    final mins = end.difference(start).inMinutes;
    return mins > 0 ? mins / 60.0 : 0.0;
  }

  double _getCategoryHoursForDay(
    List<_EventSpan> spans,
    String category,
    DateTime day,
  ) {
    double sum = 0.0;
    for (final span in spans) {
      final cat = span.event.tag.isNotEmpty ? span.event.tag : 'Genel';
      if (cat == category) {
        sum += _getSpanHoursForDay(span, day);
      }
    }
    return sum;
  }

  /// Verilen haftalık ödev/limit kuralına uyan etkinliklerin o haftadaki toplam saatini hesaplar.
  double _computeHoursForLimit(
    WeeklyHourLimit limit,
    List<_EventSpan> weekSpans,
    List<DateTime> weekDays,
  ) {
    double total = 0.0;
    for (final span in weekSpans) {
      bool matches = false;
      if (limit.linkType == 'CATEGORY') {
        final targetCat = (limit.linkedCategory ?? '').trim();
        final eventCat = span.event.tag.isNotEmpty ? span.event.tag : 'Genel';
        matches = targetCat.isNotEmpty && eventCat == targetCat;
      } else if (limit.linkType == 'PROJECT') {
        final targetProjId = (limit.linkedProjectId ?? '').trim();
        matches =
            targetProjId.isNotEmpty && span.event.projectId == targetProjId;
      } else if (limit.linkType == 'KEYWORD') {
        final kw = (limit.linkedKeyword ?? limit.title)
            .trim()
            .toLowerCase()
            .replaceAll('\u0307', '');
        final titleTokens = span.event.title
            .trim()
            .toLowerCase()
            .replaceAll('\u0307', '')
            .split(RegExp(r'[\s,:.;\-_/()]+'))
            .where((s) => s.isNotEmpty)
            .toList();
        matches =
            kw.isNotEmpty &&
            AppState.containsWholeKeywordTokens(titleTokens, kw);
      }
      if (!matches) continue;

      for (final day in weekDays) {
        total += _getSpanHoursForDay(span, day);
      }
    }
    return total;
  }

  String _formatHours(double hours) {
    if (hours == 0) return '0';
    if ((hours - hours.roundToDouble()).abs() < 0.05) {
      return hours.round().toString();
    }
    return hours.toStringAsFixed(1);
  }

  String _formatHoursMinutes(double hours) {
    final totalMins = (hours * 60).round().clamp(0, 1000000);
    final h = totalMins ~/ 60;
    final m = totalMins % 60;
    if (h > 0 && m > 0) return '$h sa $m dk';
    if (h > 0) return '$h sa';
    return '$m dk';
  }

  /// Verilen [windowStart, windowEnd] aralığındaki etkinliklerin üst üste binmeleri
  /// birleştirerek gerçek dolu dakika toplamını hesaplar.
  int _computeMergedBusyMinutes(
    List<_EventSpan> spans,
    DateTime windowStart,
    DateTime windowEnd,
  ) {
    if (!windowEnd.isAfter(windowStart)) return 0;
    final int windowStartMs = windowStart.millisecondsSinceEpoch;
    final int windowEndMs = windowEnd.millisecondsSinceEpoch;

    final List<List<int>> intervals = [];
    for (final span in spans) {
      int s = span.from.millisecondsSinceEpoch;
      int e = span.to.millisecondsSinceEpoch;
      if (e <= windowStartMs || s >= windowEndMs) continue;
      if (s < windowStartMs) s = windowStartMs;
      if (e > windowEndMs) e = windowEndMs;
      if (e > s) intervals.add([s, e]);
    }
    if (intervals.isEmpty) return 0;

    intervals.sort((a, b) => a[0].compareTo(b[0]));
    int totalMs = 0;
    int curS = intervals[0][0];
    int curE = intervals[0][1];
    for (int i = 1; i < intervals.length; i++) {
      final nextS = intervals[i][0];
      final nextE = intervals[i][1];
      if (nextS <= curE) {
        if (nextE > curE) curE = nextE;
      } else {
        totalMs += (curE - curS);
        curS = nextS;
        curE = nextE;
      }
    }
    totalMs += (curE - curS);
    return (totalMs / 60000.0).round();
  }

  Widget _buildWeeklyFreeTimeRow(
    List<DateTime> weekDays,
    List<_EventSpan> weekSpans,
    bool isDark,
  ) {
    final DateTime weekStart = DateTime(
      weekDays.first.year,
      weekDays.first.month,
      weekDays.first.day,
    );
    final DateTime weekEndExclusive = weekStart.add(const Duration(days: 7));
    const int totalWeekMins = 7 * 24 * 60; // 168 saat

    final int busyWeekMins = _computeMergedBusyMinutes(
      weekSpans,
      weekStart,
      weekEndExclusive,
    ).clamp(0, totalWeekMins);
    final int freeWeekMins = (totalWeekMins - busyWeekMins).clamp(
      0,
      totalWeekMins,
    );

    final DateTime now = DateTime.now();
    final bool isPastWeek = !now.isBefore(weekEndExclusive);
    final bool isFutureWeek = now.isBefore(weekStart);

    int remainingTotalMins;
    int remainingBusyMins;
    int remainingFreeMins;
    String remainingSubLabel;

    if (isPastWeek) {
      remainingTotalMins = 0;
      remainingBusyMins = 0;
      remainingFreeMins = 0;
      remainingSubLabel = 'Bu hafta tamamlandı';
    } else if (isFutureWeek) {
      remainingTotalMins = totalWeekMins;
      remainingBusyMins = busyWeekMins;
      remainingFreeMins = freeWeekMins;
      remainingSubLabel = 'Hafta henüz başlamadı (168 sa)';
    } else {
      remainingTotalMins = weekEndExclusive
          .difference(now)
          .inMinutes
          .clamp(0, totalWeekMins);
      remainingBusyMins = _computeMergedBusyMinutes(
        weekSpans,
        now,
        weekEndExclusive,
      ).clamp(0, remainingTotalMins);
      remainingFreeMins = (remainingTotalMins - remainingBusyMins).clamp(
        0,
        remainingTotalMins,
      );
      remainingSubLabel =
          'Kalan toplam: ${_formatHoursMinutes(remainingTotalMins / 60.0)}';
    }

    return Row(
      children: [
        // 1. Kutu: Haftalık Toplam Boş Vakit
        Expanded(
          child: Card(
            elevation: 2,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.teal.withValues(alpha: isDark ? 0.35 : 0.25),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.teal.withValues(alpha: isDark ? 0.16 : 0.08),
                    Colors.teal.withValues(alpha: isDark ? 0.04 : 0.02),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.event_available_rounded,
                        size: 16,
                        color: Colors.teal.shade600,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Haftalık Boş Vakit',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.teal.shade300
                                : Colors.teal.shade800,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _formatHoursMinutes(freeWeekMins / 60.0),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.teal.shade900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Planlı: ${_formatHoursMinutes(busyWeekMins / 60.0)} / 168 sa',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? Colors.white60 : Colors.grey.shade700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        // 2. Kutu: Bu Hafta Kalan Süre & Kalan Boş Vakit (Şu anki gün/saat çıkarılarak)
        Expanded(
          child: Card(
            elevation: 2,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: Colors.blue.withValues(alpha: isDark ? 0.35 : 0.25),
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.blue.withValues(alpha: isDark ? 0.16 : 0.08),
                    Colors.indigo.withValues(alpha: isDark ? 0.04 : 0.02),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.hourglass_top_rounded,
                        size: 16,
                        color: Colors.blue.shade600,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Kalan Boş Vakit',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.blue.shade300
                                : Colors.blue.shade800,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _formatHoursMinutes(remainingFreeMins / 60.0),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.blue.shade900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    remainingSubLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark ? Colors.white60 : Colors.grey.shade700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showWeeklyLimitsDialog(
    BuildContext context,
    AppState appState,
  ) async {
    final categories = appState.eventTags;
    final activeProjects =
        appState.projects.where((p) => !p.isArchived).toList();

    final List<_LimitRowDraft> drafts = appState.weeklyHourLimits.map((l) {
      return _LimitRowDraft(
        id: l.id,
        title: l.title,
        targetHours: l.targetHours,
        linkType: l.linkType,
        linkedCategory: l.linkedCategory,
        linkedProjectId: l.linkedProjectId,
        linkedKeyword: l.linkedKeyword,
        colorValue: l.colorValue,
      );
    }).toList();

    void addNewRow() {
      final defaultCat = categories.isNotEmpty ? categories.first : null;
      final defaultColor = defaultCat != null
          ? (appState.getEventTagColor(defaultCat) ?? 0xFF2196F3)
          : 0xFF2196F3;
      drafts.add(
        _LimitRowDraft(
          id: IdGenerator.generate('wlimit_${drafts.length}'),
          title: defaultCat ?? '',
          targetHours: 3.0,
          linkType: defaultCat != null ? 'CATEGORY' : 'KEYWORD',
          linkedCategory: defaultCat,
          colorValue: defaultColor,
        ),
      );
    }

    if (drafts.isEmpty) {
      addNewRow();
    }

    await showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final isDark = appState.isDarkMode;

            return Dialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 20,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 540,
                  maxHeight: 640,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Başlık
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.indigo.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.flag_rounded,
                              color: Colors.indigo,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Haftalık Ödev & Limit Ayarları',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  'Her satıra kategori, proje veya kelime bağlayıp haftalık saat limiti girin.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.white60
                                        : Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: () => Navigator.pop(dialogCtx),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),

                    // Satır Satır Ödev Listesi
                    Flexible(
                      child: drafts.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'Henüz haftalık ödev satırı eklenmedi.',
                                style: TextStyle(color: Colors.grey),
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(12),
                              itemCount: drafts.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (ctx, index) {
                                final row = drafts[index];

                                Color rowColor = Color(row.colorValue);
                                if (row.linkType == 'CATEGORY' &&
                                    row.linkedCategory != null) {
                                  rowColor = Color(
                                    appState.getEventTagColor(
                                          row.linkedCategory!,
                                        ) ??
                                        row.colorValue,
                                  );
                                } else if (row.linkType == 'PROJECT' &&
                                    row.linkedProjectId != null) {
                                  final p = activeProjects
                                      .where((pr) => pr.id == row.linkedProjectId)
                                      .firstOrNull;
                                  if (p != null) {
                                    rowColor = Color(
                                      appState.getEventTagColor(p.tag) ??
                                          p.colorValue,
                                    );
                                  }
                                }

                                return Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF1F222A)
                                        : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: rowColor.withValues(alpha: 0.45),
                                      width: 1.1,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Üst Satır: Sıra No + Bağlantı Tipi + Sil
                                      Row(
                                        children: [
                                          Container(
                                            width: 22,
                                            height: 22,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              color: rowColor.withValues(
                                                alpha: 0.18,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              '${index + 1}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: rowColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: SingleChildScrollView(
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                children: [
                                                  _buildLinkTypeChip(
                                                    label: 'Kategori',
                                                    icon: Icons.label_outline,
                                                    selected:
                                                        row.linkType ==
                                                        'CATEGORY',
                                                    onTap: () {
                                                      setDialogState(() {
                                                        row.linkType =
                                                            'CATEGORY';
                                                        if (row.linkedCategory ==
                                                                null &&
                                                            categories
                                                                .isNotEmpty) {
                                                          row.linkedCategory =
                                                              categories.first;
                                                          row.titleCtrl.text =
                                                              categories.first;
                                                          row.colorValue =
                                                              appState.getEventTagColor(
                                                                    categories
                                                                        .first,
                                                                  ) ??
                                                                  row.colorValue;
                                                        }
                                                      });
                                                    },
                                                  ),
                                                  const SizedBox(width: 5),
                                                  _buildLinkTypeChip(
                                                    label: 'Proje',
                                                    icon: Icons
                                                        .rocket_launch_outlined,
                                                    selected:
                                                        row.linkType ==
                                                        'PROJECT',
                                                    onTap: () {
                                                      setDialogState(() {
                                                        row.linkType =
                                                            'PROJECT';
                                                        if (row.linkedProjectId ==
                                                                null &&
                                                            activeProjects
                                                                .isNotEmpty) {
                                                          final p =
                                                              activeProjects
                                                                  .first;
                                                          row.linkedProjectId =
                                                              p.id;
                                                          row.titleCtrl.text =
                                                              p.title;
                                                          row.colorValue =
                                                              appState.getEventTagColor(
                                                                    p.tag,
                                                                  ) ??
                                                                  p.colorValue;
                                                        }
                                                      });
                                                    },
                                                  ),
                                                  const SizedBox(width: 5),
                                                  _buildLinkTypeChip(
                                                    label: 'Kelime',
                                                    icon: Icons.text_fields,
                                                    selected:
                                                        row.linkType ==
                                                        'KEYWORD',
                                                    onTap: () {
                                                      setDialogState(() {
                                                        row.linkType =
                                                            'KEYWORD';
                                                        if (row.keywordCtrl.text
                                                                .isEmpty &&
                                                            row.titleCtrl.text
                                                                .isNotEmpty) {
                                                          row.keywordCtrl.text =
                                                              row.titleCtrl
                                                                  .text;
                                                        }
                                                      });
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 18,
                                              color: Colors.redAccent,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 28,
                                              minHeight: 28,
                                            ),
                                            tooltip: 'Satırı Sil',
                                            onPressed: () {
                                              setDialogState(() {
                                                drafts[index].dispose();
                                                drafts.removeAt(index);
                                              });
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),

                                      // Alt Satır: Hedef Seçimi (Kategori / Proje / Kelime) + Saat Limiti
                                      Row(
                                        children: [
                                          Expanded(
                                            child: row.linkType == 'CATEGORY'
                                                ? DropdownButtonFormField<
                                                    String
                                                  >(
                                                    initialValue:
                                                        categories.contains(
                                                          row.linkedCategory,
                                                        )
                                                        ? row.linkedCategory
                                                        : (categories.isNotEmpty
                                                              ? categories.first
                                                              : null),
                                                    isExpanded: true,
                                                    decoration: InputDecoration(
                                                      labelText: 'Kategori',
                                                      isDense: true,
                                                      contentPadding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 8,
                                                          ),
                                                      border: OutlineInputBorder(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              8,
                                                            ),
                                                      ),
                                                    ),
                                                    items: categories.map((cat) {
                                                      final c = Color(
                                                        appState.getEventTagColor(
                                                              cat,
                                                            ) ??
                                                            0xFF2196F3,
                                                      );
                                                      return DropdownMenuItem(
                                                        value: cat,
                                                        child: Row(
                                                          children: [
                                                            Container(
                                                              width: 10,
                                                              height: 10,
                                                              decoration:
                                                                  BoxDecoration(
                                                                    color: c,
                                                                    shape: BoxShape
                                                                        .circle,
                                                                  ),
                                                            ),
                                                            const SizedBox(
                                                              width: 6,
                                                            ),
                                                            Expanded(
                                                              child: Text(
                                                                cat,
                                                                style: const TextStyle(
                                                                  fontSize:
                                                                      12.5,
                                                                ),
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      );
                                                    }).toList(),
                                                    onChanged: (val) {
                                                      setDialogState(() {
                                                        row.linkedCategory =
                                                            val;
                                                        if (val != null) {
                                                          row.titleCtrl.text =
                                                              val;
                                                          row.colorValue =
                                                              appState.getEventTagColor(
                                                                    val,
                                                                  ) ??
                                                                  0xFF2196F3;
                                                        }
                                                      });
                                                    },
                                                  )
                                                : (row.linkType == 'PROJECT'
                                                      ? (activeProjects.isEmpty
                                                            ? const Text(
                                                                'Aktif proje yok',
                                                                style: TextStyle(
                                                                  fontSize: 12,
                                                                  color: Colors
                                                                      .orange,
                                                                ),
                                                              )
                                                            : DropdownButtonFormField<
                                                                String
                                                              >(
                                                                initialValue:
                                                                    activeProjects.any(
                                                                      (p) =>
                                                                          p.id ==
                                                                          row.linkedProjectId,
                                                                    )
                                                                    ? row.linkedProjectId
                                                                    : activeProjects
                                                                          .first
                                                                          .id,
                                                                isExpanded:
                                                                    true,
                                                                decoration: InputDecoration(
                                                                  labelText:
                                                                      'Proje',
                                                                  isDense: true,
                                                                  contentPadding:
                                                                      const EdgeInsets.symmetric(
                                                                        horizontal:
                                                                            10,
                                                                        vertical:
                                                                            8,
                                                                      ),
                                                                  border: OutlineInputBorder(
                                                                    borderRadius:
                                                                        BorderRadius.circular(
                                                                          8,
                                                                        ),
                                                                  ),
                                                                ),
                                                                items: activeProjects.map((
                                                                  Project p,
                                                                ) {
                                                                  final c = Color(
                                                                    appState.getEventTagColor(
                                                                          p.tag,
                                                                        ) ??
                                                                        p.colorValue,
                                                                  );
                                                                  return DropdownMenuItem(
                                                                    value: p.id,
                                                                    child: Row(
                                                                      children: [
                                                                        Container(
                                                                          width:
                                                                              10,
                                                                          height:
                                                                              10,
                                                                          decoration: BoxDecoration(
                                                                            color:
                                                                                c,
                                                                            shape:
                                                                                BoxShape.circle,
                                                                          ),
                                                                        ),
                                                                        const SizedBox(
                                                                          width:
                                                                              6,
                                                                        ),
                                                                        Expanded(
                                                                          child: Text(
                                                                            p.title,
                                                                            style: const TextStyle(
                                                                              fontSize:
                                                                                  12.5,
                                                                            ),
                                                                            overflow:
                                                                                TextOverflow.ellipsis,
                                                                          ),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                  );
                                                                }).toList(),
                                                                onChanged: (val) {
                                                                  setDialogState(() {
                                                                    row.linkedProjectId =
                                                                        val;
                                                                    final p = activeProjects
                                                                        .where(
                                                                          (pr) =>
                                                                              pr.id ==
                                                                              val,
                                                                        )
                                                                        .firstOrNull;
                                                                    if (p !=
                                                                        null) {
                                                                      row.titleCtrl.text =
                                                                          p.title;
                                                                      row.colorValue =
                                                                          appState.getEventTagColor(
                                                                                p.tag,
                                                                              ) ??
                                                                              p.colorValue;
                                                                    }
                                                                  });
                                                                },
                                                              ))
                                                      : TextField(
                                                          controller:
                                                              row.keywordCtrl,
                                                          style:
                                                              const TextStyle(
                                                                fontSize: 12.5,
                                                              ),
                                                          decoration: InputDecoration(
                                                            labelText:
                                                                'Log Başlığı / Kelime',
                                                            hintText:
                                                                'Örn: Kitap Okuma, Spor',
                                                            hintStyle:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                ),
                                                            isDense: true,
                                                            contentPadding:
                                                                const EdgeInsets.symmetric(
                                                                  horizontal:
                                                                      10,
                                                                  vertical: 10,
                                                                ),
                                                            border: OutlineInputBorder(
                                                              borderRadius:
                                                                  BorderRadius.circular(
                                                                    8,
                                                                  ),
                                                            ),
                                                          ),
                                                          onChanged: (v) {
                                                            row.titleCtrl.text =
                                                                v;
                                                          },
                                                        )),
                                          ),
                                          const SizedBox(width: 8),
                                          SizedBox(
                                            width: 82,
                                            child: TextField(
                                              controller: row.hoursCtrl,
                                              keyboardType:
                                                  const TextInputType.numberWithOptions(
                                                    decimal: true,
                                                  ),
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                              ),
                                              decoration: InputDecoration(
                                                labelText: 'Limit',
                                                suffixText: 'sa',
                                                suffixStyle: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.indigo,
                                                ),
                                                isDense: true,
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 10,
                                                    ),
                                                border: OutlineInputBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),

                    const Divider(height: 1),
                    // Alt Aksiyon Barı: + Satır Ekle + İptal / Kaydet
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Row(
                        children: [
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.indigo.withValues(
                                alpha: 0.1,
                              ),
                              foregroundColor: Colors.indigo,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            onPressed: () {
                              setDialogState(() {
                                addNewRow();
                              });
                            },
                            icon: const Icon(Icons.add, size: 17),
                            label: const Text(
                              'Satır Ekle',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => Navigator.pop(dialogCtx),
                            child: const Text('İptal'),
                          ),
                          const SizedBox(width: 6),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.indigo,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.check, size: 17),
                            label: const Text('Kaydet'),
                            onPressed: () {
                              final List<WeeklyHourLimit> saved = [];
                              for (final row in drafts) {
                                final hours =
                                    double.tryParse(
                                      row.hoursCtrl.text
                                          .trim()
                                          .replaceAll(',', '.'),
                                    ) ??
                                    0.0;
                                if (hours <= 0) continue;

                                String title = row.titleCtrl.text.trim();
                                String? cat;
                                String? projId;
                                String? kw;
                                int col = row.colorValue;

                                if (row.linkType == 'CATEGORY') {
                                  cat = categories.contains(row.linkedCategory)
                                      ? row.linkedCategory
                                      : (categories.isNotEmpty
                                            ? categories.first
                                            : null);
                                  if (cat == null) continue;
                                  if (title.isEmpty) title = cat;
                                  col =
                                      appState.getEventTagColor(cat) ??
                                      0xFF2196F3;
                                } else if (row.linkType == 'PROJECT') {
                                  final p = activeProjects
                                      .where((pr) => pr.id == row.linkedProjectId)
                                      .firstOrNull;
                                  final targetP =
                                      p ??
                                      (activeProjects.isNotEmpty
                                          ? activeProjects.first
                                          : null);
                                  if (targetP == null) continue;
                                  projId = targetP.id;
                                  if (title.isEmpty) title = targetP.title;
                                  col =
                                      appState.getEventTagColor(targetP.tag) ??
                                      targetP.colorValue;
                                } else {
                                  kw = row.keywordCtrl.text.trim();
                                  if (kw.isEmpty) continue;
                                  title = kw;
                                  col = 0xFF5C6BC0;
                                }

                                saved.add(
                                  WeeklyHourLimit(
                                    id: row.id,
                                    title: title,
                                    targetHours: hours,
                                    linkType: row.linkType,
                                    linkedCategory: cat,
                                    linkedProjectId: projId,
                                    linkedKeyword: kw,
                                    colorValue: col,
                                  ),
                                );
                              }

                              appState.setWeeklyHourLimits(saved);
                              Navigator.pop(dialogCtx);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    for (final d in drafts) {
      d.dispose();
    }
  }

  Widget _buildLinkTypeChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? Colors.indigo
              : Colors.indigo.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: selected ? Colors.white : Colors.indigo,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : Colors.indigo,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeeklyLimitsCard(
    BuildContext context,
    AppState appState,
    List<DateTime> weekDays,
    List<_EventSpan> weekSpans,
    bool isDark,
  ) {
    final limits = appState.weeklyHourLimits;
    int completedCount = 0;

    final List<Map<String, dynamic>> computedRows = [];
    for (final limit in limits) {
      final actualHours = _computeHoursForLimit(limit, weekSpans, weekDays);
      final isDone = actualHours >= limit.targetHours - 0.001;
      if (isDone) completedCount++;
      final progress = limit.targetHours > 0
          ? (actualHours / limit.targetHours).clamp(0.0, 1.0)
          : 0.0;
      final remaining = (limit.targetHours - actualHours).clamp(0.0, 9999.0);

      Color resolvedColor = Color(limit.colorValue);
      String sourceLabel = '';
      if (limit.linkType == 'CATEGORY' && limit.linkedCategory != null) {
        resolvedColor = Color(
          appState.getEventTagColor(limit.linkedCategory!) ?? limit.colorValue,
        );
        sourceLabel = 'Kategori: ${limit.linkedCategory}';
      } else if (limit.linkType == 'PROJECT' && limit.linkedProjectId != null) {
        final proj = appState.projects
            .where((p) => p.id == limit.linkedProjectId)
            .firstOrNull;
        if (proj != null) {
          resolvedColor = Color(
            appState.getEventTagColor(proj.tag) ?? proj.colorValue,
          );
          sourceLabel = 'Proje: ${proj.title}';
        } else {
          sourceLabel = 'Proje';
        }
      } else {
        sourceLabel = 'Kelime: ${limit.linkedKeyword ?? limit.title}';
      }

      computedRows.add({
        'limit': limit,
        'actual': actualHours,
        'isDone': isDone,
        'progress': progress,
        'remaining': remaining,
        'color': resolvedColor,
        'source': sourceLabel,
      });
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.flag_rounded, color: Colors.indigo, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Haftalık Ödevler & Limitler',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (limits.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: completedCount == limits.length
                                    ? Colors.green.withValues(alpha: 0.16)
                                    : Colors.indigo.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$completedCount/${limits.length} Tamamlandı',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: completedCount == limits.length
                                      ? Colors.green.shade700
                                      : Colors.indigo,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        'Hafta: ${_formatDateRange(weekDays)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white54 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: Colors.indigo.withValues(alpha: 0.1),
                    foregroundColor: Colors.indigo,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () => _showWeeklyLimitsDialog(context, appState),
                  icon: const Icon(Icons.tune, size: 15),
                  label: Text(
                    limits.isEmpty ? 'Limit Ekle' : 'Ayarla',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),

            if (limits.isEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? Colors.white12 : Colors.grey.shade200,
                  ),
                ),
                child: Text(
                  'Haftalık saat limitleri tanımlayarak (ör. Spor: 5 saat, Kitap Okuma: 3 saat) haftalık planınızın hedeflere ulaşıp ulaşmadığını takip edin.',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white60 : Colors.black54,
                  ),
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              ...computedRows.map((entry) {
                final WeeklyHourLimit limit = entry['limit'] as WeeklyHourLimit;
                final double actual = entry['actual'] as double;
                final bool isDone = entry['isDone'] as bool;
                final double progress = entry['progress'] as double;
                final double remaining = entry['remaining'] as double;
                final Color col = entry['color'] as Color;
                final String sourceLabel = entry['source'] as String;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDone
                        ? Colors.green.withValues(alpha: isDark ? 0.12 : 0.07)
                        : (isDark
                              ? Colors.white.withValues(alpha: 0.04)
                              : Colors.grey.shade50),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDone
                          ? Colors.green.withValues(alpha: 0.45)
                          : (isDark ? Colors.white12 : Colors.grey.shade200),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: col,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  limit.title,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  sourceLabel,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: isDark
                                        ? Colors.white54
                                        : Colors.grey.shade600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDone
                                  ? Colors.green.shade600
                                  : Colors.orange.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isDone
                                      ? Icons.check_circle
                                      : Icons.hourglass_bottom_rounded,
                                  size: 13,
                                  color: isDone
                                      ? Colors.white
                                      : Colors.orange.shade800,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isDone
                                      ? 'Tamamlandı'
                                      : 'Tamamlanmadı (${_formatHours(remaining)} sa eksik)',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isDone
                                        ? Colors.white
                                        : Colors.orange.shade900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 7,
                                backgroundColor: isDark
                                    ? Colors.white12
                                    : Colors.grey.shade200,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  isDone ? Colors.green.shade600 : col,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '${_formatHours(actual)} / ${_formatHours(limit.targetHours)} sa',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: isDone
                                  ? Colors.green.shade700
                                  : (isDark ? Colors.white70 : Colors.black87),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = Provider.of<AppState>(context);
    final events = appState.events;
    final isDark = appState.isDarkMode;
    final categories = appState.eventTags;

    // Seçili takvim haftası (Pazartesi–Pazar veya firstDayOfWeek)
    final weekDays = _getCalendarWeekDays(
      _focusedDate,
      appState.firstDayOfWeek,
    );

    // Get filter days based on selected time range
    List<DateTime> filterDays = [];
    if (_timeRange == 'Günlük') {
      filterDays = [
        DateTime(_focusedDate.year, _focusedDate.month, _focusedDate.day),
      ];
    } else if (_timeRange == 'Haftalık') {
      filterDays = weekDays;
    } else {
      filterDays = _getMonthDays(_focusedDate);
    }

    // Tablo gösterim sırası: Haftalıkta Pzt → Paz kronolojik, diğerlerinde yeniden eskiye
    final displayedDays = _timeRange == 'Haftalık'
        ? filterDays
        : filterDays.reversed.toList();

    final rangeStart = DateTime(
      filterDays.first.year,
      filterDays.first.month,
      filterDays.first.day,
    );
    final rangeEnd = DateTime(
      filterDays.last.year,
      filterDays.last.month,
      filterDays.last.day,
      23,
      59,
      59,
      999,
    );
    final rangeSpans = _expandEventsForRange(events, rangeStart, rangeEnd);

    final weekStart = DateTime(
      weekDays.first.year,
      weekDays.first.month,
      weekDays.first.day,
    );
    final weekEnd = DateTime(
      weekDays.last.year,
      weekDays.last.month,
      weekDays.last.day,
      23,
      59,
      59,
      999,
    );
    final weekSpans = _timeRange == 'Haftalık'
        ? rangeSpans
        : _expandEventsForRange(events, weekStart, weekEnd);

    // Calculate total hours per category in selected range
    final Map<String, double> categoryHours = {};
    double totalHours = 0.0;
    for (var cat in categories) {
      double catSum = 0.0;
      for (var day in filterDays) {
        catSum += _getCategoryHoursForDay(rangeSpans, cat, day);
      }
      if (catSum > 0) {
        categoryHours[cat] = catSum;
        totalHours += catSum;
      }
    }

    const weekdayShort = ['', 'Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
    const months = [
      '', 'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz',
      'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Etkinlik Analizi'),
        actions: [
          TextButton.icon(
            onPressed: () => _showWeeklyLimitsDialog(context, appState),
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: const Text(
              'Haftalık Limitler',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // Date Picker & Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios, size: 16),
                    onPressed: () {
                      setState(() {
                        if (_timeRange == 'Günlük') {
                          _focusedDate =
                              _focusedDate.subtract(const Duration(days: 1));
                        } else if (_timeRange == 'Haftalık') {
                          _focusedDate =
                              _focusedDate.subtract(const Duration(days: 7));
                        } else {
                          _focusedDate = DateTime(
                            _focusedDate.year,
                            _focusedDate.month - 1,
                            1,
                          );
                        }
                      });
                    },
                  ),
                  Text(
                    _formatDateRange(filterDays),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_forward_ios, size: 16),
                    onPressed: () {
                      setState(() {
                        if (_timeRange == 'Günlük') {
                          _focusedDate =
                              _focusedDate.add(const Duration(days: 1));
                        } else if (_timeRange == 'Haftalık') {
                          _focusedDate =
                              _focusedDate.add(const Duration(days: 7));
                        } else {
                          _focusedDate = DateTime(
                            _focusedDate.year,
                            _focusedDate.month + 1,
                            1,
                          );
                        }
                      });
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.calendar_month, color: Colors.blue),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _focusedDate,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (picked != null) {
                        setState(() => _focusedDate = picked);
                      }
                    },
                  ),
                ],
              ),
              TextButton(
                onPressed: () {
                  setState(() => _focusedDate = DateTime.now());
                },
                child: const Text('Bugün', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Haftalık Boş Vakit + Bu Hafta Kalan Süre Alanı
          _buildWeeklyFreeTimeRow(weekDays, weekSpans, isDark),
          const SizedBox(height: 12),

          // Haftalık Ödevler & Saat Limitleri Kartı
          _buildWeeklyLimitsCard(
            context,
            appState,
            weekDays,
            weekSpans,
            isDark,
          ),
          const SizedBox(height: 16),

          // Circle Chart Card
          Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                children: [
                  Center(
                    child: CustomPaint(
                      painter: PieChartPainter(
                        totalHours > 0
                            ? categoryHours.entries.map((entry) {
                                final catColor =
                                    appState.getEventTagColor(entry.key) ??
                                    0xFF2196F3;
                                return PieChartSegment(
                                  color: Color(catColor),
                                  percentage: entry.value / totalHours,
                                );
                              }).toList()
                            : [
                                PieChartSegment(
                                  color: Colors.grey.shade400,
                                  percentage: 1.0,
                                ),
                              ],
                      ),
                      child: Container(
                        width: 140,
                        height: 140,
                        alignment: Alignment.center,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Toplam',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.white70 : Colors.black54,
                              ),
                            ),
                            Text(
                              '${totalHours.toStringAsFixed(1)} sa',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (categoryHours.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: categoryHours.entries.map((entry) {
                        final cat = entry.key;
                        final value = entry.value;
                        final percentage =
                            totalHours > 0 ? (value / totalHours) * 100 : 0.0;
                        final catColor =
                            appState.getEventTagColor(cat) ?? 0xFF2196F3;
                        return Text(
                          '$cat %${percentage.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(catColor),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // Pill Filters: Daily, Weekly, Monthly
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: ['Günlük', 'Haftalık', 'Aylık'].map((label) {
                      final isSelected = _timeRange == label;
                      return GestureDetector(
                        onTap: () => setState(() => _timeRange = label),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? Colors.blue.shade100
                                : (isDark
                                      ? Colors.grey.shade800
                                      : Colors.grey.shade200),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.blue
                                  : Colors.transparent,
                            ),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              color: isSelected
                                  ? Colors.blue.shade800
                                  : (isDark ? Colors.white70 : Colors.black87),
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Scrollable Grid Table for Event Category Matrix
          if (categories.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: Center(child: Text('Herhangi bir kategori bulunmuyor.')),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Table(
                    columnWidths: {
                      0: const FixedColumnWidth(96),
                      for (int i = 0; i < categories.length; i++)
                        i + 1: const FixedColumnWidth(95),
                    },
                    border: TableBorder(
                      left: BorderSide(
                        color: isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                      right: BorderSide(
                        color: isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                      bottom: BorderSide(
                        color: isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                      horizontalInside: BorderSide(
                        color: isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                      verticalInside: BorderSide(
                        color: isDark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                    ),
                    children: [
                      // Header Row
                      TableRow(
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.grey.shade900
                              : Colors.grey.shade100,
                        ),
                        children: [
                          _buildHeaderCell('Tarih'),
                          ...categories.map((cat) => _buildHeaderCell(cat)),
                        ],
                      ),

                      // Total Row
                      TableRow(
                        children: [
                          _buildRowLabel('Toplam Süre'),
                          ...categories.map((cat) {
                            final hours = categoryHours[cat] ?? 0.0;
                            return _buildValueCell(
                              '${hours.toStringAsFixed(1)} sa',
                            );
                          }),
                        ],
                      ),

                      // Individual Days Rows
                      ...displayedDays.map((day) {
                        final dateLabel =
                            '${day.day} ${months[day.month]} (${weekdayShort[day.weekday]})';

                        return TableRow(
                          children: [
                            _buildRowLabel(dateLabel, isBold: true),
                            ...categories.map((cat) {
                              final hours = _getCategoryHoursForDay(
                                rangeSpans,
                                cat,
                                day,
                              );
                              return _buildValueCell(
                                hours > 0 ? '${hours.toStringAsFixed(1)} sa' : '-',
                              );
                            }),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHeaderCell(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildRowLabel(String text, {bool isBold = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
      alignment: Alignment.center,
      child: Text(
        text,
        style: TextStyle(
          fontWeight: isBold ? FontWeight.bold : FontWeight.w500,
          fontSize: 11.5,
          color: Colors.blueGrey,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }

  Widget _buildValueCell(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      alignment: Alignment.center,
      child: Text(
        text,
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

class PieChartSegment {
  final Color color;
  final double percentage;

  PieChartSegment({required this.color, required this.percentage});
}

class PieChartPainter extends CustomPainter {
  final List<PieChartSegment> segments;

  PieChartPainter(this.segments);

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = size.width / 2;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final Rect rect = Rect.fromCircle(center: center, radius: radius);

    double startAngle = -3.141592653589793 / 2; // Start from top (-90 degrees)

    for (final segment in segments) {
      final sweepAngle = segment.percentage * 2 * 3.141592653589793;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 14
        ..color = segment.color
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(rect, startAngle, sweepAngle, false, paint);
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
