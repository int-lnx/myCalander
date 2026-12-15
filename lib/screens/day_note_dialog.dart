import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/app_state.dart';
import '../models/day_note.dart';
import '../models/project.dart';
import '../models/project_evaluation.dart';
import '../dialogs/project_evaluation_dialog.dart';
import '../utils/emoji_data.dart';
import '../utils/id_generator.dart';

class _NoteItemController {
  final String id;
  final TextEditingController textController;
  final FocusNode focusNode;
  final ScrollController scrollController;
  final List<String> tags;
  bool isAddingTag;
  final TextEditingController tagController;
  final FocusNode tagFocusNode;

  _NoteItemController({
    required this.id,
    required this.textController,
    required this.focusNode,
    ScrollController? scrollController,
    List<String>? tags,
  })  : scrollController = scrollController ?? ScrollController(),
        tags = tags ?? [],
        isAddingTag = false,
        tagController = TextEditingController(),
        tagFocusNode = FocusNode();

  void dispose() {
    textController.dispose();
    focusNode.dispose();
    scrollController.dispose();
    tagController.dispose();
    tagFocusNode.dispose();
  }
}

class DayNoteDialog extends StatefulWidget {
  final AppState appState;
  final DateTime date;
  final bool editMode; // true → düzenleme, false → okuma

  const DayNoteDialog({
    super.key,
    required this.appState,
    required this.date,
    this.editMode = false,
  });

  /// Not varsa önce okuma sayfası, yoksa direkt düzenleme aç.
  static void show(BuildContext context, AppState appState, DateTime date) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final notes = appState.dayNotes;
    final idx = notes.indexWhere(
      (n) =>
          n.date.year == normalizedDate.year &&
          n.date.month == normalizedDate.month &&
          n.date.day == normalizedDate.day,
    );
    final hasNote =
        idx != -1 &&
        (notes[idx].note.trim().isNotEmpty ||
            notes[idx].entries.any((e) => e.text.trim().isNotEmpty || e.tags.isNotEmpty) ||
            notes[idx].rating != null ||
            notes[idx].emoji != null);

    showDialog(
      context: context,
      builder: (context) => DayNoteDialog(
        appState: appState,
        date: normalizedDate,
        editMode: !hasNote, // not yoksa direkt düzenleme
      ),
    );
  }

  /// Sadece düzenleme modunda aç (FAB veya menüden).
  static void showEdit(BuildContext context, AppState appState, DateTime date) {
    showDialog(
      context: context,
      builder: (context) =>
          DayNoteDialog(appState: appState, date: date, editMode: true),
    );
  }

  @override
  State<DayNoteDialog> createState() => _DayNoteDialogState();
}

class _DayNoteDialogState extends State<DayNoteDialog> {
  final List<_NoteItemController> _noteItems = [];
  late TextEditingController _newNoteInputController;
  late FocusNode _newNoteInputFocusNode;
  late TextEditingController _emojiController;
  late DateTime _normalizedDate;
  DayNote? _existingNote;
  late bool _isEditMode;
  int? _rating;
  String? _emoji;
  bool _showEmojiPicker = false;
  String _emojiSearchQuery = '';
  String _selectedEmojiCategory = 'Tümü';
  final ScrollController _emojiScrollController = ScrollController();
  final Map<String, TextEditingController> _quickPrimaryCtrls = {};
  final Map<String, TextEditingController> _quickMinuteCtrls = {};
  final Set<String> _dirtyQuickProjectIds = {};
  bool _isProjectsCompactMode = true;

  void _onEmojiChanged() {
    final text = _emojiController.text.trim();
    if (_emoji != (text.isNotEmpty ? text : null)) {
      setState(() {
        _emoji = text.isNotEmpty ? text : null;
      });
    }
  }

  void _onNewNoteInputChanged(String text) {
    if (text.isEmpty) return;
    final newController = TextEditingController(text: text);
    newController.selection = TextSelection.fromPosition(
      TextPosition(offset: text.length),
    );
    final newFocusNode = FocusNode();
    final newItem = _NoteItemController(
      id: IdGenerator.generate('entry'),
      textController: newController,
      focusNode: newFocusNode,
      tags: [],
    );

    setState(() {
      _noteItems.add(newItem);
      _newNoteInputController.text = '';
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      newFocusNode.requestFocus();
    });
  }

  void _addNewEmptyNote() {
    final newController = TextEditingController();
    final newFocusNode = FocusNode();
    final newItem = _NoteItemController(
      id: IdGenerator.generate('entry'),
      textController: newController,
      focusNode: newFocusNode,
      tags: [],
    );

    setState(() {
      _noteItems.add(newItem);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      newFocusNode.requestFocus();
    });
  }

  void _commitTag(_NoteItemController item) {
    final val = item.tagController.text.trim().replaceAll('#', '');
    if (val.isNotEmpty && !item.tags.contains(val)) {
      item.tags.add(val);
    }
    item.tagController.clear();
    setState(() {
      item.isAddingTag = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _normalizedDate = DateTime(
      widget.date.year,
      widget.date.month,
      widget.date.day,
    );
    _isEditMode = widget.editMode;

    final notes = widget.appState.dayNotes;
    final idx = notes.indexWhere(
      (n) =>
          n.date.year == _normalizedDate.year &&
          n.date.month == _normalizedDate.month &&
          n.date.day == _normalizedDate.day,
    );

    _existingNote = idx != -1 ? notes[idx] : null;

    _noteItems.clear();
    if (_existingNote != null && _existingNote!.entries.isNotEmpty) {
      for (final entry in _existingNote!.entries) {
        _noteItems.add(_NoteItemController(
          id: entry.id,
          textController: TextEditingController(text: entry.text),
          focusNode: FocusNode(),
          tags: List<String>.from(entry.tags),
        ));
      }
    } else if (_existingNote != null && _existingNote!.note.trim().isNotEmpty) {
      _noteItems.add(_NoteItemController(
        id: 'entry_0',
        textController: TextEditingController(text: _existingNote!.note),
        focusNode: FocusNode(),
        tags: [],
      ));
    } else {
      _noteItems.add(_NoteItemController(
        id: 'entry_0',
        textController: TextEditingController(),
        focusNode: FocusNode(),
        tags: [],
      ));
    }

    _newNoteInputController = TextEditingController();
    _newNoteInputFocusNode = FocusNode();

    _rating = _existingNote?.rating;
    _emoji = _existingNote?.emoji;
    _emojiController = TextEditingController(text: _emoji ?? '');
    _emojiController.addListener(_onEmojiChanged);
    _loadProjectsViewMode();
  }

  Future<void> _loadProjectsViewMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool('day_note_projects_compact_mode');
      if (saved != null && mounted) {
        setState(() => _isProjectsCompactMode = saved);
      }
    } catch (_) {}
  }

