import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';
import '../providers/app_state.dart';
import '../models/project.dart';
import '../models/task_item.dart';
import 'task_form_screen.dart';

String? _sanitizeRRule(String? rule, DateTime startDate) {
  if (rule == null || rule.isEmpty) return rule;
  String sanitized = rule;
  if (sanitized.contains('FREQ=WEEKLY') && !sanitized.contains('BYDAY=')) {
    const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final weekday = startDate.weekday;
    if (weekday >= 1 && weekday <= 7) {
      sanitized = '$sanitized;BYDAY=${days[weekday - 1]}';
    }
  }
  if (sanitized.contains('FREQ=MONTHLY') &&
      !sanitized.contains('BYMONTHDAY=') &&
      !sanitized.contains('BYDAY=')) {
    sanitized = '$sanitized;BYMONTHDAY=${startDate.day}';
  }
  if (sanitized.contains('FREQ=YEARLY') && !sanitized.contains('BYMONTH=')) {
    sanitized =
        '$sanitized;BYMONTH=${startDate.month};BYMONTHDAY=${startDate.day}';
  }
  return sanitized;
}

/// Returns the next active (non-exception) occurrence date of a recurring task,
/// or null when all occurrences have been exhausted.
/// For non-recurring tasks simply returns task.from.
DateTime? _getNextActiveOccurrenceDate(dynamic task) {
  if (task is! TaskItem) return task?.from;
  if (task.recurrenceRule == null || task.recurrenceRule!.isEmpty || task.from == null) {
    return task.from;
  }
  try {
    final sanitizedRule = _sanitizeRRule(task.recurrenceRule, task.from!);
    if (sanitizedRule == null) return task.from;

    // Use a wide window: from the task start up to ~10 years.
    // The recurrence rule's COUNT/UNTIL will naturally limit the result set.
    final searchEnd = task.from!.add(const Duration(days: 3650));

    final occurrences = SfCalendar.getRecurrenceDateTimeCollection(
      sanitizedRule,
      task.from!,
      specificStartDate: task.from!,
      specificEndDate: searchEnd,
    );

    for (var occ in occurrences) {
      final occDate = occ.toLocal();
      final isException = task.recurrenceExceptionDates?.any(
        (ex) =>
            ex.year == occDate.year &&
            ex.month == occDate.month &&
            ex.day == occDate.day,
      ) ?? false;
      if (!isException) {
        return occDate; // first non-completed occurrence
      }
    }
    // All occurrences are in the exception list → series fully completed
    return null;
  } catch (_) {}
  // Fallback for any parsing error – keep showing
  return task.from;
}

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _selectedTab = 'Tümü';
  String _sortMode = 'CREATED_DATE'; // 'CUSTOM' (Benim sıralamam), 'DATE', 'IMPORTANCE', 'CREATED_DATE'
  final Set<String> _animatingTaskIds = {};

  String _getRelativeDateString(DateTime? date) {
    if (date == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final taskDay = DateTime(date.year, date.month, date.day);
    final diff = today.difference(taskDay).inDays;
    if (diff == 0) {
      return 'Bugün';
    } else if (diff == 1) {
      return 'Dün';
    } else if (diff == -1) {
      return 'Yarın';
    } else if (diff > 1) {
      return '$diff gün önce';
    } else {
      return '${diff.abs()} gün sonra';
    }
  }

  String _getRecurrenceText(String rule) {
    if (rule.contains('FREQ=DAILY')) return 'Günlük';
    if (rule.contains('FREQ=WEEKLY')) {
      final daysMap = {
        'MO': 'Pzt', 'TU': 'Sal', 'WE': 'Çar',
        'TH': 'Per', 'FR': 'Cum', 'SA': 'Cmt', 'SU': 'Paz',
      };
      String days = '';
      daysMap.forEach((key, val) {
        if (rule.contains(key)) {
          if (days.isNotEmpty) days += ', ';
          days += val;
        }
      });
      return 'Haftalık${days.isNotEmpty ? ' ($days)' : ''}';
    }
    if (rule.contains('FREQ=MONTHLY')) return 'Aylık';
    if (rule.contains('FREQ=YEARLY')) return 'Yıllık';
    return 'Tekrarlayan';
  }

  Widget _buildTaskCard(
    BuildContext context,
    dynamic task,
    bool isDark,
    AppState appState,
  ) {
    final isCompleted = _animatingTaskIds.contains(task.id)
        ? !task.isCompleted
        : task.isCompleted;
    final taskFrom = _getNextActiveOccurrenceDate(task);
    final dateLabel = taskFrom != null
        ? '${taskFrom.day}/${taskFrom.month}/${taskFrom.year}'
        : 'Tarihsiz';
    final relativeStr = _getRelativeDateString(taskFrom);
    final isOverdue = taskFrom != null &&
        taskFrom.isBefore(DateTime.now()) &&
        !isCompleted &&
        relativeStr.contains('önce');

    final project = appState.projects.firstWhere(
      (p) => p.id == task.projectId,
      orElse: () => const Project(
        id: '', title: '', colorValue: 0xFF2196F3,
        evaluationType: 'PERCENTAGE', targetValue: 100.0,
      ),
    );
    final circleColor = task.projectId != null
        ? Color(project.colorValue)
        : (task.importance == 2
            ? Colors.red
            : (task.importance == 1 ? Colors.orange : Colors.blue));

    final isSelectedResult = appState.searchQuery.isNotEmpty &&
        appState.searchResults.isNotEmpty &&
        appState.searchResultIndex < appState.searchResults.length &&
        appState.searchResults[appState.searchResultIndex] is TaskItem &&
        appState.searchResults[appState.searchResultIndex].id == task.id;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey.shade900 : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: task.isInProgress
            ? Border.all(color: Colors.amber.shade700, width: 2.0)
            : (isSelectedResult
                ? Border.all(color: Colors.blue.shade500, width: 2.5)
                : Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade200, width: 1.0)),
        boxShadow: [
          BoxShadow(
            color: task.isInProgress
                ? Colors.amber.withOpacity(0.15)
                : (isSelectedResult
                    ? Colors.blue.withOpacity(0.2)
                    : Colors.black.withOpacity(0.03)),
            blurRadius: (task.isInProgress || isSelectedResult) ? 8 : 4,
            spreadRadius: (task.isInProgress || isSelectedResult) ? 2 : 0,
            offset: (task.isInProgress || isSelectedResult) ? const Offset(0, 0) : const Offset(0, 2),
          ),
        ],
      ),
      child: ListTile(
        leading: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GestureDetector(
              onTap: () async {
                if (_animatingTaskIds.contains(task.id)) return;
                setState(() {
                  _animatingTaskIds.add(task.id);
                });
                await Future.delayed(const Duration(milliseconds: 750));
                final hasRecurrence = task.recurrenceRule != null &&
                    task.recurrenceRule!.isNotEmpty;
                if (hasRecurrence && !task.isCompleted && taskFrom != null) {
                  final toggleId =
                      'occ_${task.id}_${taskFrom.millisecondsSinceEpoch}';
                  appState.toggleTaskCompletion(toggleId);
                  setState(() {
                    _animatingTaskIds.remove(task.id);
                  });
                } else {
                  appState.toggleTaskCompletion(task.id);
                  setState(() {
                    _animatingTaskIds.remove(task.id);
                  });
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeInOut,
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: circleColor, width: 2),
                  color: isCompleted ? circleColor : Colors.transparent,
                ),
                child: AnimatedScale(
                  scale: isCompleted ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutBack,
                  child: const Icon(Icons.check, size: 14, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: () {
                final hasRecurrence = task.recurrenceRule != null &&
                    task.recurrenceRule!.isNotEmpty;
                if (hasRecurrence && !task.isInProgress && taskFrom != null) {
                  final toggleId =
                      'occ_${task.id}_${taskFrom.millisecondsSinceEpoch}';
                  appState.toggleTaskInProgress(toggleId);
                } else {
                  appState.toggleTaskInProgress(task.id);
                }
              },
              child: Icon(
                task.isInProgress ? Icons.hourglass_full : Icons.hourglass_empty,
                size: 16,
                color: task.isInProgress ? Colors.amber.shade700 : Colors.blueGrey,
              ),
            ),
          ],
        ),
        title: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 250),
          style: TextStyle(
            decoration: isCompleted ? TextDecoration.lineThrough : TextDecoration.none,
            color: isCompleted ? Colors.grey : (isDark ? Colors.white : Colors.black87),
            fontWeight: FontWeight.w600,
            fontSize: 16,
          ),
          child: Text(task.title),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (task.description.isNotEmpty)
              Text(task.description, style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.blue.shade900.withValues(alpha: 0.4) : Colors.blue.shade50,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isDark ? Colors.blue.shade700 : Colors.blue.shade200,
                            width: 0.8,
                          ),
                        ),
                        child: Text(
                          (task.subTag != null && task.subTag!.isNotEmpty)
                              ? '${task.tag} • ${task.subTag}'
                              : task.tag,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.blue.shade200 : Colors.blue.shade800,
                          ),
                        ),
                      ),
                      Text(
                        dateLabel,
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      ),
                      if (relativeStr.isNotEmpty) ...[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isOverdue
                                  ? Icons.warning_amber_rounded
                                  : Icons.calendar_today_outlined,
                              size: 11,
                              color: isOverdue
                                  ? Colors.red.shade700
                                  : Colors.blue.shade700,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              relativeStr,
                              style: TextStyle(
                                fontSize: 11,
                                color: isOverdue
                                    ? Colors.red.shade700
                                    : Colors.blue.shade700,
                                fontWeight:
                                    isOverdue ? FontWeight.bold : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (task.recurrenceRule != null &&
                          task.recurrenceRule!.isNotEmpty) ...[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.autorenew, size: 11, color: Colors.green.shade700),
                            const SizedBox(width: 2),
                            Text(
                              _getRecurrenceText(task.recurrenceRule!),
                              style:
                                  TextStyle(fontSize: 11, color: Colors.green.shade700),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => TaskFormScreen(existingTask: task),
                          ),
                        );
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
                        child: Icon(Icons.edit_note, size: 18, color: Colors.blueGrey),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () {
                        final hasRecurrence = task.recurrenceRule != null &&
                            task.recurrenceRule!.isNotEmpty;
                        if (hasRecurrence) {
                          _showRecurringTaskDeleteDialog(context, appState, task);
                        } else {
                          showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Görevi Sil'),
                              content: const Text(
                                  'Bu görevi silmek istediğinize emin misiniz?'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(context),
                                  child: const Text('Vazgeç'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.red),
                                  onPressed: () {
                                    final deleted = task;
                                    appState.deleteTask(task.id);
                                    Navigator.pop(context);
                                    _showUndoSnackBar(context, '"${deleted.title}" silindi', () {
                                      appState.addTask(deleted);
                                    });
                                  },
                                  child: const Text('Sil',
                                      style: TextStyle(color: Colors.white)),
                                ),
                              ],
                            ),
                          );
                        }
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
                        child: Icon(Icons.delete_outline, size: 16, color: Colors.red),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Gruplandırılmış görev listesi: her subTag kendi başlığı altında
  Widget _buildGroupedTaskList(
    BuildContext context,
    List tasks,
    bool isDark,
    AppState appState,
    String selectedTag,
  ) {
    // subTag'a göre grupla: null/empty subTag → "" bucket
    final Map<String, List> groups = {};

    for (final task in tasks) {
      final sub = (task.subTag != null && task.subTag!.trim().isNotEmpty)
          ? task.subTag!.trim()
          : '';
      groups.putIfAbsent(sub, () => []).add(task);
    }

    // Her grupta tamamlananları en alta taşı ve sıralamayı koru/uygula
    groups.forEach((key, list) {
      list.sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        // if completion status is the same, use the selected sortMode
        if (_sortMode == 'DATE') {
          if (a.from == null && b.from == null) return b.createdAt.compareTo(a.createdAt);
          if (a.from == null) return 1;
          if (b.from == null) return -1;
          final dateCompare = a.from!.compareTo(b.from!);
          if (dateCompare == 0) return b.createdAt.compareTo(a.createdAt);
          return dateCompare;
        } else if (_sortMode == 'IMPORTANCE') {
          final impCompare = b.importance.compareTo(a.importance);
          if (impCompare == 0) return b.createdAt.compareTo(a.createdAt);
          return impCompare;
        } else if (_sortMode == 'CREATED_DATE') {
          return b.createdAt.compareTo(a.createdAt);
        } else {
          // CUSTOM
          final orderMap = {
            for (var i = 0; i < appState.customTaskOrder.length; i++)
              appState.customTaskOrder[i]: i
          };
          final indexA = orderMap[a.id] ?? 999999;
          final indexB = orderMap[b.id] ?? 999999;
          final customCompare = indexA.compareTo(indexB);
          if (customCompare == 0) return b.createdAt.compareTo(a.createdAt);
          return customCompare;
        }
      });
    });

    // Sıralama: subTag'ı olmayanlar (boş) en üste, geri kalanlar alfabetik
    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty && b.isEmpty) return 0;
        if (a.isEmpty) return -1;
        if (b.isEmpty) return 1;
        return a.compareTo(b);
      });

    // Sadece tek bir grup ve adı "" ise (hiç subTag yok) → düz liste göster
    // Ayrıca "Tüm Tarihliler" veya "Tüm Tarihsizler" sekmelerinde kategori gruplamayı kaldırıyoruz.
    final hasSubGroups = (selectedTag != 'Tümü' && selectedTag != 'Tüm Tarihliler' && selectedTag != 'Tüm Tarihsizler' && selectedTag != 'Yapılanlar') &&
        (sortedKeys.length > 1 || (sortedKeys.length == 1 && sortedKeys.first.isNotEmpty));

    // Mevcut tab'ın tag değeri
    final currentTag = (selectedTag == 'Tümü' || selectedTag == 'Tüm Tarihliler' || selectedTag == 'Tüm Tarihsizler' || selectedTag == 'Yapılanlar') ? null : selectedTag;

    if (!hasSubGroups) {
      if (_sortMode == 'CUSTOM') {
        return ReorderableListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: tasks.length,
          itemBuilder: (ctx, i) {
            final task = tasks[i];
            return Container(
              key: ValueKey(task.id),
              child: _buildTaskCard(ctx, task, isDark, appState),
            );
          },
          onReorder: (oldIndex, newIndex) {
            setState(() {
              if (newIndex > oldIndex) {
                newIndex -= 1;
              }
              final item = tasks.removeAt(oldIndex);
              tasks.insert(newIndex, item);
              final newOrderIds = tasks.map((t) => t.id as String).toList();
              final currentOrder = List<String>.from(appState.customTaskOrder);
              currentOrder.removeWhere((id) => newOrderIds.contains(id));
              currentOrder.addAll(newOrderIds);
              appState.updateTaskOrder(currentOrder);
            });
          },
        );
      }
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: tasks.length,
        itemBuilder: (ctx, i) =>
            _buildTaskCard(ctx, tasks[i], isDark, appState),
      );
    }

    // Gruplandırılmış liste
    final List<Widget> items = [];
    for (final key in sortedKeys) {
      final groupTasks = groups[key]!;
      if (key.isNotEmpty) {
        // subTag başlık satırı — tıklanınca görev oluşturma formu açılır
        items.add(
          GestureDetector(
            onTap: () {
              final resolvedTag = currentTag ?? (groupTasks.isNotEmpty ? groupTasks.first.tag : null);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => TaskFormScreen(
                    initialTag: resolvedTag,
                    initialSubTag: key,
                  ),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Container(
                    width: 4,
                    height: 16,
                    decoration: BoxDecoration(
                      color: Colors.blue.shade400,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    key,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDark
                          ? Colors.blue.shade200
                          : Colors.blue.shade700,
                      letterSpacing: 0.4,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${groupTasks.where((t) => !t.isCompleted).length}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.blue.shade700,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade200, width: 0.8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add,
                          size: 12,
                          color: Colors.blue.shade700,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Görev Ekle',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      if (_sortMode == 'CUSTOM') {
        items.add(
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: groupTasks.length,
            itemBuilder: (ctx, i) {
              final task = groupTasks[i];
              return Container(
                key: ValueKey(task.id),
                child: _buildTaskCard(ctx, task, isDark, appState),
              );
            },
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) {
                  newIndex -= 1;
                }
                final item = groupTasks.removeAt(oldIndex);
                groupTasks.insert(newIndex, item);
                
                final List<String> newOrderIds = [];
                for (final k in sortedKeys) {
                  final gTasks = (k == key) ? groupTasks : (groups[k] ?? []);
                  newOrderIds.addAll(gTasks.map((t) => t.id as String));
                }
                
                final currentOrder = List<String>.from(appState.customTaskOrder);
                currentOrder.removeWhere((id) => newOrderIds.contains(id));
                currentOrder.addAll(newOrderIds);
                appState.updateTaskOrder(currentOrder);
              });
            },
          ),
        );
      } else {
        for (final task in groupTasks) {
          items.add(_buildTaskCard(context, task, isDark, appState));
        }
      }
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: items,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = Provider.of<AppState>(context);
    final tasks = appState.filteredTasks;
    final isDark = appState.isDarkMode;
    final isSearching = appState.searchQuery.trim().isNotEmpty;
    final searchQuery = appState.searchQuery.trim().toLowerCase();

    // Filter tasks: Eğer arama yapılıyorsa tüm kategorilerdeki bütün görevleri dahil et, aksi halde seçili sekmeyi filtrele
    final List displayedTasks;
    if (isSearching) {
      displayedTasks = appState.tasks.where((t) {
        if (t.isHidden && !appState.showHiddenEvents) return false;
        final matchTitle = t.title.toLowerCase().contains(searchQuery);
        final matchDetails = t.details.toLowerCase().contains(searchQuery);
        final matchTag = t.tag.toLowerCase().contains(searchQuery);
        final matchSubTag = (t.subTag ?? '').toLowerCase().contains(searchQuery);
        return matchTitle || matchDetails || matchTag || matchSubTag;
      }).toList();
    } else {
      displayedTasks = tasks.where((t) {
        if (_selectedTab == 'Tümü') return true;
        if (_selectedTab == 'Tüm Tarihliler') return t.from != null;
        if (_selectedTab == 'Tüm Tarihsizler') return t.from == null;
        if (_selectedTab == 'Yapılanlar') return t.isInProgress == true;
        return t.tag == _selectedTab;
      }).toList();
    }

    // Remove recurring tasks that have NO remaining active occurrences
    // (i.e. all COUNT occurrences are exhausted / UNTIL date passed).
    displayedTasks.removeWhere((t) {
      if (t.isCompleted) return false; // completed clones handled separately
      if (t.recurrenceRule == null || t.recurrenceRule!.isEmpty) return false;
      final nextOcc = _getNextActiveOccurrenceDate(t);
      return nextOcc == null; // null means series is fully done
    });

    // Unique seriesId filtering: If a series has an active (uncompleted) task,
    // hide all completed tasks from that same series.
    final activeSeriesIds = displayedTasks
        .where((t) => !t.isCompleted && t.seriesId.isNotEmpty)
        .map((t) => t.seriesId)
        .toSet();

    displayedTasks.removeWhere((t) =>
        t.isCompleted &&
        t.seriesId.isNotEmpty &&
        activeSeriesIds.contains(t.seriesId));

    // Sort tasks based on selected sortMode
    if (_sortMode == 'DATE') {
      displayedTasks.sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        final dateA = _getNextActiveOccurrenceDate(a);
        final dateB = _getNextActiveOccurrenceDate(b);
        if (dateA == null && dateB == null) return b.createdAt.compareTo(a.createdAt);
        if (dateA == null) return 1;
        if (dateB == null) return -1;
        final dateCompare = dateA.compareTo(dateB);
        if (dateCompare == 0) return b.createdAt.compareTo(a.createdAt);
        return dateCompare;
      });
    } else if (_sortMode == 'IMPORTANCE') {
      displayedTasks.sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        final impCompare = b.importance.compareTo(a.importance);
        if (impCompare == 0) return b.createdAt.compareTo(a.createdAt);
        return impCompare;
      });
    } else if (_sortMode == 'CREATED_DATE') {
      displayedTasks.sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        return b.createdAt.compareTo(a.createdAt);
      });
    } else {
      // CUSTOM order: Benim sıralamam
      final orderMap = {
        for (var i = 0; i < appState.customTaskOrder.length; i++)
          appState.customTaskOrder[i]: i
      };
      displayedTasks.sort((a, b) {
        if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
        final indexA = orderMap[a.id] ?? 999999;
        final indexB = orderMap[b.id] ?? 999999;
        final customCompare = indexA.compareTo(indexB);
        if (customCompare == 0) return b.createdAt.compareTo(a.createdAt);
        return customCompare;
      });
    }

    // Group tags
    final tabs = ['Tümü', 'Tüm Tarihliler', 'Tüm Tarihsizler', 'Yapılanlar', ...appState.taskTags];

    final now = DateTime.now();

    return Scaffold(
      appBar: null,
      body: Column(
        children: [
          // Actions row (refresh, sort, add)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
            child: Row(
              children: [
                // Date chip
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Text(
                    '${now.day}/${now.month}/${now.year}',
                    style: TextStyle(
                      color: Colors.blue.shade700,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Spacer(),
                // Refresh
                IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () async {
                    if (appState.firebaseUser != null) {
                      await appState.syncDataWithFirebase();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Veriler senkronize edildi.')),
                        );
                      }
                    }
                  },
                ),
                const SizedBox(width: 8),
                // Add task
                IconButton(
                  icon: const Icon(Icons.add, size: 20),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () {
                    final isAllTab = _selectedTab == 'Tümü' || _selectedTab == 'Tüm Tarihliler' || _selectedTab == 'Tüm Tarihsizler' || _selectedTab == 'Yapılanlar';
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TaskFormScreen(
                          initialTag: isAllTab ? null : _selectedTab,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                // Sort & more
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  padding: EdgeInsets.zero,
                  onSelected: (val) {
                    if (val == 'SORT_CUSTOM') {
                      setState(() => _sortMode = 'CUSTOM');
                    } else if (val == 'SORT_DATE') {
                      setState(() => _sortMode = 'DATE');
                    } else if (val == 'SORT_IMPORTANCE') {
                      setState(() => _sortMode = 'IMPORTANCE');
                    } else if (val == 'SORT_CREATED_DATE') {
                      setState(() => _sortMode = 'CREATED_DATE');
                    } else if (val == 'RENAME_LIST') {
                      _showRenameListDialog(context, appState, _selectedTab);
                    } else if (val == 'DELETE_LIST') {
                      _showDeleteListDialog(context, appState, _selectedTab);
                    } else if (val == 'DELETE_COMPLETED') {
                      _deleteCompletedTasks(context, appState, displayedTasks);
                    }
                  },
                  itemBuilder: (context) {
                    final isAllTab = _selectedTab == 'Tümü' || _selectedTab == 'Tüm Tarihliler' || _selectedTab == 'Tüm Tarihsizler' || _selectedTab == 'Yapılanlar';
                    return [
                      PopupMenuItem(
                        enabled: false,
                        child: Text(
                          'Sıralama ölçütü',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).primaryColor,
                          ),
                        ),
                      ),
                      PopupMenuItem(
                        value: 'SORT_CUSTOM',
                        child: Row(children: [
                          Icon(Icons.check, color: _sortMode == 'CUSTOM' ? Colors.blue : Colors.transparent, size: 18),
                          const SizedBox(width: 8),
                          const Text('Benim sıralamam'),
                        ]),
                      ),
                      PopupMenuItem(
                        value: 'SORT_DATE',
                        child: Row(children: [
                          Icon(Icons.check, color: _sortMode == 'DATE' ? Colors.blue : Colors.transparent, size: 18),
                          const SizedBox(width: 8),
                          const Text('Tarih'),
                        ]),
                      ),
                      PopupMenuItem(
                        value: 'SORT_IMPORTANCE',
                        child: Row(children: [
                          Icon(Icons.check, color: _sortMode == 'IMPORTANCE' ? Colors.blue : Colors.transparent, size: 18),
                          const SizedBox(width: 8),
                          const Text('Önem seviyesi'),
                        ]),
                      ),
                      PopupMenuItem(
                        value: 'SORT_CREATED_DATE',
                        child: Row(children: [
                          Icon(Icons.check, color: _sortMode == 'CREATED_DATE' ? Colors.blue : Colors.transparent, size: 18),
                          const SizedBox(width: 8),
                          const Text('Eklenme tarihi'),
                        ]),
                      ),
                      const PopupMenuDivider(),
                      if (!isAllTab) ...[
                        const PopupMenuItem(value: 'RENAME_LIST', child: Text('Listeyi yeniden adlandır')),
                        const PopupMenuItem(value: 'DELETE_LIST', child: Text('Listeyi sil')),
                        const PopupMenuDivider(),
                      ],
                      const PopupMenuItem(value: 'DELETE_COMPLETED', child: Text('Tamamlanan tüm görevleri sil')),
                    ];
                  },
                ),
              ],
            ),
          ),
          // Arama modu çubuğu VEYA Yatay sekme çubuğu
          if (isSearching)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
              color: isDark ? Colors.grey.shade900 : Colors.blue.shade50.withValues(alpha: 0.7),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: Colors.blue.shade700),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tüm kategorilerde "${appState.searchQuery}" için ${displayedTasks.length} sonuç',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.blue.shade200 : Colors.blue.shade900,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  InkWell(
                    onTap: () => appState.setSearchQuery(''),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey.shade800 : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? Colors.grey.shade700 : Colors.blue.shade200,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.close, size: 14, color: Colors.grey.shade700),
                          const SizedBox(width: 4),
                          Text(
                            'Temizle',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(vertical: 6.0),
              color: isDark ? Colors.grey.shade900 : Colors.grey.shade100,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: tabs.length,
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                itemBuilder: (context, index) {
                  final tab = tabs[index];
                  final isSelected = tab == _selectedTab;
                  final count = tasks.where((t) {
                    if (t.isCompleted) return false;
                    if (tab == 'Tümü') return true;
                    if (tab == 'Tüm Tarihliler') return t.from != null;
                    if (tab == 'Tüm Tarihsizler') return t.from == null;
                    if (tab == 'Yapılanlar') return t.isInProgress == true;
                    return t.tag == tab;
                  }).length;
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedTab = tab;
                        if (tab == 'Tümü') {
                          _sortMode = 'CREATED_DATE';
                        }
                      });
                    },
                    onLongPress: (tab == 'Tümü' || tab == 'Tüm Tarihliler' || tab == 'Tüm Tarihsizler' || tab == 'Yapılanlar')
                        ? null
                        : () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => TaskFormScreen(
                                  initialTag: tab,
                                ),
                              ),
                            );
                          },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4.0),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16.0, vertical: 6.0),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Colors.blue
                            : (isDark
                                ? Colors.grey.shade800
                                : Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color:
                              isSelected ? Colors.blue : Colors.grey.shade300,
                        ),
                      ),
                      child: Center(
                        child: Text(
                          '$tab ($count)',
                          style: TextStyle(
                            color: isSelected
                                ? Colors.white
                                : (isDark ? Colors.white70 : Colors.black87),
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

          // Grouped task list or search result list
          Expanded(
            child: displayedTasks.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isSearching ? Icons.search_off : Icons.task_outlined,
                            size: 48,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            isSearching
                                ? '"${appState.searchQuery}" ile eşleşen hiçbir görev bulunamadı.'
                                : 'Seçili kategoride görev bulunmamaktadır.',
                            style: TextStyle(color: Colors.grey.shade600, fontSize: 14),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : SelectionArea(
                    child: isSearching
                        ? ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: displayedTasks.length,
                            itemBuilder: (ctx, i) =>
                                _buildTaskCard(ctx, displayedTasks[i], isDark, appState),
                          )
                        : _buildGroupedTaskList(
                            context,
                            displayedTasks,
                            isDark,
                            appState,
                            _selectedTab,
                          ),
                  ),
          ),
        ],
      ),
    );
  }

  void _showRenameListDialog(BuildContext context, AppState appState, String oldName) {
    final textCtrl = TextEditingController(text: oldName);
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Listeyi Yeniden Adlandır'),
          content: TextField(
            controller: textCtrl,
            decoration: const InputDecoration(labelText: 'Yeni Liste Adı'),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('İptal'),
            ),
            ElevatedButton(
              onPressed: () {
                final newName = textCtrl.text.trim();
                if (newName.isNotEmpty && newName != oldName) {
                  appState.renameTaskCategory(oldName, newName);
                  setState(() {
                    _selectedTab = newName;
                  });
                }
                Navigator.pop(context);
              },
              child: const Text('Kaydet'),
            ),
          ],
        );
      },
    );
  }

  void _showDeleteListDialog(BuildContext context, AppState appState, String categoryName) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Listeyi Sil'),
          content: Text('"$categoryName" listesini ve bu listedeki tüm görevleri silmek istediğinize emin misiniz?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('İptal'),
            ),
            ElevatedButton(
              onPressed: () {
                appState.deleteTaskCategory(categoryName);
                setState(() {
                  _selectedTab = 'Tümü';
                });
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Sil', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _deleteCompletedTasks(BuildContext context, AppState appState, List displayedTasks) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Tamamlanan Görevleri Sil'),
          content: const Text('Bu listedeki tamamlanmış tüm görevleri kalıcı olarak silmek istiyor musunuz?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('İptal'),
            ),
            ElevatedButton(
              onPressed: () {
                final deletedTasks = displayedTasks.where((t) => t.isCompleted).toList();
                for (var t in deletedTasks) {
                  appState.deleteTask(t.id);
                }
                Navigator.pop(context);
                if (deletedTasks.isNotEmpty) {
                  _showUndoSnackBar(context, 'Tamamlanan tüm görevler silindi', () {
                    for (var t in deletedTasks) {
                      appState.addTask(t);
                    }
                  });
                }
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Sil', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _showRecurringTaskDeleteDialog(
      BuildContext context, AppState appState, TaskItem task) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Tekrarlayan Görevi Sil'),
          content: const Text(
              'Bu tekrarlayan bir görev. Nasıl silmek istersiniz?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Vazgeç'),
            ),
            TextButton(
              onPressed: () {
                final originalParent = task;
                final taskFrom = _getNextActiveOccurrenceDate(task);
                final deleteId = 'occ_${task.id}_${taskFrom != null ? taskFrom.millisecondsSinceEpoch : DateTime.now().millisecondsSinceEpoch}';
                appState.deleteTask(deleteId);
                Navigator.pop(context);
                _showUndoSnackBar(context, '"${task.title}" bugünkü tekrarı silindi', () {
                  appState.updateTask(originalParent);
                });
              },
              child: const Text('Sadece Bugün'),
            ),
            TextButton(
              onPressed: () {
                final originalParent = task;
                final taskFrom = _getNextActiveOccurrenceDate(task);
                final dateRef = taskFrom ?? DateTime.now();
                DateTime untilDate = dateRef.subtract(const Duration(days: 1));
                String untilStr =
                    "${untilDate.year}${untilDate.month.toString().padLeft(2, '0')}${untilDate.day.toString().padLeft(2, '0')}T235959Z";
                
                List<String> parts = task.recurrenceRule!.split(';');
                parts.removeWhere((p) => p.startsWith('UNTIL='));
                parts.add('UNTIL=$untilStr');
                String limitedRule = parts.join(';');
                
                final updatedOriginal = task.copyWith(
                  recurrenceRule: limitedRule,
                );
                appState.updateTask(updatedOriginal);
                Navigator.pop(context);
                _showUndoSnackBar(context, '"${task.title}" sonraki tekrarlar silindi', () {
                  appState.updateTask(originalParent);
                });
              },
              child: const Text('Bugün ve Sonrası'),
            ),
            TextButton(
              onPressed: () {
                final deletedClones = appState.tasks
                    .where((t) => t.seriesId == task.seriesId && t.isCompleted)
                    .toList();
                appState.deleteCompletedTasksInSeries(task.seriesId);
                Navigator.pop(context);
                _showUndoSnackBar(context, '"${task.title}" serideki tamamlanmış görevler silindi', () {
                  for (var tc in deletedClones) {
                    appState.addTask(tc);
                  }
                });
              },
              child: const Text('Tamamlananları Sil'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                final deletedTasks = appState.tasks
                    .where((t) => t.seriesId == task.seriesId)
                    .toList();
                appState.deleteTaskSeries(task.seriesId);
                Navigator.pop(context);
                _showUndoSnackBar(context, '"${task.title}" tüm serisi silindi', () {
                  for (var t in deletedTasks) {
                    appState.addTask(t);
                  }
                });
              },
              child: const Text('Tüm Seri', style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _showUndoSnackBar(BuildContext context, String message, VoidCallback onUndo) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 10),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        showCloseIcon: true,
        closeIconColor: Colors.white70,
        action: SnackBarAction(
          label: 'Geri Al',
          textColor: Colors.amber,
          onPressed: onUndo,
        ),
      ),
    );
  }
}