  Future<void> _setProjectsViewMode(bool compact) async {
    if (_isProjectsCompactMode == compact) return;
    setState(() => _isProjectsCompactMode = compact);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('day_note_projects_compact_mode', compact);
    } catch (_) {}
  }

  @override
  void dispose() {
    _emojiController.removeListener(_onEmojiChanged);
    for (final item in _noteItems) {
      item.dispose();
    }
    _newNoteInputController.dispose();
    _newNoteInputFocusNode.dispose();
    _emojiController.dispose();
    _emojiScrollController.dispose();
    for (final c in _quickPrimaryCtrls.values) {
      c.dispose();
    }
    for (final c in _quickMinuteCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String get _dateStr =>
      '${_normalizedDate.day}.${_normalizedDate.month}.${_normalizedDate.year}';

  // ─── Okuma görünümü ───────────────────────────────────────────────────────
  Widget _buildReadView() {
    final isDark = widget.appState.isDarkMode;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    // Filter project evaluations for this day
    final projectEvals = widget.appState.evaluations
        .where(
          (e) =>
              e.sessionDate.year == _normalizedDate.year &&
              e.sessionDate.month == _normalizedDate.month &&
              e.sessionDate.day == _normalizedDate.day,
        )
        .toList();

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 6.0 : 24.0,
        vertical: isMobile ? 12.0 : 24.0,
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 8.0 : 20.0,
        vertical: 12.0,
      ),
      title: Row(
        children: [
          const Icon(Icons.note_alt, color: Colors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$_dateStr Günlük Notu',
              style: TextStyle(fontSize: isMobile ? 15 : 16),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: isMobile ? screenWidth : 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Emoji and Rating Display
              if ((_emoji != null && _emoji!.isNotEmpty) ||
                  (_rating != null && _rating! > 0)) ...[
                Row(
                  children: [
                    if (_emoji != null && _emoji!.isNotEmpty) ...[
                      Text(_emoji!, style: const TextStyle(fontSize: 28)),
                      const SizedBox(width: 12),
                    ],
                    if (_rating != null && _rating! > 0) ...[
                      Row(
                        children: List.generate(5, (index) {
                          return Icon(
                            index < _rating! ? Icons.star : Icons.star_border,
                            color: Colors.amber,
                            size: 20,
                          );
                        }),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '($_rating/5)',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
                const Divider(),
                const SizedBox(height: 8),
              ],

              // Daily Note Text / Entries
              if (_existingNote != null &&
                  (_existingNote!.entries.isNotEmpty ||
                      _existingNote!.note.trim().isNotEmpty)) ...[
                ...(_existingNote!.entries.isNotEmpty
                        ? _existingNote!.entries
                        : [DayNoteEntry(id: 'entry_0', text: _existingNote!.note)])
                    .asMap()
                    .entries
                    .map((mapEntry) {
                  final idx = mapEntry.key;
                  final entry = mapEntry.value;
                  final totalEntries = _existingNote!.entries.isNotEmpty
                      ? _existingNote!.entries.length
                      : 1;
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF222222)
                          : Colors.amber.shade50.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark ? Colors.white12 : Colors.amber.shade200,
                        width: 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (totalEntries > 1)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.notes,
                                  size: 14,
                                  color: Colors.amber.shade800,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Not ${idx + 1}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.amber.shade300
                                        : Colors.amber.shade800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (entry.text.trim().isNotEmpty)
                          SelectableText(
                            entry.text,
                            style: const TextStyle(fontSize: 14, height: 1.5),
                          ),
                        if (entry.tags.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: entry.tags.map((tag) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.amber.shade900.withValues(alpha: 0.3)
                                    : Colors.amber.shade100,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.amber.shade700
                                      : Colors.amber.shade300,
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.label_outline,
                                    size: 11,
                                    color: isDark
                                        ? Colors.amber.shade200
                                        : Colors.amber.shade900,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? Colors.amber.shade200
                                          : Colors.amber.shade900,
                                    ),
                                  ),
                                ],
                              ),
                            )).toList(),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
              ] else if (_emoji == null && _rating == null) ...[
                const Text(
                  'Bugün için yazılmış bir not bulunmuyor.',
                  style: TextStyle(fontSize: 14, fontStyle: FontStyle.italic),
                ),
                const SizedBox(height: 16),
              ],

              // Project Evaluation Notes Module (Diğer Kayıtlar ve Proje Notları)
              const Divider(),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.rocket_launch,
                    size: 18,
                    color: Colors.purple,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Bugünün Proje Notları',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.purple.shade700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (projectEvals.isEmpty)
                Text(
                  'Bugün için girilmiş proje notu bulunmuyor.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade500,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                ...projectEvals.map((eval) {
                  final project = widget.appState.projects.firstWhere(
                    (p) => p.id == eval.projectId,
                    orElse: () => const Project(
                      id: '',
                      title: 'Bilinmeyen Proje',
                      colorValue: 0xFF9E9E9E,
                      evaluationType: 'PERCENTAGE',
                      targetValue: 100.0,
                    ),
                  );
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.purple.shade50.withValues(
                        alpha: isDark ? 0.1 : 0.3,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark
                            ? Colors.purple.shade900
                            : Colors.purple.shade100,
                        width: 0.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(project.colorValue),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                project.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            (() {
                              final limitStatus = eval.getLimitStatus(project);
                              final bool isReverseFail =
                                  limitStatus == 'FAIL' &&
                                  (eval.appliedReverseLimit ?? project.isReverseLimit);
                              final String rightLabel = eval.isSkipped
                                  ? 'Pas ${widget.appState.getPasCount(project.id, eval.sessionDate)}'
                                  : (() {
                                      String base = '';
                                      if (project.trackPercentage &&
                                          eval.performancePercent != null) {
                                        base =
                                            '%${eval.performancePercent!.toStringAsFixed(0)}';
                                      } else if (project.trackNumeric) {
                                        base = isReverseFail
                                            ? eval.score.toStringAsFixed(0)
                                            : '${eval.score.toStringAsFixed(0)} Puan';
                                      }
                                      if (limitStatus == 'FAIL') {
                                        if (isReverseFail) {
                                          return base.isEmpty
                                              ? 'Limit Aşımı'
                                              : '$base · Limit Aşımı';
                                        }
                                        final pasStr =
                                            'Pas ${widget.appState.getPasCount(project.id, eval.sessionDate)}';
                                        return base.isEmpty
                                            ? pasStr
                                            : '$base ($pasStr)';
                                      }
                                      return base;
                                    })();
                              if (rightLabel.isEmpty) {
                                return const SizedBox.shrink();
                              }
                              final Color rightColor =
                                  (eval.isSkipped || limitStatus == 'FAIL')
                                      ? Colors.red
                                      : (limitStatus == 'EXACT'
                                          ? Colors.amber.shade800
                                          : (limitStatus == 'PASS'
                                              ? Colors.green.shade700
                                              : (eval.performancePercent != null &&
                                                      eval.performancePercent == 0
                                                  ? Colors.orange.shade800
                                                  : Colors.green.shade700)));
                              return Text(
                                rightLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: rightColor,
                                ),
                              );
                            })(),
                          ],
                        ),
                        if (eval.durationHours > 0) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Süre: ${eval.durationHours.toStringAsFixed(1)} saat',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Text(
                          (eval.note != null && eval.note!.trim().isNotEmpty)
                              ? eval.note!
                              : (eval.isSkipped
                                  ? 'Herhangi bir not girilmedi (Pas).'
                                  : (project.evaluationType == 'PERCENTAGE'
                                      ? (eval.performancePercent != null
                                          ? 'Başarı: %${eval.performancePercent!.toStringAsFixed(0)} (Not girilmedi)'
                                          : (eval.score > 0
                                              ? 'Başarı: %${eval.score.toStringAsFixed(0)} (Not girilmedi)'
                                              : 'Başarı: Oran girilmedi (Not girilmedi)'))
                                      : 'Değer: ${eval.score.toStringAsFixed(0)} Puan (Not girilmedi)')),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            fontStyle: (eval.note == null || eval.note!.trim().isEmpty) ? FontStyle.italic : FontStyle.normal,
                            color: (eval.note == null || eval.note!.trim().isEmpty) ? Colors.grey : (isDark ? Colors.white70 : Colors.black87),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
      actions: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: () {
                final backupText = _existingNote?.note ?? '';
                final backupEntries = _existingNote?.entries;
                final backupRating = _existingNote?.rating;
                final backupEmoji = _existingNote?.emoji;
                widget.appState.addOrUpdateDayNote(_normalizedDate, '');
                Navigator.pop(context);

                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Not silindi'),
                    duration: const Duration(seconds: 10),
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    showCloseIcon: true,
                    closeIconColor: Colors.white70,
                    action: SnackBarAction(
                      label: 'Geri Al',
                      textColor: Colors.amber,
                      onPressed: () => widget.appState.addOrUpdateDayNote(
                        _normalizedDate,
                        backupText,
                        entries: backupEntries,
                        rating: backupRating,
                        emoji: backupEmoji,
                      ),
                    ),
                  ),
                );
              },
              child: const Text('Sil', style: TextStyle(color: Colors.red)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Kapat'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: Colors.amber.shade100,
                foregroundColor: Colors.amber.shade900,
              ),
              onPressed: () {
                Navigator.pop(context);
                showDialog(
                  context: context,
                  builder: (ctx) => DayNoteDialog(
                    appState: widget.appState,
                    date: _normalizedDate,
                    editMode: true,
                  ),
                );
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.edit, size: 14),
                  SizedBox(width: 4),
                  Text(
                    'Düzenle',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ─── Düzenleme görünümü ───────────────────────────────────────────────────
  Widget _buildEditView() {
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    final hasNote =
        _existingNote != null &&
        (_existingNote!.note.trim().isNotEmpty ||
            _existingNote!.entries.any((e) => e.text.trim().isNotEmpty || e.tags.isNotEmpty) ||
            _existingNote!.rating != null ||
            _existingNote!.emoji != null);

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 6.0 : 24.0,
        vertical: isMobile ? 12.0 : 24.0,
      ),
      contentPadding: EdgeInsets.symmetric(
        horizontal: isMobile ? 8.0 : 20.0,
        vertical: 12.0,
      ),
      title: Row(
        children: [
          const Icon(Icons.edit_note, color: Colors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$_dateStr Günlük Notu',
              style: TextStyle(fontSize: isMobile ? 15 : 16),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!isMobile) ...[
            IconButton(
              icon: const Icon(Icons.chevron_left, size: 20),
              tooltip: 'Önceki Gün',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final prevDate = _normalizedDate.subtract(const Duration(days: 1));
                Navigator.pop(context);
                DayNoteDialog.show(
                  context,
                  widget.appState,
                  prevDate,
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right, size: 20),
              tooltip: 'Sonraki Gün',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                final nextDate = _normalizedDate.add(const Duration(days: 1));
                Navigator.pop(context);
                DayNoteDialog.show(
                  context,
                  widget.appState,
                  nextDate,
                );
              },
            ),
          ],
        ],
      ),
      content: SizedBox(
        width: isMobile ? screenWidth : 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Emoji Selector & Rating Selector
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Emoji Selector (Left)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Bugünün Duygusu:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: isMobile ? 95 : 120,
                        child: TextField(
                          controller: _emojiController,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 18),
                          enableInteractiveSelection: true,
                          decoration: InputDecoration(
                            hintText: 'Seç',
                            hintStyle: const TextStyle(fontSize: 11, color: Colors.grey),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            suffixIcon: InkWell(
                              onTap: () {
                                setState(() {
                                  _showEmojiPicker = !_showEmojiPicker;
                                });
                              },
                              child: Icon(
                                _showEmojiPicker
                                    ? Icons.arrow_drop_up
                                    : Icons.arrow_drop_down,
                                size: 18,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ),
                          onChanged: (val) {
                            setState(() {
                              _emoji = val.trim().isNotEmpty ? val.trim() : null;
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  SizedBox(width: isMobile ? 10 : 20),
                  // Rating Selector (Right) - FittedBox ensures it NEVER overflows
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Günün Puanı:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey,
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ...List.generate(5, (index) {
                                final starVal = index + 1;
                                final isSelected =
                                    _rating != null && _rating! >= starVal;
                                return GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _rating = (_rating == starVal)
                                          ? null
                                          : starVal;
                                    });
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 1.0),
                                    child: Icon(
                                      isSelected ? Icons.star : Icons.star_border,
                                      color: Colors.amber,
                                      size: isMobile ? 25 : 28,
                                    ),
                                  ),
                                );
                              }),
                              if (_rating != null) ...[
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _rating = null;
                                    });
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: Colors.red.withValues(alpha: 0.1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.clear,
                                      size: 14,
                                      color: Colors.red,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Collapsible Emoji Selector List (Horizontal & Rich)
              if (_showEmojiPicker) ...[
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50.withValues(
                      alpha: widget.appState.isDarkMode ? 0.15 : 0.95,
                    ),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: widget.appState.isDarkMode ? Colors.white12 : Colors.grey.shade300,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Arama Çubuğu
                      Row(
                        children: [
                          const Icon(Icons.search, size: 16, color: Colors.grey),
                          const SizedBox(width: 8),
                          Expanded(
                            child: SizedBox(
                              height: 36,
                              child: TextField(
                                decoration: InputDecoration(
                                  hintText: 'Emoji veya anahtar kelime ara (örn: spor, kalp, ambulans)...',
                                  hintStyle: const TextStyle(fontSize: 12),
                                  isDense: true,
                                  counterText: '',
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(6),
                                    borderSide: BorderSide(color: Colors.grey.shade300),
                                  ),
                                  suffixIcon: _emojiSearchQuery.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.close, size: 14),
                                          onPressed: () {
                                            setState(() {
                                              _emojiSearchQuery = '';
                                            });
                                            if (_emojiScrollController.hasClients) {
                                              _emojiScrollController.jumpTo(0);
                                            }
                                          },
                                        )
                                      : null,
                                ),
                                style: const TextStyle(fontSize: 13),
                                onChanged: (val) {
                                  setState(() {
                                    _emojiSearchQuery = val;
                                  });
                                  if (_emojiScrollController.hasClients) {
                                    _emojiScrollController.jumpTo(0);
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Kategori Butonları (Yatay Kaydırılabilir)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: emojiCategories.map((cat) {
                            final isSel = _selectedEmojiCategory == cat;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6.0),
                              child: ChoiceChip(
                                label: Text(
                                  cat,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                    color: isSel ? Colors.white : (widget.appState.isDarkMode ? Colors.white70 : Colors.black87),
                                  ),
                                ),
                                selected: isSel,
                                selectedColor: Colors.amber.shade700,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                onSelected: (sel) {
                                  if (sel) {
                                    setState(() {
                                      _selectedEmojiCategory = cat;
                                    });
                                    if (_emojiScrollController.hasClients) {
                                      _emojiScrollController.jumpTo(0);
                                    }
                                  }
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Emojiler (Soldan Sağa Yatay Kaydırma + Mouse Wheel ve Ok Tuşları)
                      Builder(
                        builder: (context) {
                          final filteredEmojis = searchEmojis(
                            _emojiSearchQuery,
                            category: _selectedEmojiCategory,
                          );

                          if (filteredEmojis.isEmpty) {
                            return Container(
                              height: 100,
                              alignment: Alignment.center,
                              child: const Text(
                                'Eşleşen emoji bulunamadı.',
                                style: TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            );
                          }

                          return Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.chevron_left, size: 22),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 40),
                                tooltip: 'Sola Kaydır',
                                onPressed: () {
                                  if (_emojiScrollController.hasClients) {
                                    final target = (_emojiScrollController.offset - 160)
                                        .clamp(0.0, _emojiScrollController.position.maxScrollExtent);
                                    _emojiScrollController.animateTo(
                                      target,
                                      duration: const Duration(milliseconds: 220),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                },
                              ),
                              Expanded(
                                child: SizedBox(
                                  height: 155,
                                  child: Scrollbar(
                                    controller: _emojiScrollController,
                                    thumbVisibility: true,
                                    child: Listener(
                                      onPointerSignal: (pointerSignal) {
                                        if (pointerSignal is PointerScrollEvent && _emojiScrollController.hasClients) {
                                          final double delta = pointerSignal.scrollDelta.dy != 0
                                              ? pointerSignal.scrollDelta.dy
                                              : pointerSignal.scrollDelta.dx;
                                          final newOffset = (_emojiScrollController.offset + delta).clamp(
                                            0.0,
                                            _emojiScrollController.position.maxScrollExtent,
                                          );
                                          _emojiScrollController.jumpTo(newOffset);
                                        }
                                      },
                                      child: ScrollConfiguration(
                                        behavior: ScrollConfiguration.of(context).copyWith(
                                          dragDevices: {
                                            PointerDeviceKind.touch,
                                            PointerDeviceKind.mouse,
                                            PointerDeviceKind.trackpad,
                                          },
                                        ),
                                        child: GridView.builder(
                                          controller: _emojiScrollController,
                                          scrollDirection: Axis.horizontal,
                                          physics: const AlwaysScrollableScrollPhysics(),
                                          padding: const EdgeInsets.only(bottom: 12),
                                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 3,
                                            mainAxisSpacing: 6,
                                            crossAxisSpacing: 6,
                                            childAspectRatio: 1.0,
                                          ),
                                          itemCount: filteredEmojis.length,
                                          itemBuilder: (context, index) {
                                            final emoItem = filteredEmojis[index];
                                            final emo = emoItem.emoji;
                                            final isSelected = _emoji == emo;
                                            return Tooltip(
                                              message: '${emoItem.name} • ${emoItem.category}',
                                              child: InkWell(
                                                borderRadius: BorderRadius.circular(20),
                                                onTap: () {
                                                  setState(() {
                                                    _emoji = isSelected ? null : emo;
                                                    _emojiController.text = _emoji ?? '';
                                                    _showEmojiPicker = false;
                                                    _emojiSearchQuery = '';
                                                  });
                                                },
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    color: isSelected
                                                        ? Colors.amber.shade100
                                                        : Colors.transparent,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: isSelected
                                                          ? Colors.amber.shade700
                                                          : Colors.transparent,
                                                      width: 1.5,
                                                    ),
                                                  ),
                                                  alignment: Alignment.center,
                                                  child: Text(
                                                    emo,
                                                    style: const TextStyle(fontSize: 22),
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.chevron_right, size: 22),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 40),
                                tooltip: 'Sağa Kaydır',
                                onPressed: () {
                                  if (_emojiScrollController.hasClients) {
                                    final target = (_emojiScrollController.offset + 160)
                                        .clamp(0.0, _emojiScrollController.position.maxScrollExtent);
                                    _emojiScrollController.animateTo(
                                      target,
                                      duration: const Duration(milliseconds: 220),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                },
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Daily Notes Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Günlük Notlar:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey,
                    ),
                  ),
                  Text(
                    '${_noteItems.length} Not',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.grey,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Note Items with Text and Tag Area
              ..._noteItems.asMap().entries.map((mapEntry) {
                final index = mapEntry.key;
                final item = mapEntry.value;
                return _buildNoteItemWidget(index, item, widget.appState.isDarkMode, isMobile);
              }),

              // Ek Yazı Yazma Barı (Yeni Not Ekleme Barı)
              Listener(
                onPointerSignal: (pointerSignal) {
                  if (pointerSignal is PointerScrollEvent) {
                    GestureBinding.instance.pointerSignalResolver.register(
                      pointerSignal,
                      (event) {},
                    );
                  }
                },
                child: Container(
                  margin: const EdgeInsets.only(top: 4, bottom: 8),
                  decoration: BoxDecoration(
                    color: widget.appState.isDarkMode
                        ? const Color(0xFF1E1E1E)
                        : Colors.amber.shade50.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.6),
                      width: 1.2,
                    ),
                  ),
                  child: TextField(
                    controller: _newNoteInputController,
                    focusNode: _newNoteInputFocusNode,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.add_circle, color: Colors.amber, size: 20),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward_rounded, color: Colors.amber, size: 20),
                        tooltip: 'Not Ekle',
                        onPressed: () {
                          if (_newNoteInputController.text.isNotEmpty) {
                            _onNewNoteInputChanged(_newNoteInputController.text);
                          } else {
                            _addNewEmptyNote();
                          }
                        },
                      ),
                      hintText: 'Başka bir not eklemek için buraya yazın...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: widget.appState.isDarkMode ? Colors.white38 : Colors.grey.shade500,
                      ),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 12, vertical: isMobile ? 10 : 12),
                    ),
                    onChanged: (val) {
                      if (val.isNotEmpty) {
                        _onNewNoteInputChanged(val);
                      }
                    },
                    onSubmitted: (val) {
                      if (val.isNotEmpty) {
                        _onNewNoteInputChanged(val);
                      } else {
                        _addNewEmptyNote();
                      }
                    },
                  ),
                ),
              ),

              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 8),

              // Proje Girdileri Bölümü
              _buildProjectsSection(widget.appState.isDarkMode, isMobile),
            ],
          ),
        ),
      ),
      actions: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (hasNote) ...[
              TextButton(
                onPressed: () {
                  final backupText = _existingNote?.note ?? '';
                  final backupEntries = _existingNote?.entries;
                  final backupRating = _existingNote?.rating;
                  final backupEmoji = _existingNote?.emoji;
                  widget.appState.addOrUpdateDayNote(_normalizedDate, '');
                  Navigator.pop(context);

                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('Not silindi'),
                      duration: const Duration(seconds: 10),
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      showCloseIcon: true,
                      closeIconColor: Colors.white70,
                      action: SnackBarAction(
                        label: 'Geri Al',
                        textColor: Colors.amber,
                        onPressed: () => widget.appState.addOrUpdateDayNote(
                          _normalizedDate,
                          backupText,
                          entries: backupEntries,
                          rating: backupRating,
                          emoji: backupEmoji,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Sil', style: TextStyle(color: Colors.red)),
              ),
              const Spacer(),
            ],
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('İptal'),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: () {
                _commitAllDirtyQuickProjects();
                final emojiText = _emojiController.text.trim();
                final validEntries = _noteItems
                    .where((item) =>
                        item.textController.text.trim().isNotEmpty ||
                        item.tags.isNotEmpty)
                    .map((item) => DayNoteEntry(
                          id: item.id,
                          text: item.textController.text.trim(),
                          tags: List<String>.from(item.tags),
                        ))
                    .toList();

                widget.appState.addOrUpdateDayNote(
                  _normalizedDate,
                  validEntries.map((e) => e.text).join('\n\n'),
                  entries: validEntries,
                  rating: _rating,
                  emoji: emojiText.isNotEmpty ? emojiText : null,
                );
                Navigator.pop(context);

                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('Not kaydedildi'),
                    duration: const Duration(seconds: 4),
                    behavior: SnackBarBehavior.floating,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    showCloseIcon: true,
                    closeIconColor: Colors.white70,
                  ),
                );
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black87,
                elevation: 0,
              ),
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildNoteItemWidget(int index, _NoteItemController item, bool isDark, bool isMobile) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) => true,
      child: Listener(
        onPointerSignal: (pointerSignal) {
          if (pointerSignal is PointerScrollEvent) {
            GestureBinding.instance.pointerSignalResolver.register(
              pointerSignal,
              (event) {
                if (item.scrollController.hasClients &&
                    item.scrollController.position.maxScrollExtent > 0) {
                  final double target = (item.scrollController.offset +
                          pointerSignal.scrollDelta.dy)
                      .clamp(0.0, item.scrollController.position.maxScrollExtent);
                  if (target != item.scrollController.offset) {
                    item.scrollController.jumpTo(target);
                  }
                }
              },
            );
          }
        },
        child: Container(
          margin: EdgeInsets.only(bottom: isMobile ? 8 : 12),
          padding: EdgeInsets.all(isMobile ? 8 : 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? Colors.white12 : Colors.grey.shade300,
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.edit_note,
                        size: 18,
                        color: Colors.amber.shade700,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _noteItems.length > 1 ? 'Not ${index + 1}' : 'Not',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.amber.shade300 : Colors.amber.shade900,
                        ),
                      ),
                    ],
                  ),
                  if (_noteItems.length > 1)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      color: Colors.red.shade400,
                      tooltip: 'Bu notu sil',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () {
                        setState(() {
                          item.dispose();
                          _noteItems.removeAt(index);
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: item.textController,
                focusNode: item.focusNode,
                scrollController: item.scrollController,
                minLines: 3,
                maxLines: 10,
                style: const TextStyle(fontSize: 14),
                decoration: InputDecoration(
                  hintText: index == 0
                      ? 'Bugün için notlarınızı buraya yazın...'
                      : 'Ek notunuzu buraya yazın...',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white38 : Colors.grey.shade400,
                  ),
                  isDense: true,
                  contentPadding: EdgeInsets.all(isMobile ? 8 : 10),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF282828) : Colors.grey.shade50,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide(
                      color: isDark ? Colors.white10 : Colors.grey.shade300,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: const BorderSide(color: Colors.amber, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              _buildTagAreaForItem(item, isDark),
            ],
          ),
        ),
      ),
    );
  }

  /// Projenin hızlı giriş için 1. girdi tipini belirler.
  /// Kontrol adımları (checkSteps) olan projelerde hızlı kutu gösterilmez ('STEPS').
  String _getPrimaryInputType(Project project) {
    if (project.checkSteps.isNotEmpty) return 'STEPS';

    for (final key in project.dataOrder) {
      if ((key == 'BRUT' || key == 'NET') && project.trackDuration) {
        return 'DURATION';
      }
      if (key == 'PERCENTAGE' && project.trackPercentage) {
        return 'PERCENTAGE';
      }
      if (key == 'NUMERIC' && project.trackNumeric) {
        return 'NUMERIC';
      }
    }

    if (project.trackDuration) return 'DURATION';
    if (project.trackPercentage) return 'PERCENTAGE';
    if (project.trackNumeric) return 'NUMERIC';
    return 'NONE';
  }

  ProjectEvaluation? _findEvalForProject(Project project) {
    for (final e in widget.appState.evaluations) {
      if (e.projectId == project.id &&
          e.sessionDate.year == _normalizedDate.year &&
          e.sessionDate.month == _normalizedDate.month &&
          e.sessionDate.day == _normalizedDate.day) {
        return e;
      }
    }
    return null;
  }

  TextEditingController _getOrCreatePrimaryCtrl(
    Project project,
    String primaryType,
    ProjectEvaluation? eval,
  ) {
    final existing = _quickPrimaryCtrls[project.id];
    if (existing != null) return existing;
    final ctrl = TextEditingController(
      text: _formatPrimaryValueForCtrl(project, primaryType, eval),
    );
    _quickPrimaryCtrls[project.id] = ctrl;
    return ctrl;
  }

  TextEditingController _getOrCreateMinuteCtrl(
    Project project,
    ProjectEvaluation? eval,
  ) {
    final existing = _quickMinuteCtrls[project.id];
    if (existing != null) return existing;
    final ctrl = TextEditingController(
      text: _formatMinuteValueForCtrl(eval),
    );
    _quickMinuteCtrls[project.id] = ctrl;
    return ctrl;
  }

  String _formatPrimaryValueForCtrl(
    Project project,
    String primaryType,
    ProjectEvaluation? eval,
  ) {
    if (eval == null || eval.isSkipped) return '';
    if (primaryType == 'PERCENTAGE') {
      final v = eval.performancePercent ??
          (!project.trackNumeric && eval.score > 0 ? eval.score : null);
      return v != null ? v.toStringAsFixed(0) : '';
    }
    if (primaryType == 'DURATION') {
      if (eval.durationHours <= 0) return '';
      final h = eval.durationHours.toInt();
      return h > 0 ? '$h' : '';
    }
    if (primaryType == 'NUMERIC') {
      return eval.score % 1 == 0
          ? eval.score.toStringAsFixed(0)
          : eval.score.toStringAsFixed(1);
    }
    return '';
  }

  String _formatMinuteValueForCtrl(ProjectEvaluation? eval) {
    if (eval == null || eval.isSkipped || eval.durationHours <= 0) return '';
    final h = eval.durationHours.toInt();
    final m = ((eval.durationHours - h) * 60).round();
    return m > 0 ? '$m' : '';
  }

  void _syncQuickControllersForProject(
    Project project,
    ProjectEvaluation? eval,
  ) {
    final primaryType = _getPrimaryInputType(project);
    if (_quickPrimaryCtrls.containsKey(project.id)) {
      _quickPrimaryCtrls[project.id]!.text = _formatPrimaryValueForCtrl(
        project,
        primaryType,
        eval,
      );
    }
    if (_quickMinuteCtrls.containsKey(project.id)) {
      _quickMinuteCtrls[project.id]!.text = _formatMinuteValueForCtrl(eval);
    }
    _dirtyQuickProjectIds.remove(project.id);
  }

  void _saveQuickPrimaryValue(Project project, {double? explicitPercent}) {
    final primaryType = _getPrimaryInputType(project);
    if (primaryType == 'STEPS' || primaryType == 'NONE') return;

    final existingEval = _findEvalForProject(project);
    final bool wasSkipped = existingEval?.isSkipped ?? false;

    double score = wasSkipped ? 0.0 : (existingEval?.score ?? 0.0);
    double? pctVal = wasSkipped ? null : existingEval?.performancePercent;
    double durationHours =
        wasSkipped ? 0.0 : (existingEval?.durationHours ?? 0.0);

    if (primaryType == 'PERCENTAGE') {
      double? parsed;
      if (explicitPercent != null) {
        parsed = explicitPercent.clamp(0.0, 100.0);
      } else {
        final raw = (_quickPrimaryCtrls[project.id]?.text ?? '').trim();
        if (raw.isEmpty) {
          if (existingEval != null && !existingEval.isSkipped) {
            final bool hasOtherData =
                (existingEval.note != null &&
                    existingEval.note!.trim().isNotEmpty) ||
                existingEval.durationHours > 0 ||
                existingEval.checkedSteps.isNotEmpty;
            if (!hasOtherData) {
              widget.appState.deleteEvaluation(project.id, _normalizedDate);
              _syncQuickControllersForProject(project, null);
              setState(() {});
            } else {
              final updated = existingEval.copyWith(clearPerformancePercent: true);
              widget.appState.addOrUpdateEvaluation(updated);
              _syncQuickControllersForProject(project, updated);
              setState(() {});
            }
          }
          return;
        }
        final val = double.tryParse(raw.replaceAll(',', '.'));
        if (val == null) return;
        parsed = val.clamp(0.0, 100.0);
      }
      pctVal = parsed;
      if (!project.trackNumeric) {
        score = parsed;
      }
    } else if (primaryType == 'DURATION') {
      final rawH = (_quickPrimaryCtrls[project.id]?.text ?? '').trim();
      final rawM = (_quickMinuteCtrls[project.id]?.text ?? '').trim();
      if (rawH.isEmpty && rawM.isEmpty) {
        if (existingEval != null && !existingEval.isSkipped) {
          final bool hasOtherData =
              (existingEval.note != null &&
                  existingEval.note!.trim().isNotEmpty) ||
              existingEval.performancePercent != null ||
              existingEval.checkedSteps.isNotEmpty;
          if (!hasOtherData) {
            widget.appState.deleteEvaluation(project.id, _normalizedDate);
            _syncQuickControllersForProject(project, null);
            setState(() {});
          }
        }
        return;
      }
      final int hrs = int.tryParse(rawH) ?? 0;
      final int mins = int.tryParse(rawM) ?? 0;
      final double dur = hrs + (mins / 60.0);
      if (dur < 0) return;
      durationHours = dur;
    } else if (primaryType == 'NUMERIC') {
      final raw = (_quickPrimaryCtrls[project.id]?.text ?? '').trim();
      if (raw.isEmpty) {
        if (existingEval != null && !existingEval.isSkipped) {
          final bool hasOtherData =
              (existingEval.note != null &&
                  existingEval.note!.trim().isNotEmpty) ||
              existingEval.durationHours > 0 ||
              existingEval.performancePercent != null ||
              existingEval.checkedSteps.isNotEmpty;
          if (!hasOtherData) {
            widget.appState.deleteEvaluation(project.id, _normalizedDate);
            _syncQuickControllersForProject(project, null);
            setState(() {});
          }
        }
        return;
      }
      final val = double.tryParse(raw.replaceAll(',', '.'));
      if (val == null) return;
      score = val;
    }

    final eval = ProjectEvaluation(
      id: existingEval != null && existingEval.id.isNotEmpty
          ? existingEval.id
          : IdGenerator.generate(
              'degerlendirme_${project.title}',
              date: _normalizedDate,
            ),
      projectId: project.id,
      sessionDate: _normalizedDate,
      score: score,
      isSkipped: false,
      durationHours: project.trackDuration ? durationHours : 0.0,
      note: existingEval?.note,
      stepId: existingEval?.stepId,
      performancePercent: pctVal,
      isTimeless: existingEval?.isTimeless ?? false,
      trackingValues: existingEval?.trackingValues ?? const [],
      checkedSteps: existingEval?.checkedSteps ?? const [],
      checkStepsSnapshot: existingEval?.checkStepsSnapshot,
    );

    widget.appState.addOrUpdateEvaluation(eval);
    _syncQuickControllersForProject(project, eval);
    setState(() {});
  }

  void _toggleQuickSkip(Project project) {
    final existingEval = _findEvalForProject(project);
    if (existingEval != null && existingEval.isSkipped) {
      final bool hasOtherData =
          (existingEval.note != null && existingEval.note!.trim().isNotEmpty) ||
          existingEval.durationHours > 0 ||
          existingEval.performancePercent != null ||
          existingEval.checkedSteps.isNotEmpty;
      if (!hasOtherData) {
        widget.appState.deleteEvaluation(project.id, _normalizedDate);
        _syncQuickControllersForProject(project, null);
      } else {
        final updated = existingEval.copyWith(isSkipped: false, score: 0.0);
        widget.appState.addOrUpdateEvaluation(updated);
        _syncQuickControllersForProject(project, updated);
      }
      setState(() {});
      return;
    }

    // Ardışık pas sayısını hesapla
    int skipCount = 1;
    DateTime checkDate = _normalizedDate.subtract(const Duration(days: 1));
    while (true) {
      ProjectEvaluation? checkEv;
      for (final e in widget.appState.evaluations) {
        if (e.projectId == project.id &&
            e.sessionDate.year == checkDate.year &&
            e.sessionDate.month == checkDate.month &&
            e.sessionDate.day == checkDate.day) {
          checkEv = e;
          break;
        }
      }
      if (checkEv != null && checkEv.isEffectivePas) {
        skipCount++;
        checkDate = checkDate.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }

    final eval = ProjectEvaluation(
      id: existingEval != null && existingEval.id.isNotEmpty
          ? existingEval.id
          : IdGenerator.generate(
              'degerlendirme_${project.title}',
              date: _normalizedDate,
            ),
      projectId: project.id,
      sessionDate: _normalizedDate,
      score: skipCount.toDouble(),
      isSkipped: true,
      durationHours: 0.0,
      note: existingEval?.note,
      stepId: existingEval?.stepId,
      performancePercent: null,
      isTimeless: existingEval?.isTimeless ?? false,
      trackingValues: existingEval?.trackingValues ?? const [],
      checkedSteps: const [],
      checkStepsSnapshot: existingEval?.checkStepsSnapshot,
    );

    widget.appState.addOrUpdateEvaluation(eval);
    _syncQuickControllersForProject(project, eval);
    setState(() {});
  }

  void _commitAllDirtyQuickProjects() {
    if (_dirtyQuickProjectIds.isEmpty) return;
    final dirtyIds = List<String>.from(_dirtyQuickProjectIds);
    for (final pid in dirtyIds) {
      final project = widget.appState.projects
          .where((p) => p.id == pid)
          .firstOrNull;
      if (project != null) {
        _saveQuickPrimaryValue(project);
      }
    }
  }

  Widget _buildQuickPasButton(
    Project project,
    bool isSkipped,
    bool isDark, {
    int pasCount = 0,
  }) {
    final String label = (isSkipped && pasCount > 0) ? 'Pas $pasCount' : 'Pas';
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _toggleQuickSkip(project),
      child: Container(
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isSkipped
              ? Colors.red.shade600
              : (isDark
                    ? Colors.red.withValues(alpha: 0.14)
                    : Colors.red.shade50),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSkipped ? Colors.red.shade700 : Colors.red.shade300,
            width: 0.9,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.bold,
            color: isSkipped ? Colors.white : Colors.red.shade700,
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSaveIconButton(Project project, bool isDirty, {double size = 24}) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _saveQuickPrimaryValue(project),
      child: Container(
        height: size,
        width: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isDirty
              ? Colors.green.shade600
              : Colors.purple.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isDirty
                ? Colors.green.shade700
                : Colors.purple.withValues(alpha: 0.35),
          ),
        ),
        child: Icon(
          Icons.check,
          size: size * 0.6,
          color: isDirty ? Colors.white : Colors.purple.shade700,
        ),
      ),
    );
  }

  Widget _buildQuickInputRow(
    Project project,
    ProjectEvaluation? eval,
    bool isDark,
    bool isMobile,
    VoidCallback onOpenDetailPopup, {
    required bool compact,
  }) {
    final primaryType = _getPrimaryInputType(project);
    final bool isSkipped = eval?.isSkipped ?? false;
    final bool isDirty = _dirtyQuickProjectIds.contains(project.id);
    final double h = compact ? 24.0 : 28.0;

    // Kontrol adımları olan projelerde hızlı kutu yok: sadece tıklayıp pop-up açılır
    if (primaryType == 'STEPS' || primaryType == 'NONE') {
      return const SizedBox.shrink();
    }

    final primaryCtrl = _getOrCreatePrimaryCtrl(project, primaryType, eval);

    if (primaryType == 'PERCENTAGE') {
      final double? currentPct = (!isSkipped && eval != null)
          ? (eval.performancePercent ?? (eval.score > 0 ? eval.score : null))
          : null;

      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final quickVal in const [0.0, 25.0, 50.0, 75.0, 100.0]) ...[
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () =>
                    _saveQuickPrimaryValue(project, explicitPercent: quickVal),
                child: Container(
                  height: h,
                  constraints: BoxConstraints(minWidth: compact ? 30 : 34),
                  padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: currentPct != null &&
                            (currentPct - quickVal).abs() < 0.5
                        ? (quickVal == 0
                              ? Colors.orange.shade600
                              : Colors.green.shade600)
                        : (isDark ? Colors.white10 : Colors.grey.shade200),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${quickVal.toInt()}',
                    style: TextStyle(
                      fontSize: compact ? 10.5 : 11,
                      fontWeight: FontWeight.bold,
                      color: currentPct != null &&
                              (currentPct - quickVal).abs() < 0.5
                          ? Colors.white
                          : (isDark ? Colors.white70 : Colors.black87),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            SizedBox(
              width: compact ? 48 : 56,
              height: h,
              child: TextField(
                controller: primaryCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: false,
                ),
                textInputAction: TextInputAction.done,
                style: TextStyle(
                  fontSize: compact ? 11 : 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                onChanged: (_) {
                  setState(() => _dirtyQuickProjectIds.add(project.id));
                },
                onSubmitted: (_) => _saveQuickPrimaryValue(project),
                decoration: InputDecoration(
                  hintText: '%',
                  hintStyle: const TextStyle(fontSize: 10.5, color: Colors.grey),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(
                      color: isDirty
                          ? Colors.green.shade400
                          : (isDark ? Colors.white24 : Colors.grey.shade300),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(
                      color: Colors.purple,
                      width: 1.2,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            _buildQuickSaveIconButton(project, isDirty, size: h),
          ],
        ),
      );
    }

    if (primaryType == 'DURATION') {
      final minCtrl = _getOrCreateMinuteCtrl(project, eval);
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: compact ? 52 : 58,
              height: h,
              child: TextField(
                controller: primaryCtrl,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                onChanged: (_) {
                  setState(() => _dirtyQuickProjectIds.add(project.id));
                },
                onSubmitted: (_) => _saveQuickPrimaryValue(project),
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: const TextStyle(fontSize: 10.5, color: Colors.grey),
                  suffixText: 'sa',
                  suffixStyle: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue.shade600,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(
                      color: isDirty
                          ? Colors.green.shade400
                          : (isDark ? Colors.white24 : Colors.grey.shade300),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(color: Colors.blue, width: 1.2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            SizedBox(
              width: compact ? 54 : 60,
              height: h,
              child: TextField(
                controller: minCtrl,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
                onChanged: (_) {
                  setState(() => _dirtyQuickProjectIds.add(project.id));
                },
                onSubmitted: (_) => _saveQuickPrimaryValue(project),
                decoration: InputDecoration(
                  hintText: '0',
                  hintStyle: const TextStyle(fontSize: 10.5, color: Colors.grey),
                  suffixText: 'dk',
                  suffixStyle: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue.shade600,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: BorderSide(
                      color: isDirty
                          ? Colors.green.shade400
                          : (isDark ? Colors.white24 : Colors.grey.shade300),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(6),
                    borderSide: const BorderSide(color: Colors.blue, width: 1.2),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            _buildQuickSaveIconButton(project, isDirty, size: h),
          ],
        ),
      );
    }

    // NUMERIC (Sayısal Değer)
    final targetStr = project.targetValue % 1 == 0
        ? project.targetValue.toStringAsFixed(0)
        : project.targetValue.toStringAsFixed(1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: compact ? 76 : 88,
          height: h,
          child: TextField(
            controller: primaryCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.done,
            style: TextStyle(
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white : Colors.black87,
            ),
            onChanged: (_) {
              setState(() => _dirtyQuickProjectIds.add(project.id));
            },
            onSubmitted: (_) => _saveQuickPrimaryValue(project),
            decoration: InputDecoration(
              hintText: 'Hedef: $targetStr',
              hintStyle: const TextStyle(fontSize: 10, color: Colors.grey),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: BorderSide(
                  color: isDirty
                      ? Colors.green.shade400
                      : (isDark ? Colors.white24 : Colors.grey.shade300),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Colors.purple, width: 1.2),
              ),
            ),
          ),
        ),
        const SizedBox(width: 5),
        _buildQuickSaveIconButton(project, isDirty, size: h),
      ],
    );
  }

  Widget _buildProjectsSection(bool isDark, bool isMobile) {
    final activeProjects = widget.appState.projects
        .where((p) => !p.isArchived)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.rocket_launch,
              size: 17,
              color: Colors.purple,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Row(
                children: [
                  Text(
                    'Günün Projeleri',
                    style: TextStyle(
                      fontSize: isMobile ? 13 : 14,
                      fontWeight: FontWeight.bold,
                      color: Colors.purple.shade700,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '(${activeProjects.length})',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
            // 1- Kompakt | 2- Detaylı Ayarı
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () => _setProjectsViewMode(true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: _isProjectsCompactMode
                            ? Colors.purple
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Kompakt',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _isProjectsCompactMode
                              ? Colors.white
                              : (isDark ? Colors.white70 : Colors.black54),
                        ),
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _setProjectsViewMode(false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: !_isProjectsCompactMode
                            ? Colors.purple
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Detaylı',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: !_isProjectsCompactMode
                              ? Colors.white
                              : (isDark ? Colors.white70 : Colors.black54),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (activeProjects.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? Colors.white10 : Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Center(
              child: Text(
                'Kayıtlı aktif proje bulunmuyor.',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.grey,
                ),
              ),
            ),
          )
        else
          ...activeProjects.map((project) {
            final ProjectEvaluation? eval = _findEvalForProject(project);
            final primaryType = _getPrimaryInputType(project);
            final bool isSkipped = eval?.isSkipped ?? false;

            final hasEval = eval != null &&
                (eval.isSkipped ||
                    eval.performancePercent != null ||
                    project.trackNumeric ||
                    (!project.trackPercentage && !project.trackNumeric && eval.score > 0) ||
                    eval.durationHours > 0 ||
                    (eval.note != null && eval.note!.trim().isNotEmpty) ||
                    eval.checkedSteps.isNotEmpty);

            String durationStr = '';
            if (eval != null && eval.durationHours > 0) {
              final h = eval.durationHours.toInt();
              final m = ((eval.durationHours - h) * 60).round();
              if (h > 0 && m > 0) {
                durationStr = '${h}s ${m}d';
              } else if (h > 0) {
                durationStr = '$h sa';
              } else {
                durationStr = '$m dk';
              }
            }

            void openDetailPopup() {
              showProjectEvaluationDialog(
                context: context,
                project: project,
                date: _normalizedDate,
                onSaved: () {
                  final updatedEval = _findEvalForProject(project);
                  _syncQuickControllersForProject(project, updatedEval);
                  setState(() {});
                },
              );
            }

            final bool hasNote =
                eval != null &&
                !eval.isSkipped &&
                eval.note != null &&
                eval.note!.trim().isNotEmpty;

            // Puan / Değer göstergesi metni ve rengi
            final int currentPasCount = widget.appState.getPasCount(
              project.id,
              _normalizedDate,
            );
            String? badgeLabel;
            Color badgeBg = Colors.purple.withValues(alpha: 0.10);
            Color badgeFg = Colors.purple.shade700;
            if (hasEval && !isSkipped) {
              final limitStatus = eval.getLimitStatus(project);
              final bool isReverseFail =
                  limitStatus == 'FAIL' &&
                  (eval.appliedReverseLimit ?? project.isReverseLimit);
              if (project.checkSteps.isNotEmpty) {
                final totalSteps = eval.getEffectiveSteps(project.checkSteps).length;
                final pctPart = (project.trackPercentage && eval.performancePercent != null)
                    ? '%${eval.performancePercent!.toStringAsFixed(0)} · '
                    : '';
                badgeLabel = '$pctPart${eval.checkedSteps.length}/$totalSteps';
              } else if (project.trackPercentage && eval.performancePercent != null) {
                badgeLabel = '%${eval.performancePercent!.toStringAsFixed(0)}';
              } else if (project.trackNumeric) {
                badgeLabel = isReverseFail
                    ? eval.score.toStringAsFixed(0)
                    : '${eval.score.toStringAsFixed(0)} Puan';
              } else if (eval.durationHours > 0) {
                // Zaman tipinden log girilmiş ve yüzdesellik seçilmemişse sağ üst boş kalır
                badgeLabel = null;
              } else {
                badgeLabel = null;
              }
              if (limitStatus == 'FAIL') {
                final pasCnt = widget.appState.getPasCount(project.id, eval.sessionDate);
                if (isReverseFail) {
                  badgeLabel = badgeLabel != null && badgeLabel.isNotEmpty
                      ? '$badgeLabel · Limit Aşımı${pasCnt > 0 ? " (Pas $pasCnt)" : ""}'
                      : 'Limit Aşımı${pasCnt > 0 ? " (Pas $pasCnt)" : ""}';
                } else {
                  badgeLabel = badgeLabel != null && badgeLabel.isNotEmpty
                      ? '$badgeLabel · Pas $pasCnt'
                      : 'Pas $pasCnt';
                }
                badgeBg = Colors.red.withValues(alpha: 0.16);
                badgeFg = Colors.red.shade700;
              } else if (limitStatus == 'EXACT') {
                badgeLabel ??= durationStr.isNotEmpty ? durationStr : 'Limitte';
                badgeBg = Colors.amber.withValues(alpha: 0.22);
                badgeFg = Colors.amber.shade900;
              } else if (badgeLabel != null) {
                final bool isZeroPct =
                    limitStatus == null &&
                    eval.performancePercent != null &&
                    eval.performancePercent == 0;
                badgeBg = isZeroPct
                    ? Colors.orange.withValues(alpha: 0.16)
                    : Colors.green.withValues(alpha: 0.16);
                badgeFg = isZeroPct ? Colors.orange.shade800 : Colors.green.shade700;
              }
            } else if (isSkipped) {
              badgeLabel = project.checkSteps.isNotEmpty
                  ? '${project.checkSteps.length} Adım'
                  : 'Detay';
              badgeBg = Colors.purple.withValues(alpha: 0.10);
              badgeFg = Colors.purple.shade700;
            } else if (currentPasCount > 0) {
              badgeLabel = 'Pas $currentPasCount';
              badgeBg = Colors.red.withValues(alpha: 0.12);
              badgeFg = Colors.red.shade700;
            } else {
              badgeLabel = project.checkSteps.isNotEmpty
                  ? '${project.checkSteps.length} Adım'
                  : 'Detay';
              badgeBg = Colors.purple.withValues(alpha: 0.10);
              badgeFg = Colors.purple.shade700;
            }

            final bool showInlineInput =
                primaryType == 'PERCENTAGE' ||
                primaryType == 'DURATION' ||
                primaryType == 'NUMERIC';

            // ── 1. KOMPAKT MOD ──
            if (_isProjectsCompactMode) {
              return Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: hasEval
                      ? (isDark
                            ? Colors.purple.shade900.withValues(alpha: 0.18)
                            : Colors.purple.shade50.withValues(alpha: 0.45))
                      : (isDark
                            ? const Color(0xFF222222)
                            : Colors.grey.shade50),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasEval
                        ? (isDark
                              ? Colors.purple.shade700
                              : Colors.purple.shade200)
                        : (isDark ? Colors.white12 : Colors.grey.shade300),
                    width: hasEval ? 1.0 : 0.7,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Satır: Proje Adı + Puan/Değer Göstergesi + hemen sağında Pas
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: openDetailPopup,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Color(project.colorValue),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      project.title,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: isMobile ? 12.5 : 13,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        // Puan / Değer Göstergesi (tıklayınca pop-up açar)
                        if (badgeLabel != null) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: openDetailPopup,
                            child: Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badgeLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: badgeFg,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        // Pas butonu hemen göstergenin sağında
                        _buildQuickPasButton(project, isSkipped, isDark, pasCount: currentPasCount),
                      ],
                    ),

                    // 2. Satır: Hızlı 1. Girdi (Yüzde 0-25-50-75-100 / Saat-Dk / Sayısal)
                    if (showInlineInput) ...[
                      const SizedBox(height: 5),
                      _buildQuickInputRow(
                        project,
                        eval,
                        isDark,
                        isMobile,
                        openDetailPopup,
                        compact: true,
                      ),
                    ],

                    // Not varsa göster; yoksa hiç yer kaplama
                    if (hasNote) ...[
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: openDetailPopup,
                        child: Text(
                          eval.note!,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white70 : Colors.black54,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }

            // ── 2. DETAYLI MOD ──
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: hasEval
                    ? (isDark
                        ? Colors.purple.shade900.withValues(alpha: 0.2)
                        : Colors.purple.shade50.withValues(alpha: 0.5))
                    : (isDark
                        ? const Color(0xFF222222)
                        : Colors.grey.shade50),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: hasEval
                      ? (isDark ? Colors.purple.shade700 : Colors.purple.shade200)
                      : (isDark ? Colors.white12 : Colors.grey.shade300),
                  width: hasEval ? 1.2 : 0.8,
                ),
              ),
              child: Padding(
                padding: EdgeInsets.all(isMobile ? 10.0 : 12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: openDetailPopup,
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(project.colorValue),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    project.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: isMobile ? 13 : 14,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (badgeLabel != null) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: openDetailPopup,
                            child: Container(
                              height: 22,
                              padding: const EdgeInsets.symmetric(horizontal: 7),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                badgeLabel,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: badgeFg,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        _buildQuickPasButton(project, isSkipped, isDark, pasCount: currentPasCount),
                        const SizedBox(width: 4),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: openDetailPopup,
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.open_in_new_rounded,
                              size: 15,
                              color: Colors.purple,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (project.trackDuration)
                          _buildFeatureBadge('Saat / Dk', isDark),
                        if (project.trackPercentage)
                          _buildFeatureBadge('Yüzde', isDark),
                        if (project.trackNumeric)
                          _buildFeatureBadge('Sayısal Değer', isDark),
                        if (project.checkSteps.isNotEmpty)
                          _buildFeatureBadge('${project.checkSteps.length} Adım', isDark),
                        if (project.trackNote)
                          _buildFeatureBadge('Proje Notu', isDark),
                      ],
                    ),
                    if (showInlineInput) ...[
                      const SizedBox(height: 8),
                      _buildQuickInputRow(
                        project,
                        eval,
                        isDark,
                        isMobile,
                        openDetailPopup,
                        compact: false,
                      ),
                    ],
                    if (hasEval && !isSkipped) ...[
                      if (eval.durationHours > 0 || eval.checkedSteps.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (eval.durationHours > 0) ...[
                              Icon(Icons.schedule, size: 12, color: Colors.grey.shade600),
                              const SizedBox(width: 4),
                              Text(
                                durationStr,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                              const SizedBox(width: 10),
                            ],
                            if (eval.checkedSteps.isNotEmpty) ...[
                              Icon(Icons.check_box_outlined, size: 12, color: Colors.grey.shade600),
                              const SizedBox(width: 4),
                              Text(
                                '${eval.checkedSteps.length}/${eval.getEffectiveSteps(project.checkSteps).length} Adım',
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                            ],
                          ],
                        ),
                      ],
                      if (hasNote) ...[
                        const SizedBox(height: 5),
                        InkWell(
                          onTap: openDetailPopup,
                          child: Text(
                            eval.note!,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildFeatureBadge(String label, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isDark ? Colors.white10 : Colors.grey.shade200,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          color: isDark ? Colors.white60 : Colors.grey.shade700,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildTagAreaForItem(_NoteItemController item, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ...item.tags.asMap().entries.map((mapEntry) {
              final tagIdx = mapEntry.key;
              final tag = mapEntry.value;
              return Container(
                padding: const EdgeInsets.only(left: 8, right: 4, top: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.amber.shade900.withValues(alpha: 0.3)
                      : Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? Colors.amber.shade700 : Colors.amber.shade300,
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '#$tag',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.amber.shade200 : Colors.amber.shade900,
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        setState(() {
                          item.tags.removeAt(tagIdx);
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(2.0),
                        child: Icon(
                          Icons.close,
                          size: 13,
                          color: isDark ? Colors.amber.shade300 : Colors.amber.shade800,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (item.isAddingTag) ...[
              Container(
                width: 140,
                height: 30,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2C2C2C) : Colors.white,
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(color: Colors.amber, width: 1.2),
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 8),
                    Text(
                      '#',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.amber.shade800,
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: item.tagController,
                        focusNode: item.tagFocusNode,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                          hintText: 'Etiket...',
                          hintStyle: TextStyle(fontSize: 11, color: Colors.grey),
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                          border: InputBorder.none,
                        ),
                        onSubmitted: (_) => _commitTag(item),
                      ),
                    ),
                    InkWell(
                      onTap: () => _commitTag(item),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(Icons.check, size: 16, color: Colors.green),
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        setState(() {
                          item.tagController.clear();
                          item.isAddingTag = false;
                        });
                      },
                      child: const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: Icon(Icons.close, size: 15, color: Colors.grey),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  setState(() {
                    item.isAddingTag = true;
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    item.tagFocusNode.requestFocus();
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white10 : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark ? Colors.white24 : Colors.grey.shade300,
                      style: BorderStyle.solid,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.add,
                        size: 13,
                        color: isDark ? Colors.amber.shade300 : Colors.amber.shade800,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Etiket Ekle',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: isDark ? Colors.amber.shade300 : Colors.amber.shade800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _isEditMode ? _buildEditView() : _buildReadView();
  }
}
