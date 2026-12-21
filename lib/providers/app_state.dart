import 'dart:convert';
import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../utils/id_generator.dart';
import '../utils/recurrence_helper.dart';
import 'package:syncfusion_flutter_calendar/calendar.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/event.dart';
import '../models/task_item.dart';
import '../models/project.dart';
import '../models/project_evaluation.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../models/serit.dart';
import '../models/topic.dart';
import '../models/topic_plan.dart';
import '../models/note.dart';
import '../models/day_note.dart';
import '../models/weekly_matrix_model.dart';
import '../models/weekly_hour_limit.dart';
import '../services/notification_service.dart';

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

class AppState extends ChangeNotifier {
  static const String appVersion = '3.45';
  bool _showSeritOverlay = true;
  bool get showSeritOverlay => _showSeritOverlay;
  void toggleSeritOverlay() {
    _showSeritOverlay = !_showSeritOverlay;
    notifyListeners();
  }
  List<String> _deletedTaskIds = [];
  List<String> _deletedEventIds = [];
  List<String> _deletedDayNoteIds = [];
  List<String> _deletedProjectIds = [];
  bool _selectedProjectIdsNeedsInit = false;

  Future<void> _saveDeletedIds() async {
    // Sınırlandırma (LRU cap): Bellek ve çerez şişmesini önlemek için en fazla son 200 silinmiş ID tutulur
    if (_deletedTaskIds.length > 200) {
      _deletedTaskIds = _deletedTaskIds.sublist(_deletedTaskIds.length - 200);
    }
    if (_deletedEventIds.length > 200) {
      _deletedEventIds = _deletedEventIds.sublist(_deletedEventIds.length - 200);
    }
    if (_deletedDayNoteIds.length > 200) {
      _deletedDayNoteIds = _deletedDayNoteIds.sublist(_deletedDayNoteIds.length - 200);
    }
    if (_deletedProjectIds.length > 200) {
      _deletedProjectIds = _deletedProjectIds.sublist(_deletedProjectIds.length - 200);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('deletedTaskIds', _deletedTaskIds);
    await prefs.setStringList('deletedEventIds', _deletedEventIds);
    await prefs.setStringList('deletedDayNoteIds', _deletedDayNoteIds);
    await prefs.setStringList('deletedProjectIds', _deletedProjectIds);
  }

  List<Event> _events = [];
  List<TaskItem> _tasks = [];
  List<Project> _projects = [];
  List<ProjectEvaluation> _evaluations = [];
  List<String> _selectedProjectIds = ['no_project'];
  bool _isBulkMode = false;
  final Set<String> _selectedEventIds = {};

  bool get isBulkMode => _isBulkMode;
  Set<String> get selectedEventIds => _selectedEventIds;

  Map<String, String> _paintedDays =
      {}; // key: "yyyy-MM-dd", value: color string
  Map<String, String> get paintedDays => _paintedDays;

  List<DayNote> _dayNotes = [];
  List<DayNote> get dayNotes => _dayNotes;

  List<Note> _notes = [];
  List<Note> get notes => _notes;
  late Future<void> _loadDataFuture;

  String _quickNote = '';
  String get quickNote => _quickNote;

  Future<void> updateQuickNote(String note) async {
    _quickNote = note;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('quickNote', _quickNote);
    await prefs.setString('quickNoteUpdatedAt', DateTime.now().toIso8601String());
    if (_user != null) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
          email: _user!.email,
        );
        await _firestoreService.saveQuickNote(_firestoreUserId!, _quickNote);
      } catch (e) {
        debugPrint('Firestore save quickNote error: $e');
        _lastFirebaseError = 'QuickNote: $e';
        notifyListeners();
      }
    }
  }

  // Notlar sıralama modu: 'updated_desc' (Varsayılan - Son Değişiklik), 'manual' (Manuel Sıra)
  // İleride yeni sıralama seçenekleri (örn: 'created_desc', 'title_asc') kolayca eklenebilir.
  String _notesSortMode = 'updated_desc';
  String get notesSortMode => _notesSortMode;

  Future<void> setNotesSortMode(String mode) async {
    if (_notesSortMode == mode) return;
    _notesSortMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('notesSortMode', mode);
  }

  Future<void> addNote(Note note) async {
    final now = DateTime.now();
    _notes.insert(0, note.copyWith(updatedAt: now));
    notifyListeners();
    await saveNotes();
  }

  Future<void> updateNote(Note note) async {
    final idx = _notes.indexWhere((n) => n.id == note.id);
    if (idx != -1) {
      _notes[idx] = note.copyWith(updatedAt: DateTime.now());
      notifyListeners();
      await saveNotes();
    }
  }

  Future<void> deleteNote(String noteId) async {
    _notes.removeWhere((n) => n.id == noteId);
    notifyListeners();
    await saveNotes();
  }

  Future<void> reorderNotes(List<Note> reorderedList) async {
    _notes = List.from(reorderedList);
    notifyListeners();
    await saveNotes();
  }

  Future<void> saveNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
    await prefs.setStringList('keepNotes', notesJson);
    await prefs.setString('keepNotesUpdatedAt', DateTime.now().toIso8601String());
    if (_user != null) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
          email: _user!.email,
        );
        await _firestoreService.saveNotes(_firestoreUserId!, _notes.map((n) => n.toJson()).toList());
      } catch (e) {
        debugPrint('Firestore saveNotes error: $e');
        _lastFirebaseError = 'Notes: $e';
        notifyListeners();
      }
    }
  }

  List<String> _customTaskOrder = [];
  List<String> get customTaskOrder => _customTaskOrder;

  Future<void> updateTaskOrder(List<String> newOrder) async {
    _customTaskOrder = newOrder;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('customTaskOrder', _customTaskOrder);
    if (_user != null) {
      try {
        await _firestoreService.saveTaskOrder(_user!.uid, _customTaskOrder);
      } catch (e) {
        debugPrint('Firestore save taskOrder error: $e');
      }
    }
  }

  List<Serit> _serits = [];
  List<Serit> get serits => _serits;

  bool _showSeritView = false;
  bool get showSeritView => _showSeritView;

  bool _showPlanView = false;
  bool get showPlanView => _showPlanView;

  bool _showRecentView = false;
  bool get showRecentView => _showRecentView;

  bool _showDailyNotesView = false;
  bool get showDailyNotesView => _showDailyNotesView;

  bool _showWeekly2View = false;
  bool get showWeekly2View => _showWeekly2View;

  Map<String, String> _idealWeekMatrix = {};
  Map<String, String> get idealWeekMatrix => _idealWeekMatrix;

  List<WeeklyKeywordRule> _weeklyKeywordRules = [];
  List<WeeklyKeywordRule> get weeklyKeywordRules => _weeklyKeywordRules;

  List<WeeklyHourLimit> _weeklyHourLimits = [];
  List<WeeklyHourLimit> get weeklyHourLimits => _weeklyHourLimits;

  bool _weekly2HideEmptyHours = false;
  bool get weekly2HideEmptyHours => _weekly2HideEmptyHours;

  List<Topic> _topics = [];
  List<Topic> get topics => _topics;

  List<TopicPlan> _topicPlans = [];
  List<TopicPlan> get topicPlans => _topicPlans;

  bool _isSeritDraftActive = false;
  bool get isSeritDraftActive => _isSeritDraftActive;
  Serit? _draftExistingSerit;
  Serit? get draftExistingSerit => _draftExistingSerit;
  DateTime? _draftStartDate;
  DateTime? get draftStartDate => _draftStartDate;

  void setBulkMode(bool active) {
    _isBulkMode = active;
    if (!active) {
      _selectedEventIds.clear();
    }
    notifyListeners();
  }

  void toggleEventSelection(String id) {
    if (_selectedEventIds.contains(id)) {
      _selectedEventIds.remove(id);
    } else {
      _selectedEventIds.add(id);
    }
    if (_selectedEventIds.isEmpty) {
      _isBulkMode = false;
    }
    notifyListeners();
  }

  void clearSelection() {
    _selectedEventIds.clear();
    _isBulkMode = false;
    notifyListeners();
  }

  // Firebase properties
  User? _user;
  String? _firestoreUserId;
  bool _autoSync = true;
  bool _isSyncing = false;
  final AuthService _authService = AuthService();
  final FirestoreService _firestoreService = FirestoreService();
  StreamSubscription<User?>? _authSub;

  StreamSubscription<List<TaskItem>>? _tasksSubscription;
  StreamSubscription<List<Event>>? _eventsSubscription;
  StreamSubscription<List<Project>>? _projectsSubscription;
  StreamSubscription<List<ProjectEvaluation>>? _evaluationsSubscription;
  StreamSubscription<List<DayNote>>? _dayNotesSubscription;
  StreamSubscription<List<Serit>>? _seritsSubscription;
  StreamSubscription<List<Topic>>? _topicsSubscription;
  StreamSubscription<List<TopicPlan>>? _topicPlansSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _keepNotesSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _quickNoteSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _filterPresetsSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _idealWeekMatrixSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _idealWeekKeywordsSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _weeklyHourLimitsSubscription;

  List<SavedFilterPreset> _savedFilterPresets = [];
  List<SavedFilterPreset> get savedFilterPresets => _savedFilterPresets;

  final Map<String, bool> _eventTagsExpandedState = {};
  final Map<String, bool> _taskTagsExpandedState = {};
  String? _lastFirebaseError;
  String? get lastFirebaseError => _lastFirebaseError;

  void clearFirebaseError() {
    _lastFirebaseError = null;
    notifyListeners();
  }

  bool isEventTagExpanded(String tag) => _eventTagsExpandedState[tag] ?? true;
  bool isTaskTagExpanded(String tag) => _taskTagsExpandedState[tag] ?? true;

  void setEventTagExpanded(String tag, bool expanded) {
    _eventTagsExpandedState[tag] = expanded;
    _saveExpandedStates();
  }

  void setTaskTagExpanded(String tag, bool expanded) {
    _taskTagsExpandedState[tag] = expanded;
    _saveExpandedStates();
  }

  Future<void> _saveExpandedStates() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'eventTagsExpandedState',
      json.encode(_eventTagsExpandedState),
    );
    await prefs.setString(
      'taskTagsExpandedState',
      json.encode(_taskTagsExpandedState),
    );
  }

  User? get firebaseUser => _user;
  String? get firestoreUserId => _firestoreUserId;
  bool get autoSync => _autoSync;
  bool get isSyncing => _isSyncing;

  // ---- Etkinlik kategorileri ----
  List<String> _eventTags = ['Genel'];
  List<String> _selectedEventTags = ['Genel'];
  Map<String, List<String>> _eventSubTags = {'Genel': []};
  List<String> _selectedEventSubTags = [];

  // ---- Görev kategorileri ----
  List<String> _taskTags = ['Yapılacaklar'];
  List<String> _selectedTaskTags = ['Yapılacaklar'];
  Map<String, List<String>> _taskSubTags = {'Yapılacaklar': []};
  List<String> _selectedTaskSubTags = [];

  /// [LEGACY COMPAT] Etkinlik taglarını döner — eski kod için.
  List<String> get availableTags => _eventTags;
  List<String> get selectedTags => _selectedEventTags;
  Map<String, List<String>> get categorySubTags => _eventSubTags;
  List<String> get selectedSubTags => _selectedEventSubTags;

  List<int> _selectedImportances = [0, 1, 2];
  String _searchQuery = '';
  int _searchResultIndex = 0;
  List<dynamic> _searchResults = [];
  CalendarView _calendarView = CalendarView.month;
  bool _hideEmptyHours = true;
  bool _fitToScreen = false;
  int _firstDayOfWeek = 1; // Default to Monday
  int _currentTabIndex = 0;
  int get currentTabIndex => _currentTabIndex;
  final CalendarController calendarController = CalendarController();
  DateTime _displayDate = DateTime.now();
  bool _showHiddenEvents = false;
  bool get showHiddenEvents => _showHiddenEvents;
  double _fontSizeMultiplier = 1.0;
  double get fontSizeMultiplier => _fontSizeMultiplier;

  bool _isDarkMode = false;
  bool get isDarkMode => _isDarkMode;

  void toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isDarkMode', _isDarkMode);
  }

  bool _expandShortDuration = false;
  bool get expandShortDuration => _expandShortDuration;

  void toggleExpandShortDuration() {
    _expandShortDuration = !_expandShortDuration;
    notifyListeners();
  }

  List<Event> get events => _events;
  List<TaskItem> get tasks => _tasks;
  List<Project> get projects => _projects;
  List<ProjectEvaluation> get evaluations => _evaluations;
  List<String> get selectedProjectIds => _selectedProjectIds;

  // --- Yeni ayrı kategori getter'ları ---
  List<String> get eventTags => _eventTags;
  List<String> get selectedEventTags => _selectedEventTags;
  Map<String, List<String>> get eventSubTags => _eventSubTags;
  List<String> get selectedEventSubTags => _selectedEventSubTags;

  List<String> get taskTags => _taskTags;
  List<String> get selectedTaskTags => _selectedTaskTags;
  Map<String, List<String>> get taskSubTags => _taskSubTags;
  List<String> get selectedTaskSubTags => _selectedTaskSubTags;

  List<String> getSortedEventTagsByUsage() {
    final counts = <String, int>{};
    for (final e in _events) {
      if (e.tag.isNotEmpty) {
        counts[e.tag] = (counts[e.tag] ?? 0) + 1;
      }
    }
    final list = List<String>.from(_eventTags);
    list.sort((a, b) {
      final countA = counts[a] ?? 0;
      final countB = counts[b] ?? 0;
      if (countB != countA) return countB.compareTo(countA);
      return a.compareTo(b);
    });
    return list;
  }

  List<String> getSortedTaskTagsByUsage() {
    final counts = <String, int>{};
    for (final t in _tasks) {
      if (t.tag.isNotEmpty) {
        counts[t.tag] = (counts[t.tag] ?? 0) + 1;
      }
    }
    final list = List<String>.from(_taskTags);
    list.sort((a, b) {
      final countA = counts[a] ?? 0;
      final countB = counts[b] ?? 0;
      if (countB != countA) return countB.compareTo(countA);
      return a.compareTo(b);
    });
    return list;
  }

  // ---- Kategori default renkleri ----
  final Map<String, int> _eventTagColors = {};
  final Map<String, int> _taskTagColors = {};

  static const Map<String, int> _builtInTagColors = {
    'Genel': 0xFF2196F3, // blue
    'İş': 0xFF9C27B0, // purple
    'Kişisel': 0xFF4CAF50, // green
    'Eğitim': 0xFFFF9800, // orange
    'Sağlık': 0xFFE91E63, // pink
    'Finans': 0xFF009688, // teal
  };

  int? getEventTagColor(String tag) {
    return _eventTagColors[tag] ?? _builtInTagColors[tag];
  }

  int? getTaskTagColor(String tag) {
    return _taskTagColors[tag] ?? _builtInTagColors[tag];
  }

  void setEventTagColor(String tag, int colorValue) {
    _eventTagColors[tag] = colorValue;
    notifyListeners();
    _saveTagColors();
  }

  void setTaskTagColor(String tag, int colorValue) {
    _taskTagColors[tag] = colorValue;
    notifyListeners();
    _saveTagColors();
  }

  Future<void> _saveTagColors() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'eventTagColors',
      json.encode(_eventTagColors.map((k, v) => MapEntry(k, v))),
    );
    await prefs.setString(
      'taskTagColors',
      json.encode(_taskTagColors.map((k, v) => MapEntry(k, v))),
    );
    if (_user != null) {
      try {
        await _firestoreService.saveCategoryColors(
          _user!.uid,
          _eventTagColors,
          _taskTagColors,
        );
      } catch (e) {
        debugPrint('Firestore save tag colors error: $e');
      }
    }
  }

  Future<void> _loadTagColors(SharedPreferences prefs) async {
    final eventJson = prefs.getString('eventTagColors');
    if (eventJson != null) {
      try {
        final decoded = json.decode(eventJson) as Map<String, dynamic>;
        decoded.forEach((k, v) => _eventTagColors[k] = v as int);
      } catch (_) {}
    }
    final taskJson = prefs.getString('taskTagColors');
    if (taskJson != null) {
      try {
        final decoded = json.decode(taskJson) as Map<String, dynamic>;
        decoded.forEach((k, v) => _taskTagColors[k] = v as int);
      } catch (_) {}
    }
  }

  List<int> get selectedImportances => _selectedImportances;
  String get searchQuery => _searchQuery;
  int get searchResultIndex => _searchResultIndex;
  List<dynamic> get searchResults => _searchResults;
  CalendarView get calendarView => _calendarView;
  bool get hideEmptyHours => _hideEmptyHours;
  bool get fitToScreen => _fitToScreen;
  int get firstDayOfWeek => _firstDayOfWeek;
  DateTime get displayDate => _displayDate;

  void setDisplayDate(DateTime date) {
    if (_displayDate.year != date.year ||
        _displayDate.month != date.month ||
        _displayDate.day != date.day) {
      _displayDate = date;
      notifyListeners();
    }
  }

  /// Etkinlik için tag + subtag filtresi
  bool _matchesEventTagAndSubTag(String tag, String? subTag) {
    if (!_selectedEventTags.contains(tag)) return false;
    final allowedSubTags = _eventSubTags[tag] ?? [];
    if (allowedSubTags.isEmpty) return true;
    if (subTag == null || subTag.trim().isEmpty) return true;
    return _selectedEventSubTags.contains('$tag:$subTag') ||
        _selectedEventSubTags.contains(subTag);
  }

  /// Görev için tag + subtag filtresi
  bool _matchesTaskTagAndSubTag(String tag, String? subTag) {
    if (!_selectedTaskTags.contains(tag)) return false;
    final allowedSubTags = _taskSubTags[tag] ?? [];
    if (allowedSubTags.isEmpty) return true;
    if (subTag == null || subTag.trim().isEmpty) return true;
    return _selectedTaskSubTags.contains('$tag:$subTag') ||
        _selectedTaskSubTags.contains(subTag);
  }

  List<Event> get filteredEvents {
    return _events.where((e) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          e.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          e.description.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesTag = _matchesEventTagAndSubTag(e.tag, e.subTag);
      final matchesImportance = _selectedImportances.contains(e.importance);
      final projectKey = e.projectId ?? 'no_project';
      final matchesProject = _selectedProjectIds.contains(projectKey);
      final matchesHidden = _showHiddenEvents || !e.isHidden;
      return matchesSearch &&
          matchesTag &&
          matchesImportance &&
          matchesProject &&
          matchesHidden;
    }).toList();
  }

  List<TaskItem> get filteredTasks {
    return _tasks.where((t) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          t.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          t.details.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesTag = _matchesTaskTagAndSubTag(t.tag, t.subTag);
      final matchesImportance = _selectedImportances.contains(t.importance);
      final projectKey = t.projectId ?? 'no_project';
      final matchesProject = _selectedProjectIds.contains(projectKey);
      final matchesHidden = _showHiddenEvents || !t.isHidden;
      return matchesSearch &&
          matchesTag &&
          matchesImportance &&
          matchesProject &&
          matchesHidden;
    }).toList();
  }

  List<Project> get filteredProjects {
    return _projects.where((p) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          p.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          p.description.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesTag = _matchesEventTagAndSubTag(p.tag, p.subTag);
      final isNotArchived = !p.isArchived && p.status != 'COMPLETED';
      return matchesSearch && matchesTag && isNotArchived;
    }).toList();
  }

  bool _silentSignInAttempted = false;

  Future<void> _attemptSilentSignIn() async {
    if (_silentSignInAttempted) return;
    _silentSignInAttempted = true;
    try {
      final credential = await _authService.signInSilently();
      if (credential != null && credential.user != null) {
        _user = credential.user;
        notifyListeners();
        if (_autoSync) {
          await syncDataWithFirebase();
        }
      }
    } catch (e) {
      debugPrint('Silent sign in failed: $e');
    }
  }

  AppState() {
    _loadDataFuture = _loadData();
    _authSub = _authService.authStateChanges.listen((user) async {
      await _loadDataFuture;
      _user = user;
      if (user != null) {
        _firestoreUserId = await _firestoreService.getOrCreateSiralId(
          user.uid,
          email: user.email,
        );
        notifyListeners();
        if (_autoSync) {
          syncDataWithFirebase();
          _startFirestoreListeners(_firestoreUserId!);
        } else {
          _cancelFirestoreListeners();
        }
      } else {
        _firestoreUserId = null;
        _cancelFirestoreListeners();
        notifyListeners();
        _attemptSilentSignIn();
      }
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _cancelFirestoreListeners();
    super.dispose();
  }

  void _startFirestoreListeners(String userId) {
    _cancelFirestoreListeners();

    _tasksSubscription = _firestoreService.getTasks(userId).listen((
      newTasks,
    ) async {
      final filtered = newTasks;
      final oldJson = json.encode(_tasks.map((t) => t.toJson()).toList());
      final newJson = json.encode(filtered.map((t) => t.toJson()).toList());
      if (oldJson != newJson) {
        _tasks = filtered;
        _cleanDuplicateTasks();
        _syncTaskTagsAndSubTags();
        await _saveTasks();
        _ensureAllItemCategoriesExist();
        for (final t in _tasks) {
          NotificationService.scheduleTaskNotifications(t);
        }
        notifyListeners();
      }
    });

    _eventsSubscription = _firestoreService.getEvents(userId).listen((
      newEvents,
    ) async {
      final filtered = newEvents;
      final oldJson = json.encode(_events.map((e) => e.toJson()).toList());
      final newJson = json.encode(filtered.map((e) => e.toJson()).toList());
      if (oldJson != newJson) {
        _events = filtered;
        _cleanDuplicateEvents();
        await _saveEvents();
        _ensureAllItemCategoriesExist();
        for (final e in _events) {
          NotificationService.scheduleEventNotifications(e);
        }
        notifyListeners();
      }
    });

    _projectsSubscription = _firestoreService.getProjects(userId).listen((
      newProjects,
    ) async {
      // Silinmiş projeleri Firestore'dan gelen listeden filtrele
      final filtered = newProjects
          .where((p) => !_deletedProjectIds.contains(p.id))
          .toList();
      // Firestore'da hâlâ duran silinmiş projeleri tekrar sil
      for (final p in newProjects) {
        if (_deletedProjectIds.contains(p.id)) {
          _firestoreDeleteProject(p.id);
        }
      }
      final oldJson = json.encode(_projects.map((p) => p.toJson()).toList());
      final newJson = json.encode(filtered.map((p) => p.toJson()).toList());
      if (oldJson != newJson) {
        _projects = filtered;
        await _saveProjects();
        _initSelectedProjectIdsIfNeeded();
        notifyListeners();
      } else {
        _initSelectedProjectIdsIfNeeded();
      }
    });

    _evaluationsSubscription = _firestoreService.getEvaluations(userId).listen((
      newEvals,
    ) async {
      for (int i = 0; i < newEvals.length; i++) {
        final ev = newEvals[i];
        if (ev.checkStepsSnapshot == null) {
          final proj = _projects.where((p) => p.id == ev.projectId).firstOrNull;
          if (proj != null && (proj.checkSteps.isNotEmpty || ev.checkedSteps.isNotEmpty)) {
            newEvals[i] = ev.copyWith(
              checkStepsSnapshot: ev.getEffectiveSteps(proj.checkSteps),
            );
          }
        }
      }
      final oldJson = json.encode(_evaluations.map((e) => e.toJson()).toList());
      final newJson = json.encode(newEvals.map((e) => e.toJson()).toList());
      if (oldJson != newJson) {
        _evaluations = newEvals;
        await _saveEvaluations();
        notifyListeners();
      }
    });

    _dayNotesSubscription = _firestoreService.getDayNotes(userId).listen((
      newNotes,
    ) async {
      // Silinmiş notları Firestore'dan gelen listeden filtrele
      final filtered = newNotes
          .where((n) => !_deletedDayNoteIds.contains(n.id))
          .toList();
      // Firestore'da hâlâ duran silinmiş notları tekrar sil
      for (final n in newNotes) {
        if (_deletedDayNoteIds.contains(n.id)) {
          _firestoreDeleteDayNote(n.id);
        }
      }
      final oldJson = json.encode(_dayNotes.map((n) => n.toJson()).toList());
      final newJson = json.encode(filtered.map((n) => n.toJson()).toList());
      if (oldJson != newJson) {
        _dayNotes = filtered;
        await _saveDayNotes();
        notifyListeners();
      }
    });

    _seritsSubscription = _firestoreService.getSerits(userId).listen((
      newSerits,
    ) async {
      final oldJson = json.encode(_serits.map((s) => s.toJson()).toList());
      final newJson = json.encode(newSerits.map((s) => s.toJson()).toList());
      if (oldJson != newJson) {
        _serits = newSerits;
        await _saveSerits();
        notifyListeners();
      }
    });

    _topicsSubscription = _firestoreService.getTopics(userId).listen((
      newTopics,
    ) async {
      final oldJson = json.encode(_topics.map((t) => t.toJson()).toList());
      final newJson = json.encode(newTopics.map((t) => t.toJson()).toList());
      if (oldJson != newJson) {
        _topics = newTopics;
        await _saveTopics();
        notifyListeners();
      }
    });

    _topicPlansSubscription = _firestoreService.getTopicPlans(userId).listen((
      newPlans,
    ) async {
      final oldJson = json.encode(_topicPlans.map((p) => p.toJson()).toList());
      final newJson = json.encode(newPlans.map((p) => p.toJson()).toList());
      if (oldJson != newJson) {
        _topicPlans = newPlans;
        _runWaitingPlansCatchUp();
        await _saveTopicPlans();
        notifyListeners();
      }
    });

    _quickNoteSubscription = _firestoreService.getQuickNoteStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          final String remoteNote = (data['note'] ?? '').toString();
          if (_quickNote != remoteNote) {
            _quickNote = remoteNote;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('quickNote', _quickNote);
            notifyListeners();
          }
        }
      } catch (e) {
        debugPrint('Error in quickNote listener: $e');
        _lastFirebaseError = 'Listener quickNote: $e';
        notifyListeners();
      }
    });

    _keepNotesSubscription = _firestoreService.getNotesStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          if (data['notes'] != null) {
            final List<dynamic> remoteList = data['notes'] as List<dynamic>;
            final List<Note> parsedRemoteNotes = remoteList.map((n) => Note.fromJson(Map<String, dynamic>.from(n as Map))).toList();
            final oldJson = json.encode(_notes.map((n) => n.toJson()).toList());
            final newJson = json.encode(parsedRemoteNotes.map((n) => n.toJson()).toList());
            if (oldJson != newJson) {
              _notes = parsedRemoteNotes;
              final prefs = await SharedPreferences.getInstance();
              final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
              await prefs.setStringList('keepNotes', notesJson);
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('Error in keepNotes listener: $e');
        _lastFirebaseError = 'Listener keepNotes: $e';
        notifyListeners();
      }
    });

    _filterPresetsSubscription = _firestoreService.getFilterPresetsStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          if (data['presets'] != null) {
            final List<dynamic> remoteList = data['presets'] as List<dynamic>;
            final List<SavedFilterPreset> parsedRemotePresets = remoteList.map((p) => SavedFilterPreset.fromJson(Map<String, dynamic>.from(p as Map))).toList();
            final oldJson = json.encode(_savedFilterPresets.map((p) => p.toJson()).toList());
            final newJson = json.encode(parsedRemotePresets.map((p) => p.toJson()).toList());
            if (oldJson != newJson) {
              _savedFilterPresets = parsedRemotePresets;
              await _saveFilterPresetsToPrefs();
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('Error in filterPresets listener: $e');
        _lastFirebaseError = 'Listener filterPresets: $e';
        notifyListeners();
      }
    });

    _idealWeekMatrixSubscription = _firestoreService.getIdealWeekMatrixStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          if (data['matrix'] is Map) {
            final Map<String, String> remoteMatrix = Map<String, String>.from(
              (data['matrix'] as Map).map(
                (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
              ),
            );
            final oldJson = json.encode(_idealWeekMatrix);
            final newJson = json.encode(remoteMatrix);
            if (oldJson != newJson) {
              _idealWeekMatrix = remoteMatrix;
              final migrated = _cleanUpAndMigrateUnprefixedWeekMatrixKeys();
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString(
                'ideal_week_matrix',
                json.encode(_idealWeekMatrix),
              );
              if (migrated) {
                _syncIdealWeekMatrixRemote();
              }
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('Error in idealWeekMatrix listener: $e');
      }
    });

    _idealWeekKeywordsSubscription = _firestoreService.getIdealWeekKeywordsStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          if (data['keywords'] is List) {
            final List<dynamic> remoteList = data['keywords'] as List<dynamic>;
            final List<WeeklyKeywordRule> parsedRules = remoteList
                .map((k) => WeeklyKeywordRule.fromJson(Map<String, dynamic>.from(k as Map)))
                .toList();
            final oldJson = json.encode(_weeklyKeywordRules.map((k) => k.toJson()).toList());
            final newJson = json.encode(parsedRules.map((k) => k.toJson()).toList());
            if (oldJson != newJson) {
              _weeklyKeywordRules = parsedRules;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('ideal_week_keywords', newJson);
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('Error in idealWeekKeywords listener: $e');
      }
    });

    _weeklyHourLimitsSubscription = _firestoreService.getWeeklyHourLimitsStream(userId).listen((snapshot) async {
      try {
        if (snapshot.exists && snapshot.data() != null) {
          final data = snapshot.data()!;
          final remoteList = data['limits'] as List<dynamic>?;
          if (remoteList != null) {
            final List<WeeklyHourLimit> parsedLimits = remoteList
                .map((l) => WeeklyHourLimit.fromJson(Map<String, dynamic>.from(l as Map)))
                .toList();
            final oldJson = json.encode(_weeklyHourLimits.map((l) => l.toJson()).toList());
            final newJson = json.encode(parsedLimits.map((l) => l.toJson()).toList());
            if (oldJson != newJson) {
              _weeklyHourLimits = parsedLimits;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('weekly_hour_limits', newJson);
              notifyListeners();
            }
          }
        }
      } catch (e) {
        debugPrint('Error in weeklyHourLimits listener: $e');
      }
    });
  }

  void _cancelFirestoreListeners() {
    _tasksSubscription?.cancel();
    _eventsSubscription?.cancel();
    _projectsSubscription?.cancel();
    _evaluationsSubscription?.cancel();
    _dayNotesSubscription?.cancel();
    _seritsSubscription?.cancel();
    _topicsSubscription?.cancel();
    _topicPlansSubscription?.cancel();
    _keepNotesSubscription?.cancel();
    _quickNoteSubscription?.cancel();
    _filterPresetsSubscription?.cancel();
    _idealWeekMatrixSubscription?.cancel();
    _idealWeekKeywordsSubscription?.cancel();
    _weeklyHourLimitsSubscription?.cancel();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    _autoSync = prefs.getBool('autoSync') ?? true;
    _deletedTaskIds = prefs.getStringList('deletedTaskIds') ?? [];
    _deletedEventIds = prefs.getStringList('deletedEventIds') ?? [];
    _deletedDayNoteIds = prefs.getStringList('deletedDayNoteIds') ?? [];
    _deletedProjectIds = prefs.getStringList('deletedProjectIds') ?? [];

    final eventsJson = prefs.getStringList('events') ?? [];
    _events = [];
    for (final e in eventsJson) {
      try {
        _events.add(Event.fromJson(json.decode(e)));
      } catch (err) {
        debugPrint('Error loading event: $err');
      }
    }

    final tasksJson = prefs.getStringList('tasks') ?? [];
    _tasks = [];
    for (final t in tasksJson) {
      try {
        _tasks.add(TaskItem.fromJson(json.decode(t)));
      } catch (err) {
        debugPrint('Error loading task: $err');
      }
    }

    final projectsJson = prefs.getStringList('projects') ?? [];
    _projects = [];
    for (final p in projectsJson) {
      try {
        _projects.add(Project.fromJson(json.decode(p)));
      } catch (err) {
        debugPrint('Error loading project: $err');
      }
    }

    final evaluationsJson = prefs.getStringList('evaluations') ?? [];
    _evaluations = [];
    for (final ev in evaluationsJson) {
      try {
        _evaluations.add(ProjectEvaluation.fromJson(json.decode(ev)));
      } catch (err) {
        debugPrint('Error loading evaluation: $err');
      }
    }
    // Snapshot koruması: Geçmiş değerlendirmelerde adımların kopyasını (snapshot) garantiye alıyoruz
    bool evalsNeedsSave = false;
    for (int i = 0; i < _evaluations.length; i++) {
      final ev = _evaluations[i];
      if (ev.checkStepsSnapshot == null) {
        final proj = _projects.where((p) => p.id == ev.projectId).firstOrNull;
        if (proj != null && (proj.checkSteps.isNotEmpty || ev.checkedSteps.isNotEmpty)) {
          _evaluations[i] = ev.copyWith(
            checkStepsSnapshot: ev.getEffectiveSteps(proj.checkSteps),
          );
          evalsNeedsSave = true;
        }
      }
    }
    if (evalsNeedsSave) {
      _saveEvaluations();
    }

    final dayNotesJson = prefs.getStringList('dayNotes') ?? [];
    _dayNotes = [];
    for (final n in dayNotesJson) {
      try {
        _dayNotes.add(DayNote.fromJson(json.decode(n)));
      } catch (err) {
        debugPrint('Error loading day note: $err');
      }
    }

    final keepNotesJson = prefs.getStringList('keepNotes') ?? [];
    _notesSortMode = prefs.getString('notesSortMode') ?? 'updated_desc';
    _notes = [];
    for (final n in keepNotesJson) {
      try {
        _notes.add(Note.fromJson(json.decode(n)));
      } catch (err) {
        debugPrint('Error loading note: $err');
      }
    }

    _quickNote = prefs.getString('quickNote') ?? '';
    _customTaskOrder = prefs.getStringList('customTaskOrder') ?? [];
    _firstDayOfWeek = prefs.getInt('firstDayOfWeek') ?? 1;
    final savedProjects = prefs.getStringList('selectedProjectIds');
    if (savedProjects != null) {
      _selectedProjectIds = savedProjects;
      _selectedProjectIdsNeedsInit = false;
    } else {
      _selectedProjectIds = ['no_project', ..._projects.map((p) => p.id)];
      _selectedProjectIdsNeedsInit = true;
    }
    _showHiddenEvents = prefs.getBool('showHiddenEvents') ?? false;
    _fontSizeMultiplier = prefs.getDouble('fontSizeMultiplier') ?? 1.0;
    _isDarkMode = prefs.getBool('isDarkMode') ?? false;
    _initSelectedProjectIdsIfNeeded();

    final eventExpandedJson = prefs.getString('eventTagsExpandedState');
    if (eventExpandedJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(eventExpandedJson);
        decoded.forEach((key, value) {
          _eventTagsExpandedState[key] = value as bool;
        });
      } catch (e) {
        debugPrint('Error loading event expanded states: $e');
      }
    }

    final taskExpandedJson = prefs.getString('taskTagsExpandedState');
    if (taskExpandedJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(taskExpandedJson);
        decoded.forEach((key, value) {
          _taskTagsExpandedState[key] = value as bool;
        });
      } catch (e) {
        debugPrint('Error loading task expanded states: $e');
      }
    }

    // ---- Yeni etkinlik kategorileri ----
    final savedEventTags = prefs.getStringList('eventTags');
    final savedEventSubTagsJson = prefs.getString('eventSubTags');

    // ---- Yeni görev kategorileri ----
    final savedTaskTags = prefs.getStringList('taskTags');
    final savedTaskSubTagsJson = prefs.getString('taskSubTags');

    // ---- MIGRATION: eski 'availableTags' var mı? ----
    final legacyTags = prefs.getStringList('availableTags');
    final legacySubTagsJson = prefs.getString('categorySubTags');
    Map<String, List<String>> legacySubTagsMap = {};
    if (legacySubTagsJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(legacySubTagsJson);
        legacySubTagsMap = decoded.map(
          (key, value) => MapEntry(key, List<String>.from(value)),
        );
      } catch (e) {
        debugPrint('Error loading legacy tags: $e');
      }
    }

    // Etkinlik kategorileri yükleme
    if (savedEventTags != null) {
      _eventTags = savedEventTags;
      _selectedEventTags = List<String>.from(savedEventTags);
    } else if (legacyTags != null) {
      // Migration: eski listeyi kopyala
      _eventTags = List<String>.from(legacyTags);
      _selectedEventTags = List<String>.from(legacyTags);
    }
    if (savedEventSubTagsJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(savedEventSubTagsJson);
        _eventSubTags = decoded.map(
          (key, value) => MapEntry(key, List<String>.from(value)),
        );
      } catch (e) {
        debugPrint('Error loading eventSubTags: $e');
      }
    } else if (legacySubTagsMap.isNotEmpty) {
      _eventSubTags = Map<String, List<String>>.from(legacySubTagsMap);
    }
    // Alt etiketleri seçili yap
    _selectedEventSubTags.clear();
    _eventSubTags.forEach((tag, list) {
      for (var sub in list) {
        _selectedEventSubTags.add('$tag:$sub');
      }
    });

    // Görev kategorileri yükleme
    if (savedTaskTags != null) {
      _taskTags = savedTaskTags;
      _selectedTaskTags = List<String>.from(savedTaskTags);
    } else if (legacyTags != null) {
      // Migration: eski listeyi kopyala; ayrıca görevlerde kullanılan tag'ları ekle
      _taskTags = List<String>.from(legacyTags);
      // Görevlerdeki benzersiz tag'ları da ekle
      for (var task in _tasks) {
        if (task.tag.isNotEmpty && !_taskTags.contains(task.tag)) {
          _taskTags.add(task.tag);
        }
      }
      _selectedTaskTags = List<String>.from(_taskTags);
    }
    if (savedTaskSubTagsJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(savedTaskSubTagsJson);
        _taskSubTags = decoded.map(
          (key, value) => MapEntry(key, List<String>.from(value)),
        );
      } catch (e) {
        debugPrint('Error loading taskSubTags: $e');
      }
    } else if (legacySubTagsMap.isNotEmpty) {
      _taskSubTags = Map<String, List<String>>.from(legacySubTagsMap);
    }
    // Alt etiketleri seçili yap
    _selectedTaskSubTags.clear();
    _taskSubTags.forEach((tag, list) {
      for (var sub in list) {
        _selectedTaskSubTags.add('$tag:$sub');
      }
    });

    // Migration tamamlandıysa eski anahtarları temizle
    if (legacyTags != null) {
      await prefs.remove('availableTags');
      await prefs.remove('categorySubTags');
      debugPrint('Category migration completed: legacy keys removed.');
    }

    // Kategori renk haritalarını yükle
    await _loadTagColors(prefs);
    _syncTaskTagsAndSubTags();

    final paintedJson = prefs.getString('paintedDays');
    if (paintedJson != null) {
      try {
        final Map<String, dynamic> decoded = json.decode(paintedJson);
        _paintedDays = decoded.map(
          (key, value) => MapEntry(key, value.toString()),
        );
      } catch (e) {
        debugPrint('Error loading painted days: $e');
      }
    }

    final seritsJson =
        prefs.getStringList('serits') ?? prefs.getStringList('macros') ?? [];
    _serits = [];
    for (final m in seritsJson) {
      try {
        _serits.add(Serit.fromJson(json.decode(m)));
      } catch (err) {
        debugPrint('Error loading serit: $err');
      }
    }

    final topicsJson = prefs.getStringList('topics') ?? [];
    _topics = [];
    for (final t in topicsJson) {
      try {
        _topics.add(Topic.fromJson(json.decode(t)));
      } catch (err) {
        debugPrint('Error loading topic: $err');
      }
    }

    final plansJson = prefs.getStringList('topicPlans') ?? [];
    _topicPlans = [];
    for (final p in plansJson) {
      try {
        _topicPlans.add(TopicPlan.fromJson(json.decode(p)));
      } catch (err) {
        debugPrint('Error loading topicPlan: $err');
      }
    }

    final presetsJson = prefs.getStringList('savedFilterPresets') ?? [];
    _savedFilterPresets = [];
    for (final p in presetsJson) {
      try {
        _savedFilterPresets.add(SavedFilterPreset.fromJson(json.decode(p)));
      } catch (err) {
        debugPrint('Error loading filter preset: $err');
      }
    }

    // Haftalık-2 (Hafta Bazlı Matris & Anahtar Kelimeler)
    _weekly2HideEmptyHours = prefs.getBool('weekly2_hide_empty_hours') ?? false;
    final matrixJsonStr = prefs.getString('ideal_week_matrix');
    if (matrixJsonStr != null && matrixJsonStr.isNotEmpty) {
      try {
        final Map<String, dynamic> decoded = json.decode(matrixJsonStr);
        _idealWeekMatrix = decoded.map(
          (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
        );
        if (_cleanUpAndMigrateUnprefixedWeekMatrixKeys()) {
          _saveIdealWeekMatrixLocal();
          _syncIdealWeekMatrixRemote();
        }
      } catch (e) {
        debugPrint('Error loading ideal_week_matrix: $e');
      }
    }

    final keywordsJsonStr = prefs.getString('ideal_week_keywords');
    if (keywordsJsonStr != null && keywordsJsonStr.isNotEmpty) {
      try {
        final List<dynamic> decodedList = json.decode(keywordsJsonStr);
        _weeklyKeywordRules = decodedList
            .map((k) => WeeklyKeywordRule.fromJson(Map<String, dynamic>.from(k as Map)))
            .toList();
      } catch (e) {
        debugPrint('Error loading ideal_week_keywords: $e');
      }
    }

    final limitsJsonStr = prefs.getString('weekly_hour_limits');
    if (limitsJsonStr != null && limitsJsonStr.isNotEmpty) {
      try {
        final List<dynamic> decodedList = json.decode(limitsJsonStr);
        _weeklyHourLimits = decodedList
            .map((l) => WeeklyHourLimit.fromJson(Map<String, dynamic>.from(l as Map)))
            .toList();
      } catch (e) {
        debugPrint('Error loading weekly_hour_limits: $e');
      }
    }

    _runWaitingPlansCatchUp();
    _cleanDuplicateTasks();
    _cleanDuplicateEvents();
    _ensureAllItemCategoriesExist();

    for (final t in _tasks) {
      NotificationService.scheduleTaskNotifications(t);
    }
    for (final e in _events) {
      NotificationService.scheduleEventNotifications(e);
    }

    notifyListeners();
  }

  void _cleanDuplicateTasks() {
    final Set<String> seenIds = {};
    final List<TaskItem> deduped = [];
    bool removedAny = false;

    for (var t in _tasks) {
      if (seenIds.contains(t.id)) {
        removedAny = true;
      } else {
        seenIds.add(t.id);
        deduped.add(t);
      }
    }

    if (removedAny) {
      _tasks = deduped;
      _saveTasks();
    }
  }

  void _syncTaskTagsAndSubTags() {
    bool changed = false;
    for (var task in _tasks) {
      if (task.tag.isNotEmpty) {
        if (!_taskTags.contains(task.tag)) {
          _taskTags.add(task.tag);
          changed = true;
        }
        if (task.subTag != null && task.subTag!.trim().isNotEmpty) {
          final subList = _taskSubTags.putIfAbsent(task.tag, () => []);
          if (!subList.contains(task.subTag)) {
            subList.add(task.subTag!);
            changed = true;
          }
        }
      }
    }

    // Ensure all subTags in the map are selected in memory
    _taskSubTags.forEach((tag, list) {
      for (var sub in list) {
        final key = '$tag:$sub';
        if (!_selectedTaskSubTags.contains(key)) {
          _selectedTaskSubTags.add(key);
        }
      }
    });

    if (changed) {
      _saveTaskTagsAndSubTagsToPrefs();
    }
  }

  Future<void> _saveTaskTagsAndSubTagsToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('taskTags', _taskTags);
    await prefs.setString('taskSubTags', json.encode(_taskSubTags));
  }

  void _ensureAllItemCategoriesExist() {
    bool changed = false;
    for (final e in _events) {
      if (e.tag.isNotEmpty && !_eventTags.contains(e.tag)) {
        _eventTags.add(e.tag);
        if (!_selectedEventTags.contains(e.tag)) {
          _selectedEventTags.add(e.tag);
        }
        _eventSubTags[e.tag] = [];
        changed = true;
      }
      if (e.tag.isNotEmpty && !_selectedEventTags.contains(e.tag)) {
        _selectedEventTags.add(e.tag);
        changed = true;
      }
      if (e.subTag != null && e.subTag!.isNotEmpty) {
        final allowed = _eventSubTags[e.tag] ?? [];
        if (!allowed.contains(e.subTag!)) {
          allowed.add(e.subTag!);
          _eventSubTags[e.tag] = allowed;
          changed = true;
        }
        final key = '${e.tag}:${e.subTag}';
        if (!_selectedEventSubTags.contains(key)) {
          _selectedEventSubTags.add(key);
          changed = true;
        }
      }
    }

    for (final t in _tasks) {
      if (t.tag.isNotEmpty && !_taskTags.contains(t.tag)) {
        _taskTags.add(t.tag);
        if (!_selectedTaskTags.contains(t.tag)) {
          _selectedTaskTags.add(t.tag);
        }
        _taskSubTags[t.tag] = [];
        changed = true;
      }
      if (t.tag.isNotEmpty && !_selectedTaskTags.contains(t.tag)) {
        _selectedTaskTags.add(t.tag);
        changed = true;
      }
      if (t.subTag != null && t.subTag!.isNotEmpty) {
        final allowed = _taskSubTags[t.tag] ?? [];
        if (!allowed.contains(t.subTag!)) {
          allowed.add(t.subTag!);
          _taskSubTags[t.tag] = allowed;
          changed = true;
        }
        final key = '${t.tag}:${t.subTag}';
        if (!_selectedTaskSubTags.contains(key)) {
          _selectedTaskSubTags.add(key);
          changed = true;
        }
      }
    }

    if (!_selectedProjectIds.contains('no_project') && _projects.isEmpty) {
      _selectedProjectIds.add('no_project');
      changed = true;
      _saveSelectedProjectIds();
    }

    if (changed) {
      _saveCategories();
    }
  }

  void _cleanDuplicateEvents() {
    // Yalnızca birebir aynı ID'ye sahip bellek içi kopyaları temizle.
    // Aynı gün / aynı saat / aynı başlık + etiketle kasıtlı oluşturulan
    // farklı ID'li etkinlikler asla silinmez.
    final Set<String> seenIds = {};
    final List<Event> deduped = [];
    bool removedAny = false;

    for (var e in _events) {
      if (seenIds.contains(e.id)) {
        removedAny = true;
      } else {
        seenIds.add(e.id);
        deduped.add(e);
      }
    }

    if (removedAny) {
      _events = deduped;
      _saveEvents();
    }
  }

  Future<void> _saveEvents() async {
    final prefs = await SharedPreferences.getInstance();
    final eventsJson = _events.map((e) => json.encode(e.toJson())).toList();
    await prefs.setStringList('events', eventsJson);
  }

  Future<void> _saveTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final tasksJson = _tasks.map((t) => json.encode(t.toJson())).toList();
    await prefs.setStringList('tasks', tasksJson);
  }

  Future<void> _saveProjects() async {
    final prefs = await SharedPreferences.getInstance();
    final projectsJson = _projects.map((p) => json.encode(p.toJson())).toList();
    await prefs.setStringList('projects', projectsJson);
  }

  Future<void> _saveEvaluations() async {
    final prefs = await SharedPreferences.getInstance();
    final evalsJson = _evaluations.map((e) => json.encode(e.toJson())).toList();
    await prefs.setStringList('evaluations', evalsJson);
  }

  Future<void> _saveDayNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final notesJson = _dayNotes.map((n) => json.encode(n.toJson())).toList();
    await prefs.setStringList('dayNotes', notesJson);
  }

  void addEvent(Event event) {
    _deletedEventIds.remove(event.id);
    _saveDeletedIds();
    _events.add(event);
    notifyListeners();
    _saveEvents();
    _firestoreSaveEvent(event);
    NotificationService.scheduleEventNotifications(event);
  }

  void updateEvent(Event event) {
    _deletedEventIds.remove(event.id);
    _saveDeletedIds();
    final index = _events.indexWhere((e) => e.id == event.id);
    if (index != -1) {
      final existing = _events[index];
      var incoming = event;
      // Bağlantı bilgisi taşımayan formlardan gelen güncellemelerde bağı koru
      if (incoming.parentEventId == null && existing.parentEventId != null) {
        incoming = incoming.copyWith(
          parentEventId: existing.parentEventId,
          followUpOffsetMinutes: existing.followUpOffsetMinutes,
          followUpReference: existing.followUpReference,
        );
      }
      if (incoming.untilEventId == null && existing.untilEventId != null) {
        incoming = incoming.copyWith(
          untilEventId: existing.untilEventId,
          untilOffsetMinutes: existing.untilOffsetMinutes,
          untilReference: existing.untilReference,
        );
      }
      incoming = _normalizeFollowUpLink(incoming, existing);
      _events[index] = incoming;
      final changed = _syncFollowUpsOf(incoming.id);
      notifyListeners();
      _saveEvents();
      _firestoreSaveEvent(incoming);
      NotificationService.scheduleEventNotifications(incoming);
      for (final c in changed) {
        _firestoreSaveEvent(c);
        NotificationService.scheduleEventNotifications(c);
      }
    }
  }

  // ── Takip Eden Kayıt (bağlı etkinlik) yardımcıları ─────────────────────────

  Event? getEventById(String id) {
    final i = _events.indexWhere((e) => e.id == id);
    return i == -1 ? null : _events[i];
  }

  List<Event> getFollowUpsOf(String parentId) =>
      _events.where((e) => e.parentEventId == parentId).toList();

  DateTime _followUpRefTime(Event parent, String reference) =>
      reference == 'start' ? parent.from : parent.to;

  /// Bağlı etkinliğin bağını doğrular; elle taşındıysa offset'i yeniden hesaplar.
  Event _normalizeFollowUpLink(Event incoming, Event? existing) {
    var result = incoming;
    final parentId = result.parentEventId;
    if (parentId != null) {
      final parent = getEventById(parentId);
      if (parent == null || parentId == result.id) {
        result = result.copyWith(clearParentEventId: true);
      } else if (existing != null && result.from != existing.from) {
        var ref = _followUpRefTime(parent, result.followUpReference);
        if (parent.recurrenceRule != null && parent.recurrenceRule!.isNotEmpty) {
          ref = DateTime(
            result.from.year,
            result.from.month,
            result.from.day,
            ref.hour,
            ref.minute,
            ref.second,
          );
        }
        result = result.copyWith(
          followUpOffsetMinutes: result.from.difference(ref).inMinutes,
        );
      }
    }

    final untilId = result.untilEventId;
    if (untilId != null) {
      final untilParent = getEventById(untilId);
      if (untilParent == null || untilId == result.id) {
        result = result.copyWith(clearUntilEventId: true);
      } else if (existing != null && result.to != existing.to) {
        var ref = _followUpRefTime(untilParent, result.untilReference);
        if (untilParent.recurrenceRule != null &&
            untilParent.recurrenceRule!.isNotEmpty) {
          ref = DateTime(
            result.from.year,
            result.from.month,
            result.from.day,
            ref.hour,
            ref.minute,
            ref.second,
          );
        }
        result = result.copyWith(
          untilOffsetMinutes: result.to.difference(ref).inMinutes,
        );
      }
    }
    return result;
  }

  /// Ana etkinliğe veya Until hedef etkinliğine bağlı tüm etkinlikleri (zincirleme) yeniden konumlandırır.
  /// Konumu değişen etkinlikleri döner (kaydetme/bildirim için).
  List<Event> _syncFollowUpsOf(String parentId, [Set<String>? visited]) {
    visited ??= <String>{};
    final changed = <Event>[];
    if (!visited.add(parentId)) return changed;
    final parent = getEventById(parentId);
    if (parent == null) return changed;

    for (int i = 0; i < _events.length; i++) {
      final child = _events[i];
      if (child.id == parentId) continue;
      final bool isStartLinked = child.parentEventId == parentId;
      final bool isUntilLinked = child.untilEventId == parentId;
      if (!isStartLinked && !isUntilLinked) continue;

      DateTime newFrom = child.from;
      DateTime newTo = child.to;
      final Duration oldDuration = child.to.difference(child.from);

      if (child.parentEventId != null) {
        final startParent = getEventById(child.parentEventId!);
        if (startParent != null) {
          var ref = _followUpRefTime(startParent, child.followUpReference);
          if (startParent.recurrenceRule != null &&
              startParent.recurrenceRule!.isNotEmpty) {
            ref = DateTime(
              child.from.year,
              child.from.month,
              child.from.day,
              ref.hour,
              ref.minute,
              ref.second,
            );
          }
          newFrom = ref.add(Duration(minutes: child.followUpOffsetMinutes));
        }
      }

      if (child.untilEventId != null) {
        final untilParent = getEventById(child.untilEventId!);
        if (untilParent != null) {
          var endRef = _followUpRefTime(untilParent, child.untilReference);
          if (untilParent.recurrenceRule != null &&
              untilParent.recurrenceRule!.isNotEmpty) {
            endRef = DateTime(
              newFrom.year,
              newFrom.month,
              newFrom.day,
              endRef.hour,
              endRef.minute,
              endRef.second,
            );
            if (endRef.isBefore(newFrom)) {
              endRef = endRef.add(const Duration(days: 1));
            }
          }
          newTo = endRef.add(Duration(minutes: child.untilOffsetMinutes));
          if (!newTo.isAfter(newFrom)) {
            newTo = newFrom.add(const Duration(minutes: 15));
          }
        } else {
          newTo = newFrom.add(oldDuration);
        }
      } else {
        newTo = newFrom.add(oldDuration);
      }

      if (newFrom != child.from || newTo != child.to) {
        final aligned = child.copyWith(from: newFrom, to: newTo);
        _events[i] = aligned;
        changed.add(aligned);
      }
      changed.addAll(_syncFollowUpsOf(child.id, visited));
    }
    return changed;
  }

  /// Ana etkinlik silindiğinde bağlı etkinlikleri serbest bırakır.
  void _releaseFollowUpsOf(String parentId) {
    for (int i = 0; i < _events.length; i++) {
      bool modified = false;
      if (_events[i].parentEventId == parentId) {
        _events[i] = _events[i].copyWith(clearParentEventId: true);
        modified = true;
      }
      if (_events[i].untilEventId == parentId) {
        _events[i] = _events[i].copyWith(clearUntilEventId: true);
        modified = true;
      }
      if (modified) {
        _firestoreSaveEvent(_events[i]);
      }
    }
  }

  /// Bir etkinliğin ana etkinlikle bağlantısını elle kaldırır.
  void unlinkFollowUp(String eventId) {
    final index = _events.indexWhere((e) => e.id == eventId);
    if (index == -1) return;
    _events[index] = _events[index].copyWith(clearParentEventId: true);
    notifyListeners();
    _saveEvents();
    _firestoreSaveEvent(_events[index]);
  }

  void deleteEvent(String id) {
    if (!_deletedEventIds.contains(id)) {
      _deletedEventIds.add(id);
      _saveDeletedIds();
    }
    _releaseFollowUpsOf(id);
    final index = _events.indexWhere((e) => e.id == id);
    if (index != -1) {
      final oldEvent = _events[index];
      NotificationService.cancelEventNotifications(oldEvent);
      _events.removeAt(index);
      notifyListeners();
      _saveEvents();
      _firestoreDeleteEvent(id);
    }
  }

  void toggleShowHiddenEvents() async {
    _showHiddenEvents = !_showHiddenEvents;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('showHiddenEvents', _showHiddenEvents);
  }

  void hideEvent(String id, bool hide) {
    final index = _events.indexWhere((e) => e.id == id);
    if (index != -1) {
      _events[index] = _events[index].copyWith(isHidden: hide);
      notifyListeners();
      _saveEvents();
      _firestoreSaveEvent(_events[index]);
    }
  }

  void hideTask(String id, bool hide) {
    if (id.startsWith('rollover_')) {
      id = id.substring(9);
    }
    final index = _tasks.indexWhere((t) => t.id == id);
    if (index != -1) {
      _tasks[index] = _tasks[index].copyWith(isHidden: hide);
      notifyListeners();
      _saveTasks();
      _firestoreSaveTask(_tasks[index]);
    }
  }

  void bulkHideEvents(List<String> ids, bool hide) {
    for (final id in ids) {
      if (id.contains('_')) {
        final parts = id.split('_');
        final parentId = parts[0];
        final timestampStr = parts[1];
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _events.indexWhere((e) => e.id == parentId);
          if (parentIndex != -1) {
            final parentEvent = _events[parentIndex];
            List<DateTime> exceptions = List.from(
              parentEvent.recurrenceExceptionDates ?? [],
            );
            exceptions.add(occDate);
            _events[parentIndex] = parentEvent.copyWith(
              recurrenceExceptionDates: exceptions,
            );
            _firestoreSaveEvent(_events[parentIndex]);

            DateTime originalStart = parentEvent.from;
            DateTime occurrenceStart = DateTime(
              occDate.year,
              occDate.month,
              occDate.day,
              originalStart.hour,
              originalStart.minute,
              originalStart.second,
            );
            DateTime originalEnd = parentEvent.to;
            Duration duration = originalEnd.difference(originalStart);
            DateTime occurrenceEnd = occurrenceStart.add(duration);

            final clone = parentEvent.copyWith(
              id: IdGenerator.generate(
                '${parentEvent.title}_istisna_tekrar',
                date: occurrenceStart,
              ),
              from: occurrenceStart,
              to: occurrenceEnd,
              clearRecurrenceRule: true,
              clearRecurrenceExceptionDates: true,
              isHidden: hide,
            );
            _events.add(clone);
            _firestoreSaveEvent(clone);
          }
        }
      } else {
        final index = _events.indexWhere((e) => e.id == id);
        if (index != -1) {
          _events[index] = _events[index].copyWith(isHidden: hide);
          _firestoreSaveEvent(_events[index]);
        }
      }
    }
    notifyListeners();
    _saveEvents();
  }

  void bulkDeleteEvents(List<String> ids) {
    for (final id in ids) {
      if (id.contains('_')) {
        final parts = id.split('_');
        final parentId = parts[0];
        final timestampStr = parts[1];
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _events.indexWhere((e) => e.id == parentId);
          if (parentIndex != -1) {
            final parentEvent = _events[parentIndex];
            List<DateTime> exceptions = List.from(
              parentEvent.recurrenceExceptionDates ?? [],
            );
            exceptions.add(occDate);
            _events[parentIndex] = parentEvent.copyWith(
              recurrenceExceptionDates: exceptions,
            );
            _firestoreSaveEvent(_events[parentIndex]);
            NotificationService.scheduleEventNotifications(
              _events[parentIndex],
            );
          }
        }
      } else {
        final index = _events.indexWhere((e) => e.id == id);
        if (index != -1) {
          NotificationService.cancelEventNotifications(_events[index]);
          _events.removeAt(index);
          _firestoreDeleteEvent(id);
          _releaseFollowUpsOf(id);
        }
      }
    }
    notifyListeners();
    _saveEvents();
  }

  void bulkEditEvents({
    required List<String> ids,
    String? title,
    String? description,
    String? tag,
    String? subTag,
    int? importance,
    String? projectId,
    int? colorValue,
    DateTime? newFrom,
    DateTime? newTo,
    bool? newIsAllDay,
    bool? newIsTrackingEnabled,
  }) {
    for (final id in ids) {
      if (id.contains('_')) {
        final parts = id.split('_');
        final parentId = parts[0];
        final timestampStr = parts[1];
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _events.indexWhere((e) => e.id == parentId);
          if (parentIndex != -1) {
            final parentEvent = _events[parentIndex];

            List<DateTime> exceptions = List.from(
              parentEvent.recurrenceExceptionDates ?? [],
            );
            exceptions.add(occDate);
            _events[parentIndex] = parentEvent.copyWith(
              recurrenceExceptionDates: exceptions,
            );
            _firestoreSaveEvent(_events[parentIndex]);

            DateTime originalStart = parentEvent.from;
            DateTime occurrenceStart = DateTime(
              occDate.year,
              occDate.month,
              occDate.day,
              originalStart.hour,
              originalStart.minute,
              originalStart.second,
            );
            DateTime originalEnd = parentEvent.to;
            Duration duration = originalEnd.difference(originalStart);
            DateTime occurrenceEnd = occurrenceStart.add(duration);

            final finalTitle = title ?? parentEvent.title;
            final finalDescription = description ?? parentEvent.description;
            final finalTag = tag ?? parentEvent.tag;

            String? finalSubTag = subTag;
            if (tag != null && subTag == null) {
              final allowedSubTags = _eventSubTags[finalTag] ?? [];
              if (parentEvent.subTag != null &&
                  allowedSubTags.contains(parentEvent.subTag)) {
                finalSubTag = parentEvent.subTag;
              } else {
                finalSubTag = null;
              }
            } else if (subTag == null) {
              finalSubTag = parentEvent.subTag;
            }

            final finalImportance = importance ?? parentEvent.importance;
            final finalProjectId = projectId == 'clear_project'
                ? null
                : (projectId ?? parentEvent.projectId);
            final finalColorValue = colorValue ?? parentEvent.colorValue;

            DateTime cloneFrom = newFrom ?? occurrenceStart;
            DateTime cloneTo = newTo ?? occurrenceEnd;
            bool cloneIsAllDay = newIsAllDay ?? parentEvent.isAllDay;
            bool cloneIsTrackingEnabled =
                newIsTrackingEnabled ?? parentEvent.isTrackingEnabled;

            final clone = Event(
              id: IdGenerator.generate(
                '${finalTitle}_istisna_tekrar',
                date: cloneFrom,
              ),
              title: finalTitle,
              description: finalDescription,
              from: cloneFrom,
              to: cloneTo,
              isAllDay: cloneIsAllDay,
              colorValue: finalColorValue,
              tag: finalTag,
              subTag: finalSubTag,
              importance: finalImportance,
              reminderTime: parentEvent.reminderTime,
              recurrenceRule: null,
              recurrenceExceptionDates: null,
              projectId: finalProjectId,
              isTrackingEnabled: cloneIsTrackingEnabled,
            );
            _events.add(clone);
            _firestoreSaveEvent(clone);
            NotificationService.scheduleEventNotifications(clone);
            NotificationService.scheduleEventNotifications(
              _events[parentIndex],
            );
          }
        }
      } else {
        final index = _events.indexWhere((e) => e.id == id);
        if (index != -1) {
          final existing = _events[index];
          String finalTag = tag ?? existing.tag;
          String? finalSubTag = subTag;
          if (tag != null && subTag == null) {
            final allowedSubTags = _eventSubTags[finalTag] ?? [];
            if (existing.subTag != null &&
                allowedSubTags.contains(existing.subTag)) {
              finalSubTag = existing.subTag;
            } else {
              finalSubTag = null;
            }
          } else if (subTag == null) {
            finalSubTag = existing.subTag;
          }

          _events[index] = existing.copyWith(
            title: title ?? existing.title,
            description: description ?? existing.description,
            tag: finalTag,
            subTag: finalSubTag,
            importance: importance ?? existing.importance,
            projectId: projectId == 'clear_project'
                ? null
                : (projectId ?? existing.projectId),
            colorValue: colorValue ?? existing.colorValue,
            from: newFrom ?? existing.from,
            to: newTo ?? existing.to,
            isAllDay: newIsAllDay ?? existing.isAllDay,
            isTrackingEnabled:
                newIsTrackingEnabled ?? existing.isTrackingEnabled,
          );
          _events[index] = _normalizeFollowUpLink(_events[index], existing);
          _firestoreSaveEvent(_events[index]);
          NotificationService.scheduleEventNotifications(_events[index]);
          for (final c in _syncFollowUpsOf(id)) {
            _firestoreSaveEvent(c);
            NotificationService.scheduleEventNotifications(c);
          }
        }
      }
    }
    notifyListeners();
    _saveEvents();
  }

  List<TaskItem> get expandedTasks {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime endLimit = today.add(const Duration(days: 365));

    final List<TaskItem> result = [];

    for (var t in filteredTasks) {
      if (t.recurrenceRule == null ||
          t.recurrenceRule!.isEmpty ||
          t.from == null) {
        result.add(t);
        continue;
      }

      if (t.isCompleted) {
        result.add(t);
        continue;
      }
      try {
        final List<DateTime> occurrences = RecurrenceHelper.getOccurrences(
          rrule: t.recurrenceRule!,
          startDate: t.from!,
          specificStartDate: t.from!,
          specificEndDate: t.from!.isUtc
              ? endLimit.toUtc()
              : endLimit.toLocal(),
        );

        final List<DateTime> filteredOccurrences = [];
        for (var occ in occurrences) {
          bool isException =
              t.recurrenceExceptionDates?.any(
                (ex) =>
                    ex.year == occ.year &&
                    ex.month == occ.month &&
                    ex.day == occ.day,
              ) ??
              false;
          if (!isException) {
            filteredOccurrences.add(occ);
          }
        }

        final List<DateTime> pastOccs = [];
        final List<DateTime> futureOccs = [];

        for (var occ in filteredOccurrences) {
          if (occ.isBefore(now)) {
            pastOccs.add(occ);
          } else {
            futureOccs.add(occ);
          }
        }

        // Add ONLY the single oldest past occurrence if there are uncompleted past occurrences.
        // Otherwise, add ONLY the single next future occurrence.
        if (pastOccs.isNotEmpty) {
          pastOccs.sort();
          final oldestOcc = pastOccs.first;
          final duration = t.to != null
              ? t.to!.difference(t.from!)
              : const Duration(hours: 1);
          final occEnd = oldestOcc.add(duration);

          result.add(
            t.copyWith(
              id: 'occ_${t.id}_${oldestOcc.millisecondsSinceEpoch}',
              from: oldestOcc,
              to: occEnd,
              parentTaskId: t.id,
              clearRecurrenceRule: true,
              clearRecurrenceExceptionDates: true,
            ),
          );
        } else if (futureOccs.isNotEmpty) {
          futureOccs.sort();
          final nextOcc = futureOccs.first;
          final duration = t.to != null
              ? t.to!.difference(t.from!)
              : const Duration(hours: 1);
          final occEnd = nextOcc.add(duration);

          result.add(
            t.copyWith(
              id: 'occ_${t.id}_${nextOcc.millisecondsSinceEpoch}',
              from: nextOcc,
              to: occEnd,
              parentTaskId: t.id,
              recurrenceRuleForDisplay: t.recurrenceRule,
              clearRecurrenceRule: true,
              clearRecurrenceExceptionDates: true,
            ),
          );
        }
      } catch (e) {
        debugPrint('Error expanding recurrence rule: $e');
        result.add(t);
      }
    }

    result.sort((a, b) {
      if (a.from == null && b.from == null) return 0;
      if (a.from == null) return -1; // Null (tarihsiz) görevler en üste
      if (b.from == null) return 1;
      return a.from!.compareTo(b.from!);
    });

    return result;
  }

  List<TaskItem> get allExpandedTasks {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime endLimit = today.add(const Duration(days: 365));

    final List<TaskItem> result = [];

    final unfilteredTasks = _tasks.where((t) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          t.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          t.details.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesImportance = _selectedImportances.contains(t.importance);
      final projectKey = t.projectId ?? 'no_project';
      final matchesProject = _selectedProjectIds.contains(projectKey);
      final matchesHidden = _showHiddenEvents || !t.isHidden;
      return matchesSearch &&
          matchesImportance &&
          matchesProject &&
          matchesHidden;
    }).toList();

    for (var t in unfilteredTasks) {
      if (t.recurrenceRule == null ||
          t.recurrenceRule!.isEmpty ||
          t.from == null) {
        result.add(t);
        continue;
      }

      if (t.isCompleted) {
        result.add(t);
        continue;
      }
      try {
        final List<DateTime> occurrences = RecurrenceHelper.getOccurrences(
          rrule: t.recurrenceRule!,
          startDate: t.from!,
          specificStartDate: t.from!,
          specificEndDate: t.from!.isUtc
              ? endLimit.toUtc()
              : endLimit.toLocal(),
        );

        final List<DateTime> filteredOccurrences = [];
        for (var occ in occurrences) {
          bool isException =
              t.recurrenceExceptionDates?.any(
                (ex) =>
                    ex.year == occ.year &&
                    ex.month == occ.month &&
                    ex.day == occ.day,
              ) ??
              false;
          if (!isException) {
            filteredOccurrences.add(occ);
          }
        }

        final List<DateTime> pastOccs = [];
        final List<DateTime> futureOccs = [];

        for (var occ in filteredOccurrences) {
          if (occ.isBefore(now)) {
            pastOccs.add(occ);
          } else {
            futureOccs.add(occ);
          }
        }

        // Add ONLY the single oldest past occurrence if there are uncompleted past occurrences.
        // Otherwise, add ONLY the single next future occurrence.
        if (pastOccs.isNotEmpty) {
          pastOccs.sort();
          final oldestOcc = pastOccs.first;
          final duration = t.to != null
              ? t.to!.difference(t.from!)
              : const Duration(hours: 1);
          final occEnd = oldestOcc.add(duration);

          result.add(
            t.copyWith(
              id: 'occ_${t.id}_${oldestOcc.millisecondsSinceEpoch}',
              from: oldestOcc,
              to: occEnd,
              parentTaskId: t.id,
              clearRecurrenceRule: true,
              clearRecurrenceExceptionDates: true,
            ),
          );
        } else if (futureOccs.isNotEmpty) {
          futureOccs.sort();
          final nextOcc = futureOccs.first;
          final duration = t.to != null
              ? t.to!.difference(t.from!)
              : const Duration(hours: 1);
          final occEnd = nextOcc.add(duration);

          result.add(
            t.copyWith(
              id: 'occ_${t.id}_${nextOcc.millisecondsSinceEpoch}',
              from: nextOcc,
              to: occEnd,
              parentTaskId: t.id,
              recurrenceRuleForDisplay: t.recurrenceRule,
              clearRecurrenceRule: true,
              clearRecurrenceExceptionDates: true,
            ),
          );
        }
      } catch (e) {
        debugPrint('Error expanding recurrence rule: $e');
        result.add(t);
      }
    }

    result.sort((a, b) {
      if (a.from == null && b.from == null) return 0;
      if (a.from == null) return -1; // Null (tarihsiz) görevler en üste
      if (b.from == null) return 1;
      return a.from!.compareTo(b.from!);
    });

    return result;
  }

  void addTask(TaskItem task) {
    _deletedTaskIds.remove(task.id);
    _saveDeletedIds();
    _tasks.add(task);
    _syncTaskTagsAndSubTags();
    NotificationService.scheduleTaskNotifications(task);
    notifyListeners();
    _saveTasks();
    _firestoreSaveTask(task);
  }

  void updateTask(TaskItem task) {
    _deletedTaskIds.remove(task.id);
    _saveDeletedIds();
    final index = _tasks.indexWhere((t) => t.id == task.id);
    if (index != -1) {
      _tasks[index] = task;
      _syncTaskTagsAndSubTags();
      NotificationService.scheduleTaskNotifications(task);
      notifyListeners();
      _saveTasks();
      _firestoreSaveTask(task);
    }
  }

  String? toggleTaskCompletion(String id) {
    if (id.startsWith('rollover_')) {
      id = id.substring(9);
    }
    if (id.startsWith('occ_')) {
      final lastUnderscore = id.lastIndexOf('_');
      if (lastUnderscore > 4) {
        final parentId = id.substring(4, lastUnderscore);
        final timestampStr = id.substring(lastUnderscore + 1);
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _tasks.indexWhere((t) => t.id == parentId);
          if (parentIndex != -1) {
            final parentTask = _tasks[parentIndex];
            final exceptions = List<DateTime>.from(
              parentTask.recurrenceExceptionDates ?? [],
            );
            final normOcc = occDate.toLocal();
            final bool alreadyException = exceptions.any((ex) {
              final e = ex.toLocal();
              return e.year == normOcc.year &&
                     e.month == normOcc.month &&
                     e.day == normOcc.day &&
                     e.hour == normOcc.hour &&
                     e.minute == normOcc.minute;
            });
            if (!alreadyException) {
              exceptions.add(normOcc);
            }
            _tasks[parentIndex] = parentTask.copyWith(
              recurrenceExceptionDates: exceptions,
            );

            final uuid = const Uuid();
            final duration = parentTask.to != null
                ? parentTask.to!.difference(parentTask.from!)
                : const Duration(hours: 1);
            final occEnd = occDate.add(duration);

            final completedClone = TaskItem(
              id: uuid.v4(),
              title: parentTask.title,
              details: parentTask.details,
              isCompleted: true,
              from: occDate,
              to: occEnd,
              isAllDay: parentTask.isAllDay,
              colorValue: parentTask.colorValue,
              tag: parentTask.tag,
              subTag: parentTask.subTag,
              importance: parentTask.importance,
              projectId: parentTask.projectId,
              projectTag: parentTask.projectTag,
              recurrenceRule: null,
              recurrenceExceptionDates: null,
              seriesId: parentTask.seriesId,
              completedDate: DateTime.now(),
            );
            _tasks.add(completedClone);
            notifyListeners();
            _saveTasks();
            _firestoreSaveTask(
              parentTask.copyWith(recurrenceExceptionDates: exceptions),
            );
            _firestoreSaveTask(completedClone);
            return completedClone.id;
          }
        }
      }
    }

    final index = _tasks.indexWhere((t) => t.id == id);
    if (index != -1) {
      final newCompleted = !_tasks[index].isCompleted;
      _tasks[index] = _tasks[index].copyWith(
        isCompleted: newCompleted,
        isInProgress: newCompleted ? false : _tasks[index].isInProgress,
        completedDate: newCompleted ? DateTime.now() : null,
        clearCompletedDate: !newCompleted,
      );
      if (_tasks[index].isCompleted) {
        NotificationService.cancelTaskNotifications(_tasks[index]);
      } else {
        NotificationService.scheduleTaskNotifications(_tasks[index]);
      }
      notifyListeners();
      _saveTasks();
      _firestoreSaveTask(_tasks[index]);
      return _tasks[index].id;
    }
    return null;
  }

  void _initSelectedProjectIdsIfNeeded() {
    final allProjectKeys = ['no_project', ..._projects.map((p) => p.id)];
    if (_selectedProjectIdsNeedsInit) {
      _selectedProjectIds = List.from(allProjectKeys);
      _selectedProjectIdsNeedsInit = false;
      _saveSelectedProjectIds();
    } else {
      // Yeni eklenen projeler varsa onları da seçili listesine dahil et
      bool changed = false;
      for (final key in allProjectKeys) {
        if (!_selectedProjectIds.contains(key)) {
          _selectedProjectIds.add(key);
          changed = true;
        }
      }
      if (changed) {
        _saveSelectedProjectIds();
      }
    }
  }

  void toggleTaskInProgress(String id) {
    if (id.startsWith('rollover_')) {
      id = id.substring(9);
    }
    if (id.startsWith('occ_')) {
      final lastUnderscore = id.lastIndexOf('_');
      if (lastUnderscore > 4) {
        final parentId = id.substring(4, lastUnderscore);
        final timestampStr = id.substring(lastUnderscore + 1);
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _tasks.indexWhere((t) => t.id == parentId);
          if (parentIndex != -1) {
            final parentTask = _tasks[parentIndex];
            final exceptions = List<DateTime>.from(
              parentTask.recurrenceExceptionDates ?? [],
            );
            exceptions.add(occDate);
            _tasks[parentIndex] = parentTask.copyWith(
              recurrenceExceptionDates: exceptions,
            );

            final uuid = const Uuid();
            final duration = parentTask.to != null
                ? parentTask.to!.difference(parentTask.from!)
                : const Duration(hours: 1);
            final occEnd = occDate.add(duration);

            final clone = TaskItem(
              id: uuid.v4(),
              title: parentTask.title,
              details: parentTask.details,
              isCompleted: false,
              isInProgress: true,
              from: occDate,
              to: occEnd,
              isAllDay: parentTask.isAllDay,
              colorValue: parentTask.colorValue,
              tag: parentTask.tag,
              importance: parentTask.importance,
              projectId: parentTask.projectId,
              recurrenceRule: null,
              recurrenceExceptionDates: null,
              seriesId: parentTask.seriesId,
            );
            _tasks.add(clone);
            notifyListeners();
            _saveTasks();
            _firestoreSaveTask(
              parentTask.copyWith(recurrenceExceptionDates: exceptions),
            );
            _firestoreSaveTask(clone);
            return;
          }
        }
      }
    }

    final index = _tasks.indexWhere((t) => t.id == id);
    if (index != -1) {
      final t = _tasks[index];
      _tasks[index] = t.copyWith(
        isInProgress: !t.isInProgress,
        isCompleted: false,
      );
      notifyListeners();
      _saveTasks();
      _firestoreSaveTask(_tasks[index]);
    }
  }

  void deleteTask(String id, {bool forceDeleteParent = false}) {
    final taskIndex = _tasks.indexWhere((t) => t.id == id);
    if (taskIndex != -1) {
      NotificationService.cancelTaskNotifications(_tasks[taskIndex]);
    }
    if (id.startsWith('rollover_')) {
      id = id.substring(9);
    }
    // Only intercept occ_ IDs when NOT force-deleting the parent
    if (!forceDeleteParent && id.startsWith('occ_')) {
      final lastUnderscore = id.lastIndexOf('_');
      if (lastUnderscore > 4) {
        final parentId = id.substring(4, lastUnderscore);
        final timestampStr = id.substring(lastUnderscore + 1);
        final timestamp = int.tryParse(timestampStr);
        if (timestamp != null) {
          final occDate = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final parentIndex = _tasks.indexWhere((t) => t.id == parentId);
          if (parentIndex != -1) {
            final parentTask = _tasks[parentIndex];
            final exceptions = List<DateTime>.from(
              parentTask.recurrenceExceptionDates ?? [],
            );
            exceptions.add(occDate);
            _tasks[parentIndex] = parentTask.copyWith(
              recurrenceExceptionDates: exceptions,
            );
            notifyListeners();
            _saveTasks();
            _firestoreSaveTask(_tasks[parentIndex]);
            return;
          }
        }
      }
    }

    // Also remove any completed occurrence clones linked to this parent
    final cloneIds = _tasks
        .where((t) => t.parentTaskId == id && t.recurrenceRule == null)
        .map((t) => t.id)
        .toList();
    for (final cloneId in cloneIds) {
      if (!_deletedTaskIds.contains(cloneId)) {
        _deletedTaskIds.add(cloneId);
      }
      _tasks.removeWhere((t) => t.id == cloneId);
      _firestoreDeleteTask(cloneId);
    }

    if (!_deletedTaskIds.contains(id)) {
      _deletedTaskIds.add(id);
      _saveDeletedIds();
    }
    _tasks.removeWhere((t) => t.id == id);
    notifyListeners();
    _saveTasks();
    _firestoreDeleteTask(id);
  }

  void deleteCompletedTasksInSeries(String? seriesId) {
    if (seriesId == null || seriesId.isEmpty) return;
    final toRemove = _tasks
        .where((t) => t.seriesId == seriesId && t.isCompleted)
        .toList();
    for (final t in toRemove) {
      _tasks.remove(t);
      if (!_deletedTaskIds.contains(t.id)) {
        _deletedTaskIds.add(t.id);
      }
      _firestoreDeleteTask(t.id);
    }
    _saveDeletedIds();
    _saveTasks();
    notifyListeners();
  }

  void deleteTaskSeries(String? seriesId) {
    if (seriesId == null || seriesId.isEmpty) return;
    final toRemove = _tasks.where((t) => t.seriesId == seriesId).toList();
    for (final t in toRemove) {
      _tasks.remove(t);
      if (!_deletedTaskIds.contains(t.id)) {
        _deletedTaskIds.add(t.id);
      }
      _firestoreDeleteTask(t.id);
    }
    _saveDeletedIds();
    _saveTasks();
    notifyListeners();
  }

  void deleteEventSeries(String? seriesId) {
    if (seriesId == null || seriesId.isEmpty) return;
    final toRemove = _events.where((e) => e.seriesId == seriesId).toList();
    for (final e in toRemove) {
      _events.remove(e);
      if (!_deletedEventIds.contains(e.id)) {
        _deletedEventIds.add(e.id);
      }
      _firestoreDeleteEvent(e.id);
      _releaseFollowUpsOf(e.id);
    }
    _saveDeletedIds();
    _saveEvents();
    notifyListeners();
  }

  void addProject(Project project) {
    _projects.add(project);
    if (!_selectedProjectIds.contains(project.id)) {
      _selectedProjectIds.add(project.id);
      _saveSelectedProjectIds();
    }
    notifyListeners();
    _saveProjects();
    _firestoreSaveProject(project);
  }

  void updateProject(Project project) {
    final index = _projects.indexWhere((p) => p.id == project.id);
    if (index != -1) {
      _projects[index] = project;
      notifyListeners();
      _saveProjects();
      _firestoreSaveProject(project);
    }
  }

  void deleteProject(String id) {
    final projectIndex = _projects.indexWhere((p) => p.id == id);
    if (projectIndex != -1) {
      final project = _projects[projectIndex];
      final deletedMarker = 'deleted:${project.title}';

      // Update all events with this projectId to deletedMarker
      for (int i = 0; i < _events.length; i++) {
        if (_events[i].projectId == id) {
          _events[i] = _events[i].copyWith(projectId: deletedMarker);
          _firestoreSaveEvent(_events[i]);
        }
      }

      // Update all tasks with this projectId to deletedMarker
      for (int i = 0; i < _tasks.length; i++) {
        if (_tasks[i].projectId == id) {
          _tasks[i] = _tasks[i].copyWith(projectId: deletedMarker);
          _firestoreSaveTask(_tasks[i]);
        }
      }

      _projects.removeAt(projectIndex);
      _selectedProjectIds.remove(id);
      _saveSelectedProjectIds();
      _evaluations.removeWhere((e) => e.projectId == id);

      if (!_deletedProjectIds.contains(id)) {
        _deletedProjectIds.add(id);
        _saveDeletedIds();
      }

      notifyListeners();
      _saveEvents();
      _saveTasks();
      _saveProjects();
      _saveEvaluations();
      _firestoreDeleteProject(id);
    }
  }

  void toggleProjectArchive(String id) {
    final index = _projects.indexWhere((p) => p.id == id);
    if (index != -1) {
      _projects[index] = _projects[index].copyWith(
        isArchived: !_projects[index].isArchived,
      );
      notifyListeners();
      _saveProjects();
      _firestoreSaveProject(_projects[index]);
    }
  }

  void toggleProjectSelection(String projectId) {
    if (_selectedProjectIds.contains(projectId)) {
      _selectedProjectIds.remove(projectId);
    } else {
      _selectedProjectIds.add(projectId);
    }
    notifyListeners();
    _saveSelectedProjectIds();
  }

  void selectAllProjects() {
    _selectedProjectIds = ['no_project', ..._projects.map((p) => p.id)];
    notifyListeners();
    _saveSelectedProjectIds();
  }

  void deselectAllProjects() {
    _selectedProjectIds = [];
    notifyListeners();
    _saveSelectedProjectIds();
  }

  Future<void> _saveSelectedProjectIds() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('selectedProjectIds', _selectedProjectIds);
  }

  void addOrUpdateEvaluation(ProjectEvaluation evaluation) {
    ProjectEvaluation finalEval = evaluation;
    final proj = _projects.where((p) => p.id == finalEval.projectId).firstOrNull;
    if (finalEval.checkStepsSnapshot == null) {
      if (proj != null && (proj.checkSteps.isNotEmpty || finalEval.checkedSteps.isNotEmpty)) {
        finalEval = finalEval.copyWith(
          checkStepsSnapshot: finalEval.getEffectiveSteps(proj.checkSteps),
        );
      }
    }

    // Kayıt anındaki proje limitine (veya yüzdesel projelerde varsayılan %50'ye) göre
    // başarısızlık (Pas-benzeri) durumunu anlık olarak sabitle.
    // Limit ileride değişse bile eski kayıtların pas-fail durumu değişmez.
    if (proj != null) {
      final effectiveLim = proj.effectiveSuccessLimit;
      if (finalEval.isSkipped || effectiveLim == null) {
        finalEval = finalEval.copyWith(
          isFailedByLimit: false,
          clearAppliedLimit: true,
        );
      } else {
        final metric = proj.effectiveLimitMetric;
        final bool hasMetricValue = metric == 'PERCENTAGE'
            ? (finalEval.performancePercent != null ||
                  (!proj.trackNumeric && finalEval.score > 0))
            : (metric == 'DURATION' ? finalEval.durationHours > 0 : true);
        if (!hasMetricValue) {
          finalEval = finalEval.copyWith(
            isFailedByLimit: false,
            clearAppliedLimit: true,
          );
        } else {
          final failed = proj.evaluateIsFailedByLimit(
            isSkipped: false,
            score: finalEval.score,
            durationHours: finalEval.durationHours,
            performancePercent: finalEval.performancePercent,
          );
          finalEval = finalEval.copyWith(
            isFailedByLimit: failed,
            appliedLimit: effectiveLim,
            appliedReverseLimit: proj.isReverseLimit,
          );
        }
      }
    }

    final index = _evaluations.indexWhere(
      (e) =>
          e.projectId == finalEval.projectId &&
          e.sessionDate == finalEval.sessionDate,
    );

    String? oldStepId;
    if (index != -1) {
      oldStepId = _evaluations[index].stepId;
      _evaluations[index] = finalEval;
    } else {
      _evaluations.add(finalEval);
    }

    // Limit to latest 100 evaluations for this project
    final projectEvals = _evaluations
        .where((e) => e.projectId == finalEval.projectId)
        .toList();
    if (projectEvals.length > 100) {
      projectEvals.sort(
        (a, b) => a.sessionDate.compareTo(b.sessionDate),
      ); // oldest first
      final toRemoveCount = projectEvals.length - 100;
      for (int i = 0; i < toRemoveCount; i++) {
        _evaluations.remove(projectEvals[i]);
      }
    }

    // Synchronize daily reports of associated Steps
    final dayKey =
        '${finalEval.sessionDate.year}-${finalEval.sessionDate.month.toString().padLeft(2, '0')}-${finalEval.sessionDate.day.toString().padLeft(2, '0')}';

    // If step changed, remove report from old step
    if (oldStepId != null && oldStepId != finalEval.stepId) {
      final oldStepIdx = _topicPlans.indexWhere((p) => p.id == oldStepId);
      if (oldStepIdx != -1) {
        final Map<String, PlanDayReport> updatedReports = Map.from(
          _topicPlans[oldStepIdx].dayReports,
        );
        updatedReports.remove(dayKey);
        final updatedPlan = _topicPlans[oldStepIdx].copyWith(
          dayReports: updatedReports,
        );
        _topicPlans[oldStepIdx] = updatedPlan;
        _firestoreSaveTopicPlan(updatedPlan);
      }
    }

    // Add or update report in new step
    if (finalEval.stepId != null) {
      final stepIdx = _topicPlans.indexWhere((p) => p.id == finalEval.stepId);
      if (stepIdx != -1) {
        final Map<String, PlanDayReport> updatedReports = Map.from(
          _topicPlans[stepIdx].dayReports,
        );
        updatedReports[dayKey] = PlanDayReport(
          offset: finalEval.isSkipped ? 1 : 0,
          note: finalEval.note ?? '',
          performancePercent: finalEval.performancePercent ?? finalEval.score,
        );
        final updatedPlan = _topicPlans[stepIdx].copyWith(
          dayReports: updatedReports,
        );
        _topicPlans[stepIdx] = updatedPlan;
        _firestoreSaveTopicPlan(updatedPlan);
      }
    }

    notifyListeners();
    _saveEvaluations();
    _saveTopicPlans();
    _firestoreSaveEvaluation(finalEval);
  }

  void addOrUpdateDayNote(
    DateTime date,
    String noteText, {
    List<DayNoteEntry>? entries,
    int? rating,
    String? emoji,
  }) {
    final normalizedDate = DateTime(date.year, date.month, date.day);
    final idx = _dayNotes.indexWhere(
      (n) {
        final localDate = n.date.toLocal();
        return localDate.year == normalizedDate.year &&
               localDate.month == normalizedDate.month &&
               localDate.day == normalizedDate.day;
      },
    );

    final List<DayNoteEntry> finalEntries = entries != null
        ? entries.where((e) => e.text.trim().isNotEmpty || e.tags.isNotEmpty).toList()
        : (noteText.trim().isNotEmpty
            ? [DayNoteEntry(id: IdGenerator.generate('entry'), text: noteText)]
            : <DayNoteEntry>[]);

    final combinedText = noteText.trim().isNotEmpty
        ? noteText
        : finalEntries.map((e) => e.text).where((t) => t.trim().isNotEmpty).join('\n\n');

    if (finalEntries.isEmpty && combinedText.trim().isEmpty && rating == null && emoji == null) {
      if (idx != -1) {
        final existingId = _dayNotes[idx].id;
        _dayNotes.removeAt(idx);
        if (!_deletedDayNoteIds.contains(existingId)) {
          _deletedDayNoteIds.add(existingId);
          _saveDeletedIds();
        }
        notifyListeners();
        _saveDayNotes();
        _firestoreDeleteDayNote(existingId);
      }
      return;
    }

    final newNote = DayNote(
      id: idx != -1
          ? _dayNotes[idx].id
          : IdGenerator.generate(
              'gunluknot_${normalizedDate.year}${normalizedDate.month.toString().padLeft(2, "0")}${normalizedDate.day.toString().padLeft(2, "0")}',
            ),
      date: normalizedDate,
      note: combinedText,
      entries: finalEntries,
      rating: rating,
      emoji: emoji,
    );

    _deletedDayNoteIds.remove(newNote.id);
    _saveDeletedIds();

    if (idx != -1) {
      _dayNotes[idx] = newNote;
    } else {
      _dayNotes.add(newNote);
    }
    notifyListeners();
    _saveDayNotes();
    _firestoreSaveDayNote(newNote);
  }

  Future<void> _firestoreSaveDayNote(DayNote note) async {
    if (_user != null && _autoSync) {
      try {
        await _firestoreService.saveDayNote(_user!.uid, note);
      } catch (e) {
        debugPrint('Firestore save dayNote error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteDayNote(String noteId) async {
    if (_user != null && _autoSync) {
      try {
        await _firestoreService.deleteDayNote(_user!.uid, noteId);
      } catch (e) {
        debugPrint('Firestore delete dayNote error: $e');
      }
    }
  }

  void deleteEvaluation(String projectId, DateTime sessionDate) {
    final idx = _evaluations.indexWhere(
      (e) => e.projectId == projectId && e.sessionDate == sessionDate,
    );
    if (idx != -1) {
      final evaluation = _evaluations[idx];
      if (evaluation.stepId != null) {
        final stepIdx = _topicPlans.indexWhere(
          (p) => p.id == evaluation.stepId,
        );
        if (stepIdx != -1) {
          final dayKey =
              '${evaluation.sessionDate.year}-${evaluation.sessionDate.month.toString().padLeft(2, '0')}-${evaluation.sessionDate.day.toString().padLeft(2, '0')}';
          final Map<String, PlanDayReport> updatedReports = Map.from(
            _topicPlans[stepIdx].dayReports,
          );
          updatedReports.remove(dayKey);
          final updatedPlan = _topicPlans[stepIdx].copyWith(
            dayReports: updatedReports,
          );
          _topicPlans[stepIdx] = updatedPlan;
          _firestoreSaveTopicPlan(updatedPlan);
        }
      }
      _evaluations.removeAt(idx);
    }
    notifyListeners();
    _saveEvaluations();
    _saveTopicPlans();
    _firestoreDeleteEvaluation(projectId, sessionDate);
  }

  void importEvaluations(List<ProjectEvaluation> newEvaluations) {
    for (var eval in newEvaluations) {
      final index = _evaluations.indexWhere(
        (e) =>
            e.projectId == eval.projectId &&
            e.sessionDate.year == eval.sessionDate.year &&
            e.sessionDate.month == eval.sessionDate.month &&
            e.sessionDate.day == eval.sessionDate.day,
      );
      if (index != -1) {
        _evaluations[index] = eval;
      } else {
        _evaluations.add(eval);
      }
    }
    notifyListeners();
    _saveEvaluations();
  }

  // --- Firebase & Sync Service Methods ---

  Future<void> toggleAutoSync(bool value) async {
    _autoSync = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('autoSync', _autoSync);
    notifyListeners();
    if (_user != null) {
      if (_autoSync) {
        await syncDataWithFirebase();
        _startFirestoreListeners(_firestoreUserId ?? _user!.uid);
      } else {
        _cancelFirestoreListeners();
      }
    }
  }

  Future<void> loginWithGoogle() async {
    try {
      final credential = await _authService.signInWithGoogle();
      if (credential != null && credential.user != null) {
        _user = credential.user;
        notifyListeners();
        if (_autoSync) {
          await syncDataWithFirebase();
        }
      } else {
        throw Exception('Giriş başarısız oldu veya iptal edildi.');
      }
    } catch (e) {
      debugPrint('Error logging in with Google: $e');
      rethrow;
    }
  }

  Future<void> logout() async {
    try {
      await _authService.signOut();
      _user = null;
      _firestoreUserId = null;
      notifyListeners();
    } catch (e) {
      debugPrint('Error logging out: $e');
      rethrow;
    }
  }

  int get completedTasksOlderThan30DaysCount {
    final threshold = DateTime.now().subtract(const Duration(days: 30));
    return _tasks.where((t) {
      if (!t.isCompleted) return false;
      final date = t.from ?? t.to ?? t.createdAt;
      return date.isBefore(threshold);
    }).length;
  }

  Future<int> deleteCompletedTasksOlderThanDays(int days) async {
    final threshold = DateTime.now().subtract(Duration(days: days));
    final toDelete = _tasks.where((t) {
      if (!t.isCompleted) return false;
      final date = t.from ?? t.to ?? t.createdAt;
      return date.isBefore(threshold);
    }).toList();

    for (final task in toDelete) {
      _tasks.removeWhere((item) => item.id == task.id);
      _deletedTaskIds.add(task.id);
      _firestoreDeleteTask(task.id);
    }

    await _saveTasks();
    await _saveDeletedIds();
    notifyListeners();
    return toDelete.length;
  }

  Map<String, dynamic> getStorageUsageStats() {
    int totalBytes = 0;
    try {
      totalBytes += json.encode(_events.map((e) => e.toJson()).toList()).length;
      totalBytes += json.encode(_tasks.map((t) => t.toJson()).toList()).length;
      totalBytes += json.encode(_projects.map((p) => p.toJson()).toList()).length;
      totalBytes += json.encode(_dayNotes.map((d) => d.toJson()).toList()).length;
      totalBytes += json.encode(_notes.map((n) => n.toJson()).toList()).length;
      totalBytes += json.encode(_serits.map((s) => s.toJson()).toList()).length;
    } catch (_) {}

    final double kb = totalBytes / 1024.0;
    return {
      'events': _events.length,
      'tasks': _tasks.length,
      'completedTasks': _tasks.where((t) => t.isCompleted).length,
      'projects': _projects.length,
      'dayNotes': _dayNotes.length,
      'notes': _notes.length,
      'sizeKB': kb.toStringAsFixed(1),
    };
  }

  Future<void> clearLocalCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    
    // Clear local memory
    _events.clear();
    _tasks.clear();
    _projects.clear();
    _evaluations.clear();
    _dayNotes.clear();
    _paintedDays.clear();
    _deletedTaskIds.clear();
    _deletedEventIds.clear();
    _deletedDayNoteIds.clear();
    _deletedProjectIds.clear();
    
    notifyListeners();
  }

  Future<void> clearAllUserData() async {
    if (_isSyncing) return;
    _isSyncing = true;
    notifyListeners();

    try {
      // 1. Clear local memory
      _events.clear();
      _tasks.clear();
      _projects.clear();
      _evaluations.clear();
      _dayNotes.clear();
      _serits.clear();
      _paintedDays.clear();
      _deletedTaskIds.clear();
      _deletedEventIds.clear();
      _deletedProjectIds.clear();
      _topics.clear();
      _topicPlans.clear();

      // 2. Clear local device cache (SharedPreferences)
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('events');
      await prefs.remove('tasks');
      await prefs.remove('projects');
      await prefs.remove('evaluations');
      await prefs.remove('dayNotes');
      await prefs.remove('serits');
      await prefs.remove('macros');
      await prefs.remove('paintedDays');
      await prefs.remove('deletedTaskIds');
      await prefs.remove('deletedEventIds');
      await prefs.remove('deletedProjectIds');
      await prefs.remove('topics');
      await prefs.remove('topicPlans');
      await prefs.remove('eventTags');
      await prefs.remove('eventSubTags');
      await prefs.remove('taskTags');
      await prefs.remove('taskSubTags');

      // 3. Clear remote Firestore data
      if (_user != null) {
        _firestoreUserId ??= await _firestoreService
            .getOrCreateSiralId(_user!.uid, email: _user!.email)
            .timeout(const Duration(seconds: 5));
        if (_firestoreUserId != null) {
          final userId = _firestoreUserId!;
          final firestore = FirebaseFirestore.instance;
          final collections = [
            'events',
            'tasks',
            'projects',
            'evaluations',
            'serits',
            'macros',
            'day_notes',
            'settings',
            'topics',
            'topicPlans',
          ];

          for (final col in collections) {
            try {
              final snap = await firestore
                  .collection('users')
                  .doc(userId)
                  .collection(col)
                  .get()
                  .timeout(const Duration(seconds: 5));
              if (snap.docs.isNotEmpty) {
                final batch = firestore.batch();
                for (final doc in snap.docs) {
                  batch.delete(doc.reference);
                }
                await batch.commit().timeout(const Duration(seconds: 5));
              }
            } catch (e) {
              debugPrint('Error clearing collection $col in Firestore: $e');
            }
          }
        }
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> deleteUserAccount() async {
    if (_isSyncing) return;
    _isSyncing = true;
    notifyListeners();

    try {
      final userId = _firestoreUserId;
      final user = _user;

      // 1. Clear Firestore User subcollections
      if (user != null && userId != null) {
        final firestore = FirebaseFirestore.instance;
        final collections = [
          'events',
          'tasks',
          'projects',
          'evaluations',
          'serits',
          'macros',
          'day_notes',
          'settings',
          'topics',
          'topicPlans',
        ];

        for (final col in collections) {
          try {
            final snap = await firestore
                .collection('users')
                .doc(userId)
                .collection(col)
                .get()
                .timeout(const Duration(seconds: 5));
            if (snap.docs.isNotEmpty) {
              final batch = firestore.batch();
              for (final doc in snap.docs) {
                batch.delete(doc.reference);
              }
              await batch.commit().timeout(const Duration(seconds: 5));
            }
          } catch (e) {
            debugPrint(
              'Error deleting collection $col during account delete: $e',
            );
          }
        }

        // 2. Delete the mapping document from 'users' collection
        try {
          await firestore
              .collection('users')
              .doc(userId)
              .delete()
              .timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('Error deleting user mapping doc: $e');
        }
      }

      // 3. Clear local memory
      _events.clear();
      _tasks.clear();
      _projects.clear();
      _evaluations.clear();
      _dayNotes.clear();
      _serits.clear();
      _paintedDays.clear();
      _deletedTaskIds.clear();
      _deletedEventIds.clear();
      _deletedProjectIds.clear();
      _topics.clear();
      _topicPlans.clear();

      // 4. Clear local device cache completely
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();

      // 5. Delete Firebase Auth account
      if (user != null) {
        await _authService.deleteAccount().timeout(const Duration(seconds: 5));
      }

      _user = null;
      _firestoreUserId = null;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> syncDataWithFirebase() async {
    await _loadDataFuture;
    if (_user == null) return;
    _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
      _user!.uid,
      email: _user!.email,
    );
    if (_firestoreUserId == null) return;

    if (_isSyncing) return;
    _isSyncing = true;
    notifyListeners();

    try {
      final userId = _firestoreUserId!;
      final firestore = FirebaseFirestore.instance;

      Future<List<Map<String, dynamic>>> getDocs(String path) async {
        try {
          final snap = await firestore
              .collection('users')
              .doc(userId)
              .collection(path)
              .get(const GetOptions(source: Source.serverAndCache))
              .timeout(const Duration(seconds: 6));
          return snap.docs.map((d) => d.data()).toList();
        } catch (e) {
          debugPrint('getDocs server timeout/error for $path, falling back to cache: $e');
          try {
            final snap = await firestore
                .collection('users')
                .doc(userId)
                .collection(path)
                .get(const GetOptions(source: Source.cache));
            return snap.docs.map((d) => d.data()).toList();
          } catch (_) {
            return [];
          }
        }
      }

      final remoteEventsJson = await getDocs('events');
      final remoteTasksJson = await getDocs('tasks');
      final remoteProjectsJson = await getDocs('projects');
      final remoteEvalsJson = await getDocs('evaluations');

      final List<Event> remoteEvents = remoteEventsJson
          .map((j) => Event.fromJson(j))
          .toList();
      final List<TaskItem> remoteTasks = remoteTasksJson
          .map((j) => TaskItem.fromJson(j))
          .toList();
      final List<Project> remoteProjects = remoteProjectsJson
          .map((j) => Project.fromJson(j))
          .toList();
      final List<ProjectEvaluation> remoteEvals = remoteEvalsJson
          .map((j) => ProjectEvaluation.fromJson(j))
          .toList();

      // Sync Events
      for (var localEvent in _events) {
        final remote = remoteEvents.firstWhere(
          (re) => re.id == localEvent.id,
          orElse: () => localEvent,
        );
        final localJson = json.encode(localEvent.toJson());
        final remoteJson = json.encode(remote.toJson());
        if (localJson != remoteJson) {
          final mergedExceptions = <DateTime>{};
          if (localEvent.recurrenceExceptionDates != null) {
            mergedExceptions.addAll(localEvent.recurrenceExceptionDates!);
          }
          if (remote.recurrenceExceptionDates != null) {
            mergedExceptions.addAll(remote.recurrenceExceptionDates!);
          }
          final updated = remote.copyWith(
            recurrenceExceptionDates: mergedExceptions.isEmpty
                ? null
                : mergedExceptions.toList(),
          );
          await _firestoreService.saveEvent(userId, updated);
          final idx = _events.indexWhere((e) => e.id == localEvent.id);
          if (idx != -1) {
            _events[idx] = updated;
          }
        }
      }
      for (var remoteEvent in remoteEvents) {
        if (_deletedEventIds.contains(remoteEvent.id)) {
          await _firestoreService.deleteEvent(userId, remoteEvent.id);
          _deletedEventIds.remove(remoteEvent.id);
        } else if (!_events.any((le) => le.id == remoteEvent.id)) {
          _events.add(remoteEvent);
        }
      }
      // Clean up local event tombstones that are no longer in remoteEvents (meaning they are successfully deleted from Firestore)
      _deletedEventIds.removeWhere(
        (id) => !remoteEvents.any((re) => re.id == id),
      );
      await _saveDeletedIds();

      // Sync Tasks
      for (var localTask in _tasks) {
        final remote = remoteTasks.firstWhere(
          (rt) => rt.id == localTask.id,
          orElse: () => localTask,
        );
        final localJson = json.encode(localTask.toJson());
        final remoteJson = json.encode(remote.toJson());
        if (localJson != remoteJson) {
          final mergedExceptions = <DateTime>{};
          if (localTask.recurrenceExceptionDates != null) {
            mergedExceptions.addAll(localTask.recurrenceExceptionDates!);
          }
          if (remote.recurrenceExceptionDates != null) {
            mergedExceptions.addAll(remote.recurrenceExceptionDates!);
          }
          final updated = remote.copyWith(
            recurrenceExceptionDates: mergedExceptions.isEmpty
                ? null
                : mergedExceptions.toList(),
          );
          await _firestoreService.saveTask(userId, updated);
          final idx = _tasks.indexWhere((t) => t.id == localTask.id);
          if (idx != -1) {
            _tasks[idx] = updated;
          }
        }
      }
      for (var remoteTask in remoteTasks) {
        if (_deletedTaskIds.contains(remoteTask.id)) {
          await _firestoreService.deleteTask(userId, remoteTask.id);
          _deletedTaskIds.remove(remoteTask.id);
        } else if (!_tasks.any((lt) => lt.id == remoteTask.id)) {
          _tasks.add(remoteTask);
        }
      }
      // Clean up local task tombstones that are no longer in remoteTasks (meaning they are successfully deleted from Firestore)
      _deletedTaskIds.removeWhere(
        (id) => !remoteTasks.any((rt) => rt.id == id),
      );
      await _saveDeletedIds();

      // Sync Projects
      for (var localProj in _projects) {
        if (!remoteProjects.any((rp) => rp.id == localProj.id)) {
          await _firestoreService.saveProject(userId, localProj);
        }
      }
      for (var remoteProj in remoteProjects) {
        if (_deletedProjectIds.contains(remoteProj.id)) {
          await _firestoreService.deleteProject(userId, remoteProj.id);
          _deletedProjectIds.remove(remoteProj.id);
        } else if (!_projects.any((lp) => lp.id == remoteProj.id)) {
          _projects.add(remoteProj);
        }
      }
      _deletedProjectIds.removeWhere(
        (id) => !remoteProjects.any((rp) => rp.id == id),
      );
      await _saveDeletedIds();

      // Sync Evaluations
      for (var localEval in _evaluations) {
        final docId =
            '${localEval.projectId}_${localEval.sessionDate.millisecondsSinceEpoch}';
        if (!remoteEvals.any(
          (re) =>
              '${re.projectId}_${re.sessionDate.millisecondsSinceEpoch}' ==
              docId,
        )) {
          await _firestoreService.saveEvaluation(userId, localEval);
        }
      }
      for (var remoteEval in remoteEvals) {
        final docId =
            '${remoteEval.projectId}_${remoteEval.sessionDate.millisecondsSinceEpoch}';
        if (!_evaluations.any(
          (le) =>
              '${le.projectId}_${le.sessionDate.millisecondsSinceEpoch}' ==
              docId,
        )) {
          _evaluations.add(remoteEval);
        }
      }

      // Sync Serits
      final remoteSeritsJson = await getDocs('serits');
      final List<Serit> remoteSerits = remoteSeritsJson
          .map((j) => Serit.fromJson(j))
          .toList();
      for (var localSerit in _serits) {
        if (!remoteSerits.any((rm) => rm.id == localSerit.id)) {
          await _firestoreService.saveSerit(userId, localSerit);
        }
      }
      for (var remoteSerit in remoteSerits) {
        if (!_serits.any((lm) => lm.id == remoteSerit.id)) {
          _serits.add(remoteSerit);
        }
      }

      // Sync Day Notes
      final remoteNotesJson = await getDocs('day_notes');
      final List<DayNote> remoteNotes = remoteNotesJson
          .map((j) => DayNote.fromJson(j))
          .toList();
      for (var localNote in _dayNotes) {
        if (!remoteNotes.any((rn) => rn.id == localNote.id)) {
          await _firestoreService.saveDayNote(userId, localNote);
        }
      }
      for (var remoteNote in remoteNotes) {
        if (_deletedDayNoteIds.contains(remoteNote.id)) {
          await _firestoreService.deleteDayNote(userId, remoteNote.id);
          _deletedDayNoteIds.remove(remoteNote.id);
        } else if (!_dayNotes.any((ln) => ln.id == remoteNote.id)) {
          _dayNotes.add(remoteNote);
        }
      }
      _deletedDayNoteIds.removeWhere(
        (id) => !remoteNotes.any((rn) => rn.id == id),
      );
      await _saveDeletedIds();

      // Sync Categories — Yeni format (eventCategories / taskCategories)
      void mergeRemoteTags(
        Map<String, dynamic> remoteCats,
        String tagsKey,
        String subTagsKey,
        List<String> localTags,
        Map<String, List<String>> localSubTags,
        List<String> selectedTags,
        List<String> selectedSubTags,
      ) {
        final List<dynamic>? remoteTags = remoteCats[tagsKey] as List<dynamic>?;
        final Map<String, dynamic>? remoteSubs =
            remoteCats[subTagsKey] as Map<String, dynamic>?;
        if (remoteTags != null) {
          for (var tag in remoteTags) {
            final tagStr = tag.toString();
            if (!localTags.contains(tagStr)) {
              localTags.add(tagStr);
            }
          }
          selectedTags
            ..clear()
            ..addAll(localTags);
        }
        if (remoteSubs != null) {
          remoteSubs.forEach((key, value) {
            final List<String> remoteSub = List<String>.from(value as List);
            if (localSubTags.containsKey(key)) {
              for (var sub in remoteSub) {
                if (!localSubTags[key]!.contains(sub)) {
                  localSubTags[key]!.add(sub);
                }
              }
            } else {
              localSubTags[key] = remoteSub;
            }
          });
        }
        // Ensure all subtags are selected
        localSubTags.forEach((tag, list) {
          for (var sub in list) {
            final key = '$tag:$sub';
            if (!selectedSubTags.contains(key)) {
              selectedSubTags.add(key);
            }
          }
        });
      }

      final remoteEventCats = await _firestoreService.getEventCategories(
        userId,
      );
      if (remoteEventCats != null) {
        mergeRemoteTags(
          remoteEventCats,
          'eventTags',
          'eventSubTags',
          _eventTags,
          _eventSubTags,
          _selectedEventTags,
          _selectedEventSubTags,
        );
      }
      final remoteTaskCats = await _firestoreService.getTaskCategories(userId);
      if (remoteTaskCats != null) {
        mergeRemoteTags(
          remoteTaskCats,
          'taskTags',
          'taskSubTags',
          _taskTags,
          _taskSubTags,
          _selectedTaskTags,
          _selectedTaskSubTags,
        );
      }

      // [LEGACY] Eski birleşik format varsa da merge et
      final remoteLegacyCats = await _firestoreService.getLegacyCategories(
        userId,
      );
      if (remoteLegacyCats != null) {
        mergeRemoteTags(
          remoteLegacyCats,
          'availableTags',
          'categorySubTags',
          _eventTags,
          _eventSubTags,
          _selectedEventTags,
          _selectedEventSubTags,
        );
        mergeRemoteTags(
          remoteLegacyCats,
          'availableTags',
          'categorySubTags',
          _taskTags,
          _taskSubTags,
          _selectedTaskTags,
          _selectedTaskSubTags,
        );
      }

      // cleanUnusedDefaultCategories();
      await _firestoreService.saveEventCategories(
        userId,
        _eventTags,
        _eventSubTags,
      );
      await _firestoreService.saveTaskCategories(
        userId,
        _taskTags,
        _taskSubTags,
      );

      // Sync Painted Days
      final remotePaintedData = await _firestoreService.getPaintedDays(userId);
      if (remotePaintedData != null &&
          remotePaintedData['paintedDays'] != null) {
        final Map<String, dynamic> remotePainted =
            remotePaintedData['paintedDays'] as Map<String, dynamic>;
        remotePainted.forEach((key, value) {
          _paintedDays[key] = value.toString();
        });
      } else {
        await _firestoreService.savePaintedDays(userId, _paintedDays);
      }

      // Sync Quick Note
      try {
        final remoteQuickNoteData = await _firestoreService.getQuickNote(userId);
        final prefs = await SharedPreferences.getInstance();
        final localQuickNoteUpdatedAt = prefs.getString('quickNoteUpdatedAt') ?? '';
        
        if (remoteQuickNoteData != null) {
          final String remoteNote = (remoteQuickNoteData['note'] ?? '').toString();
          final String remoteUpdatedAt = (remoteQuickNoteData['updatedAt'] ?? '').toString();
          
          if (remoteNote.isNotEmpty && _quickNote.isEmpty) {
            _quickNote = remoteNote;
            await prefs.setString('quickNote', _quickNote);
            await prefs.setString('quickNoteUpdatedAt', remoteUpdatedAt);
          } else if (_quickNote.isNotEmpty && remoteNote.isEmpty) {
            await _firestoreService.saveQuickNote(userId, _quickNote);
          } else if (_quickNote.isNotEmpty && remoteNote.isNotEmpty) {
            if (remoteUpdatedAt.isNotEmpty && localQuickNoteUpdatedAt.isNotEmpty) {
              final remoteTime = DateTime.tryParse(remoteUpdatedAt);
              final localTime = DateTime.tryParse(localQuickNoteUpdatedAt);
              if (remoteTime != null && localTime != null) {
                if (remoteTime.isAfter(localTime)) {
                  _quickNote = remoteNote;
                  await prefs.setString('quickNote', _quickNote);
                  await prefs.setString('quickNoteUpdatedAt', remoteUpdatedAt);
                } else if (localTime.isAfter(remoteTime)) {
                  await _firestoreService.saveQuickNote(userId, _quickNote);
                }
              } else {
                _quickNote = remoteNote;
                await prefs.setString('quickNote', _quickNote);
                await prefs.setString('quickNoteUpdatedAt', remoteUpdatedAt);
              }
            } else {
              if (_quickNote != remoteNote) {
                _quickNote = remoteNote;
                await prefs.setString('quickNote', _quickNote);
                if (remoteUpdatedAt.isNotEmpty) {
                  await prefs.setString('quickNoteUpdatedAt', remoteUpdatedAt);
                }
              }
            }
          }
        } else if (_quickNote.isNotEmpty) {
          await _firestoreService.saveQuickNote(userId, _quickNote);
        }
      } catch (e) {
        debugPrint('Sync quickNote error: $e');
      }

      // Sync Notes
      try {
        final remoteNotesData = await _firestoreService.getNotes(userId);
        final prefs = await SharedPreferences.getInstance();
        final localNotesUpdatedAt = prefs.getString('keepNotesUpdatedAt') ?? '';

        if (remoteNotesData != null && remoteNotesData['notes'] != null) {
          final List<dynamic> remoteList = remoteNotesData['notes'] as List<dynamic>;
          final String remoteUpdatedAt = (remoteNotesData['updatedAt'] ?? '').toString();
          
          if (remoteList.isNotEmpty && _notes.isEmpty) {
            _notes = remoteList.map((n) => Note.fromJson(Map<String, dynamic>.from(n as Map))).toList();
            final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
            await prefs.setStringList('keepNotes', notesJson);
            await prefs.setString('keepNotesUpdatedAt', remoteUpdatedAt);
          } else if (_notes.isNotEmpty && remoteList.isEmpty) {
            await _firestoreService.saveNotes(userId, _notes.map((n) => n.toJson()).toList());
          } else if (_notes.isNotEmpty && remoteList.isNotEmpty) {
            if (remoteUpdatedAt.isNotEmpty && localNotesUpdatedAt.isNotEmpty) {
              final remoteTime = DateTime.tryParse(remoteUpdatedAt);
              final localTime = DateTime.tryParse(localNotesUpdatedAt);
              if (remoteTime != null && localTime != null) {
                if (remoteTime.isAfter(localTime)) {
                  _notes = remoteList.map((n) => Note.fromJson(Map<String, dynamic>.from(n as Map))).toList();
                  final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
                  await prefs.setStringList('keepNotes', notesJson);
                  await prefs.setString('keepNotesUpdatedAt', remoteUpdatedAt);
                } else if (localTime.isAfter(remoteTime)) {
                  await _firestoreService.saveNotes(userId, _notes.map((n) => n.toJson()).toList());
                }
              } else {
                _notes = remoteList.map((n) => Note.fromJson(Map<String, dynamic>.from(n as Map))).toList();
                final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
                await prefs.setStringList('keepNotes', notesJson);
                await prefs.setString('keepNotesUpdatedAt', remoteUpdatedAt);
              }
            } else {
              _notes = remoteList.map((n) => Note.fromJson(Map<String, dynamic>.from(n as Map))).toList();
              final List<String> notesJson = _notes.map((n) => json.encode(n.toJson())).toList();
              await prefs.setStringList('keepNotes', notesJson);
              if (remoteUpdatedAt.isNotEmpty) {
                await prefs.setString('keepNotesUpdatedAt', remoteUpdatedAt);
              }
            }
          }
        } else if (_notes.isNotEmpty) {
          await _firestoreService.saveNotes(userId, _notes.map((n) => n.toJson()).toList());
        }
      } catch (e) {
        debugPrint('Sync notes error: $e');
      }

      // Sync Category Colors
      try {
        final remoteColorsData = await _firestoreService.getCategoryColors(
          userId,
        );
        if (remoteColorsData != null) {
          final Map<String, dynamic>? remoteEventColors =
              remoteColorsData['eventTagColors'] as Map<String, dynamic>?;
          final Map<String, dynamic>? remoteTaskColors =
              remoteColorsData['taskTagColors'] as Map<String, dynamic>?;

          final prefs = await SharedPreferences.getInstance();
          bool updated = false;

          if (remoteEventColors != null) {
            remoteEventColors.forEach((key, value) {
              if (value is int && !_eventTagColors.containsKey(key)) {
                _eventTagColors[key] = value;
                updated = true;
              }
            });
          }
          if (remoteTaskColors != null) {
            remoteTaskColors.forEach((key, value) {
              if (value is int && !_taskTagColors.containsKey(key)) {
                _taskTagColors[key] = value;
                updated = true;
              }
            });
          }

          if (updated) {
            await prefs.setString(
              'eventTagColors',
              json.encode(_eventTagColors),
            );
            await prefs.setString('taskTagColors', json.encode(_taskTagColors));
            notifyListeners();
          } else {
            await _firestoreService.saveCategoryColors(
              userId,
              _eventTagColors,
              _taskTagColors,
            );
          }
        } else {
          await _firestoreService.saveCategoryColors(
            userId,
            _eventTagColors,
            _taskTagColors,
          );
        }
      } catch (e) {
        debugPrint('Sync category colors error: $e');
      }

      // Sync Task Order
      try {
        final remoteOrderData = await _firestoreService.getTaskOrder(userId);
        if (remoteOrderData != null && remoteOrderData['order'] != null) {
          final List<dynamic> remoteList =
              remoteOrderData['order'] as List<dynamic>;
          final List<String> remoteOrder = remoteList
              .map((e) => e.toString())
              .toList();
          if (remoteOrder.isNotEmpty && _customTaskOrder.isEmpty) {
            _customTaskOrder = remoteOrder;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setStringList('customTaskOrder', _customTaskOrder);
            notifyListeners();
          } else if (_customTaskOrder.isNotEmpty) {
            await _firestoreService.saveTaskOrder(userId, _customTaskOrder);
          }
        } else if (_customTaskOrder.isNotEmpty) {
          await _firestoreService.saveTaskOrder(userId, _customTaskOrder);
        }
      } catch (e) {
        debugPrint('Sync taskOrder error: $e');
      }

      // Sync Topics
      final remoteTopicsJson = await getDocs('topics');
      final List<Topic> remoteTopics = remoteTopicsJson
          .map((j) => Topic.fromJson(j))
          .toList();
      for (var localTopic in _topics) {
        if (!remoteTopics.any((rt) => rt.id == localTopic.id)) {
          await _firestoreService.saveTopic(userId, localTopic);
        }
      }
      for (var remoteTopic in remoteTopics) {
        if (!_topics.any((lt) => lt.id == remoteTopic.id)) {
          _topics.add(remoteTopic);
        }
      }

      // Sync Topic Plans
      var remotePlansJson = await getDocs('steps');
      if (remotePlansJson.isEmpty) {
        final legacyPlansJson = await getDocs('topic_plans');
        if (legacyPlansJson.isNotEmpty) {
          debugPrint(
            'Migrating ${legacyPlansJson.length} plans from legacy topic_plans to steps...',
          );
          for (var planJson in legacyPlansJson) {
            final plan = TopicPlan.fromJson(planJson);
            await _firestoreService.saveTopicPlan(userId, plan);
          }
          remotePlansJson = await getDocs('steps');
        }
      }

      final List<TopicPlan> remoteTopicPlans = remotePlansJson
          .map((j) => TopicPlan.fromJson(j))
          .toList();
      for (var localPlan in _topicPlans) {
        final remote = remoteTopicPlans.firstWhere(
          (rp) => rp.id == localPlan.id,
          orElse: () => localPlan,
        );
        final localJson = json.encode(localPlan.toJson());
        final remoteJson = json.encode(remote.toJson());
        if (localJson != remoteJson) {
          await _firestoreService.saveTopicPlan(userId, localPlan);
        }
      }
      for (var remotePlan in remoteTopicPlans) {
        if (!_topicPlans.any((lp) => lp.id == remotePlan.id)) {
          _topicPlans.add(remotePlan);
        }
      }

      // Sync Filter Presets
      try {
        final remotePresetsData = await _firestoreService.getFilterPresets(userId);
        if (remotePresetsData != null && remotePresetsData['presets'] != null) {
          final List<dynamic> remoteList = remotePresetsData['presets'] as List<dynamic>;
          final List<SavedFilterPreset> parsedRemotePresets = remoteList
              .map((p) => SavedFilterPreset.fromJson(Map<String, dynamic>.from(p as Map)))
              .toList();

          if (parsedRemotePresets.isNotEmpty && _savedFilterPresets.isEmpty) {
            _savedFilterPresets = parsedRemotePresets;
            await _saveFilterPresetsToPrefs();
          } else if (_savedFilterPresets.isNotEmpty && parsedRemotePresets.isEmpty) {
            await _firestoreService.saveFilterPresets(userId, _savedFilterPresets.map((p) => p.toJson()).toList());
          } else if (_savedFilterPresets.isNotEmpty && parsedRemotePresets.isNotEmpty) {
            bool changed = false;
            for (var rp in parsedRemotePresets) {
              if (!_savedFilterPresets.any((lp) => lp.name == rp.name)) {
                _savedFilterPresets.add(rp);
                changed = true;
              }
            }
            if (changed) {
              await _saveFilterPresetsToPrefs();
              await _firestoreService.saveFilterPresets(userId, _savedFilterPresets.map((p) => p.toJson()).toList());
            }
          }
        } else if (_savedFilterPresets.isNotEmpty) {
          await _firestoreService.saveFilterPresets(userId, _savedFilterPresets.map((p) => p.toJson()).toList());
        }
      } catch (e) {
        debugPrint('Sync filter presets error: $e');
      }

      // Sync Ideal Week Matrix (Haftalık-2)
      try {
        final remoteMatrixData = await _firestoreService.getIdealWeekMatrix(userId);
        if (remoteMatrixData != null && remoteMatrixData['matrix'] is Map) {
          final Map<String, String> remoteMatrix = Map<String, String>.from(
            (remoteMatrixData['matrix'] as Map).map(
              (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
            ),
          );
          if (remoteMatrix.isNotEmpty && _idealWeekMatrix.isEmpty) {
            _idealWeekMatrix = remoteMatrix;
            await _saveIdealWeekMatrixLocal();
          } else if (_idealWeekMatrix.isNotEmpty && remoteMatrix.isEmpty) {
            await _firestoreService.saveIdealWeekMatrix(userId, _idealWeekMatrix);
          } else if (_idealWeekMatrix.isNotEmpty && remoteMatrix.isNotEmpty) {
            // Merge non-empty entries, remote or local
            bool changed = false;
            remoteMatrix.forEach((key, val) {
              if (val.trim().isNotEmpty && (_idealWeekMatrix[key] ?? '').trim().isEmpty) {
                _idealWeekMatrix[key] = val;
                changed = true;
              }
            });
            if (changed) {
              await _saveIdealWeekMatrixLocal();
            }
            await _firestoreService.saveIdealWeekMatrix(userId, _idealWeekMatrix);
          }
        } else if (_idealWeekMatrix.isNotEmpty) {
          await _firestoreService.saveIdealWeekMatrix(userId, _idealWeekMatrix);
        }
      } catch (e) {
        debugPrint('Sync ideal_week_matrix error: $e');
      }

      // Sync Ideal Week Keywords (Haftalık-2)
      try {
        final remoteKeywordsData = await _firestoreService.getIdealWeekKeywords(userId);
        if (remoteKeywordsData != null && remoteKeywordsData['keywords'] is List) {
          final List<dynamic> remoteList = remoteKeywordsData['keywords'] as List<dynamic>;
          final List<WeeklyKeywordRule> remoteRules = remoteList
              .map((k) => WeeklyKeywordRule.fromJson(Map<String, dynamic>.from(k as Map)))
              .toList();
          if (remoteRules.isNotEmpty && _weeklyKeywordRules.isEmpty) {
            _weeklyKeywordRules = remoteRules;
            await _saveIdealWeekKeywordsLocal();
          } else if (_weeklyKeywordRules.isNotEmpty && remoteRules.isEmpty) {
            await _firestoreService.saveIdealWeekKeywords(
              userId,
              _weeklyKeywordRules.map((k) => k.toJson()).toList(),
            );
          } else if (_weeklyKeywordRules.isNotEmpty && remoteRules.isNotEmpty) {
            bool changed = false;
            for (final rr in remoteRules) {
              if (!_weeklyKeywordRules.any((lr) => lr.keyword.toLowerCase() == rr.keyword.toLowerCase())) {
                _weeklyKeywordRules.add(rr);
                changed = true;
              }
            }
            if (changed) {
              await _saveIdealWeekKeywordsLocal();
            }
            await _firestoreService.saveIdealWeekKeywords(
              userId,
              _weeklyKeywordRules.map((k) => k.toJson()).toList(),
            );
          }
        } else if (_weeklyKeywordRules.isNotEmpty) {
          await _firestoreService.saveIdealWeekKeywords(
            userId,
            _weeklyKeywordRules.map((k) => k.toJson()).toList(),
          );
        }
      } catch (e) {
        debugPrint('Sync ideal_week_keywords error: $e');
      }

      // Sync Weekly Hour Limits (Haftalık Ödevler / Limitler)
      try {
        final remoteLimitsDoc = await _firestoreService.getWeeklyHourLimits(userId);
        if (remoteLimitsDoc != null && remoteLimitsDoc['limits'] is List) {
          final remoteList = remoteLimitsDoc['limits'] as List<dynamic>;
          final List<WeeklyHourLimit> remoteLimits = remoteList
              .map((l) => WeeklyHourLimit.fromJson(Map<String, dynamic>.from(l as Map)))
              .toList();
          if (remoteLimits.isNotEmpty && _weeklyHourLimits.isEmpty) {
            _weeklyHourLimits = remoteLimits;
            await _saveWeeklyHourLimitsLocal();
          } else if (_weeklyHourLimits.isNotEmpty && remoteLimits.isEmpty) {
            await _firestoreService.saveWeeklyHourLimits(
              userId,
              _weeklyHourLimits.map((l) => l.toJson()).toList(),
            );
          } else if (_weeklyHourLimits.isNotEmpty && remoteLimits.isNotEmpty) {
            bool changed = false;
            for (final rl in remoteLimits) {
              if (!_weeklyHourLimits.any((ll) => ll.id == rl.id)) {
                _weeklyHourLimits.add(rl);
                changed = true;
              }
            }
            if (changed) {
              await _saveWeeklyHourLimitsLocal();
            }
            await _firestoreService.saveWeeklyHourLimits(
              userId,
              _weeklyHourLimits.map((l) => l.toJson()).toList(),
            );
          }
        } else if (_weeklyHourLimits.isNotEmpty) {
          await _firestoreService.saveWeeklyHourLimits(
            userId,
            _weeklyHourLimits.map((l) => l.toJson()).toList(),
          );
        }
      } catch (e) {
        debugPrint('Sync weekly_hour_limits error: $e');
      }

      _cleanDuplicateTasks();
      _syncTaskTagsAndSubTags();
      _cleanDuplicateEvents();
      _ensureAllItemCategoriesExist();

      await _saveEvents();
      await _saveTasks();
      await _saveProjects();
      await _saveEvaluations();
      await _saveDayNotes();
      await _saveSerits();
      await _saveCategories();
      await _savePaintedDays();
      await _saveTopics();
      await _saveTopicPlans();
    } catch (e) {
      debugPrint('Sync error: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> restoreBackup({
    required List<Project> projects,
    required List<ProjectEvaluation> evaluations,
    required List<Event> events,
    required List<TaskItem> tasks,
    List<DayNote>? dayNotes,
  }) async {
    _projects = projects;
    _evaluations = evaluations;
    _events = events;
    _tasks = tasks;
    if (dayNotes != null) {
      _dayNotes = dayNotes;
    }

    // Reset selection to include all projects
    _selectedProjectIds = ['no_project', ..._projects.map((p) => p.id)];

    notifyListeners();

    // Save locally
    await _saveEvents();
    await _saveTasks();
    await _saveProjects();
    await _saveEvaluations();
    await _saveDayNotes();
    await _saveSelectedProjectIds();

    // Sync to Firestore if logged in
    if (_user != null && _autoSync) {
      await syncDataWithFirebase();
    }
  }

  // Firestore Async Helpers
  Future<void> _firestoreSaveEvent(Event event) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveEvent(_firestoreUserId!, event);
      } catch (e) {
        debugPrint('Firestore save event error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteEvent(String id) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteEvent(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete event error: $e');
      }
    }
  }

  Future<void> _firestoreSaveTask(TaskItem task) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveTask(_firestoreUserId!, task);
      } catch (e) {
        debugPrint('Firestore save task error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteTask(String id) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteTask(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete task error: $e');
      }
    }
  }

  Future<void> _firestoreSaveProject(Project project) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveProject(_firestoreUserId!, project);
      } catch (e) {
        debugPrint('Firestore save project error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteProject(String id) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteProject(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete project error: $e');
      }
    }
  }

  Future<void> _firestoreSaveTopic(Topic topic) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveTopic(_firestoreUserId!, topic);
      } catch (e) {
        debugPrint('Firestore save topic error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteTopic(String id) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteTopic(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete topic error: $e');
      }
    }
  }

  Future<void> _firestoreSaveTopicPlan(TopicPlan plan) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveTopicPlan(_firestoreUserId!, plan);
      } catch (e) {
        debugPrint('Firestore save topic plan error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteTopicPlan(String id) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteTopicPlan(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete topic plan error: $e');
      }
    }
  }

  Future<void> _firestoreSaveEvaluation(ProjectEvaluation evaluation) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveEvaluation(_firestoreUserId!, evaluation);
      } catch (e) {
        debugPrint('Firestore save evaluation error: $e');
      }
    }
  }

  Future<void> _firestoreDeleteEvaluation(
    String projectId,
    DateTime sessionDate,
  ) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteEvaluation(
          _firestoreUserId!,
          projectId,
          sessionDate,
        );
      } catch (e) {
        debugPrint('Firestore delete evaluation error: $e');
      }
    }
  }

  // --- Filtering & Search ---

  void setSearchQuery(String query) {
    _searchQuery = query;
    _updateSearchResults();
    notifyListeners();
  }

  void _updateSearchResults() {
    if (_searchQuery.isEmpty) {
      _searchResults = [];
      _searchResultIndex = 0;
      return;
    }

    _searchResults = [
      ...filteredEvents,
      ...filteredTasks.where((t) => t.from != null),
    ];
    _searchResults.sort((a, b) {
      DateTime dateA = a is Event ? a.from : (a as TaskItem).from!;
      DateTime dateB = b is Event ? b.from : (b as TaskItem).from!;
      return dateA.compareTo(dateB);
    });

    _searchResultIndex = 0;
    if (_searchResults.isNotEmpty) {
      _jumpToCurrentSearchResult();
    }
  }

  void nextSearchResult() {
    if (_searchResults.isEmpty) return;
    _searchResultIndex = (_searchResultIndex + 1) % _searchResults.length;
    _jumpToCurrentSearchResult();
    notifyListeners();
  }

  void prevSearchResult() {
    if (_searchResults.isEmpty) return;
    _searchResultIndex =
        (_searchResultIndex - 1 + _searchResults.length) %
        _searchResults.length;
    _jumpToCurrentSearchResult();
    notifyListeners();
  }

  void _jumpToCurrentSearchResult() {
    final item = _searchResults[_searchResultIndex];
    DateTime targetDate = item is Event ? item.from : (item as TaskItem).from!;
    calendarController.displayDate = targetDate;
  }

  void toggleTag(String tag) {
    // [LEGACY COMPAT] Etkinlik tag'larını toggle eder
    toggleEventTag(tag);
  }

  void toggleSubTag(String tag, String subTag) {
    // [LEGACY COMPAT] Etkinlik subtag'larını toggle eder
    toggleEventSubTag(tag, subTag);
  }

  void toggleEventTag(String tag) {
    if (_selectedEventTags.contains(tag)) {
      _selectedEventTags.remove(tag);
    } else {
      _selectedEventTags.add(tag);
    }
    notifyListeners();
  }

  void toggleEventSubTag(String tag, String subTag) {
    final key = '$tag:$subTag';
    if (_selectedEventSubTags.contains(key)) {
      _selectedEventSubTags.remove(key);
    } else {
      _selectedEventSubTags.add(key);
    }
    notifyListeners();
  }

  void toggleTaskTag(String tag) {
    if (_selectedTaskTags.contains(tag)) {
      _selectedTaskTags.remove(tag);
    } else {
      _selectedTaskTags.add(tag);
    }
    notifyListeners();
  }

  void toggleTaskSubTag(String tag, String subTag) {
    final key = '$tag:$subTag';
    if (_selectedTaskSubTags.contains(key)) {
      _selectedTaskSubTags.remove(key);
    } else {
      _selectedTaskSubTags.add(key);
    }
    notifyListeners();
  }

  void toggleImportance(int importance) {
    if (_selectedImportances.contains(importance)) {
      _selectedImportances.remove(importance);
    } else {
      _selectedImportances.add(importance);
    }
    notifyListeners();
  }

  void clearTagFilters() {
    _selectedEventTags.clear();
    _selectedTaskTags.clear();
    notifyListeners();
  }

  void selectAllEventTags() {
    _selectedEventTags.clear();
    _selectedEventTags.addAll(_eventTags);
    _selectedEventSubTags.clear();
    _eventSubTags.forEach((tag, subTags) {
      for (var sub in subTags) {
        _selectedEventSubTags.add('$tag:$sub');
      }
    });
    notifyListeners();
  }

  void deselectAllEventTags() {
    _selectedEventTags.clear();
    _selectedEventSubTags.clear();
    notifyListeners();
  }

  void selectAllTaskTags() {
    _selectedTaskTags.clear();
    _selectedTaskTags.addAll(_taskTags);
    _selectedTaskSubTags.clear();
    _taskSubTags.forEach((tag, subTags) {
      for (var sub in subTags) {
        _selectedTaskSubTags.add('$tag:$sub');
      }
    });
    notifyListeners();
  }

  void deselectAllTaskTags() {
    _selectedTaskTags.clear();
    _selectedTaskSubTags.clear();
    notifyListeners();
  }

  Future<void> _saveCategories() async {
    final prefs = await SharedPreferences.getInstance();
    // Etkinlik kategorileri
    await prefs.setStringList('eventTags', _eventTags);
    await prefs.setString('eventSubTags', json.encode(_eventSubTags));
    // Görev kategorileri
    await prefs.setStringList('taskTags', _taskTags);
    await prefs.setString('taskSubTags', json.encode(_taskSubTags));

    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveEventCategories(
          _firestoreUserId!,
          _eventTags,
          _eventSubTags,
        );
        await _firestoreService.saveTaskCategories(
          _firestoreUserId!,
          _taskTags,
          _taskSubTags,
        );
      } catch (e) {
        debugPrint('Firestore save categories error: $e');
      }
    }
  }

  // ---- Etkinlik kategori yönetimi ----
  void addEventCategory(String category) {
    if (!_eventTags.contains(category)) {
      _eventTags.add(category);
      _selectedEventTags.add(category);
      _eventSubTags[category] = [];
      notifyListeners();
      _saveCategories();
    }
  }

  void deleteEventCategory(String category) {
    _eventTags.remove(category);
    _selectedEventTags.remove(category);
    _eventSubTags.remove(category);
    notifyListeners();
    _saveCategories();
  }

  void reorderEventCategories(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final String item = _eventTags.removeAt(oldIndex);
    _eventTags.insert(newIndex, item);
    notifyListeners();
    _saveCategories();
  }

  void addEventSubTag(String tag, String subTag) {
    if (_eventSubTags.containsKey(tag)) {
      if (!_eventSubTags[tag]!.contains(subTag)) {
        _eventSubTags[tag]!.add(subTag);
        _selectedEventSubTags.add('$tag:$subTag');
        notifyListeners();
        _saveCategories();
      }
    }
  }

  void deleteEventSubTag(String category, String subTag) {
    final subTags = _eventSubTags[category];
    if (subTags != null) {
      subTags.remove(subTag);
      _selectedEventSubTags.remove('$category:$subTag');
      _selectedEventSubTags.remove(subTag);
      notifyListeners();
      _saveCategories();
    }
  }

  // ---- Görev kategori yönetimi ----
  void addTaskCategory(String category) {
    if (!_taskTags.contains(category)) {
      _taskTags.add(category);
      _selectedTaskTags.add(category);
      _taskSubTags[category] = [];
      notifyListeners();
      _saveCategories();
    }
  }

  void deleteTaskCategory(String category) {
    _taskTags.remove(category);
    _selectedTaskTags.remove(category);
    _taskSubTags.remove(category);
    notifyListeners();
    _saveCategories();
  }

  void reorderTaskCategories(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    final String item = _taskTags.removeAt(oldIndex);
    _taskTags.insert(newIndex, item);
    notifyListeners();
    _saveCategories();
  }

  void addTaskSubTag(String tag, String subTag) {
    if (_taskSubTags.containsKey(tag)) {
      if (!_taskSubTags[tag]!.contains(subTag)) {
        _taskSubTags[tag]!.add(subTag);
        _selectedTaskSubTags.add('$tag:$subTag');
        notifyListeners();
        _saveCategories();
      }
    }
  }

  void deleteTaskSubTag(String category, String subTag) {
    final subTags = _taskSubTags[category];
    if (subTags != null) {
      subTags.remove(subTag);
      _selectedTaskSubTags.remove('$category:$subTag');
      _selectedTaskSubTags.remove(subTag);
      notifyListeners();
      _saveCategories();
    }
  }

  // ---- Görev kategori isim düzenleme ----
  void renameTaskCategory(String oldName, String newName) {
    if (oldName == newName || newName.trim().isEmpty) return;
    if (_taskTags.contains(newName)) return; // Zaten var

    final idx = _taskTags.indexOf(oldName);
    if (idx == -1) return;

    _taskTags[idx] = newName;

    // Seçili taglar güncelle
    final selIdx = _selectedTaskTags.indexOf(oldName);
    if (selIdx != -1) _selectedTaskTags[selIdx] = newName;

    // Alt tag haritasını taşı
    if (_taskSubTags.containsKey(oldName)) {
      _taskSubTags[newName] = _taskSubTags.remove(oldName) ?? [];
    }

    // Seçili alt tagları güncelle
    final keysToUpdate = _selectedTaskSubTags
        .where((k) => k.startsWith('$oldName:'))
        .toList();
    for (var k in keysToUpdate) {
      _selectedTaskSubTags.remove(k);
      _selectedTaskSubTags.add('$newName:${k.substring(oldName.length + 1)}');
    }

    // Tüm görevlerin tag'ını güncelle
    for (int i = 0; i < _tasks.length; i++) {
      if (_tasks[i].tag == oldName) {
        _tasks[i] = _tasks[i].copyWith(tag: newName);
        _firestoreSaveTask(_tasks[i]);
      }
    }

    notifyListeners();
    _saveCategories();
    _saveTasks();
  }

  // ---- Görev alt kategori isim düzenleme ----
  void renameTaskSubTag(String category, String oldSubTag, String newSubTag) {
    if (oldSubTag == newSubTag || newSubTag.trim().isEmpty) return;
    final subTags = _taskSubTags[category];
    if (subTags == null) return;
    if (subTags.contains(newSubTag)) return;

    final idx = subTags.indexOf(oldSubTag);
    if (idx == -1) return;
    subTags[idx] = newSubTag;

    if (_selectedTaskSubTags.remove('$category:$oldSubTag')) {
      _selectedTaskSubTags.add('$category:$newSubTag');
    }
    _selectedTaskSubTags.remove(oldSubTag);

    for (int i = 0; i < _tasks.length; i++) {
      if (_tasks[i].tag == category && _tasks[i].subTag == oldSubTag) {
        _tasks[i] = _tasks[i].copyWith(subTag: newSubTag);
        _firestoreSaveTask(_tasks[i]);
      }
    }

    notifyListeners();
    _saveCategories();
    _saveTasks();
  }

  // ---- Etkinlik alt kategori isim düzenleme ----
  void renameEventSubTag(String category, String oldSubTag, String newSubTag) {
    if (oldSubTag == newSubTag || newSubTag.trim().isEmpty) return;
    final subTags = _eventSubTags[category];
    if (subTags == null) return;
    if (subTags.contains(newSubTag)) return;

    final idx = subTags.indexOf(oldSubTag);
    if (idx == -1) return;
    subTags[idx] = newSubTag;

    if (_selectedEventSubTags.remove('$category:$oldSubTag')) {
      _selectedEventSubTags.add('$category:$newSubTag');
    }
    _selectedEventSubTags.remove(oldSubTag);

    for (int i = 0; i < _events.length; i++) {
      if (_events[i].tag == category && _events[i].subTag == oldSubTag) {
        _events[i] = _events[i].copyWith(subTag: newSubTag);
        _firestoreSaveEvent(_events[i]);
      }
    }

    notifyListeners();
    _saveCategories();
    _saveEvents();
  }



  // ---- Etkinlik kategori isim düzenleme ----
  void renameEventCategory(String oldName, String newName) {
    if (oldName == newName || newName.trim().isEmpty) return;
    if (_eventTags.contains(newName)) return;

    final idx = _eventTags.indexOf(oldName);
    if (idx == -1) return;

    _eventTags[idx] = newName;

    final selIdx = _selectedEventTags.indexOf(oldName);
    if (selIdx != -1) _selectedEventTags[selIdx] = newName;

    if (_eventSubTags.containsKey(oldName)) {
      _eventSubTags[newName] = _eventSubTags.remove(oldName) ?? [];
    }

    final keysToUpdate = _selectedEventSubTags
        .where((k) => k.startsWith('$oldName:'))
        .toList();
    for (var k in keysToUpdate) {
      _selectedEventSubTags.remove(k);
      _selectedEventSubTags.add('$newName:${k.substring(oldName.length + 1)}');
    }

    for (int i = 0; i < _events.length; i++) {
      if (_events[i].tag == oldName) {
        _events[i] = _events[i].copyWith(tag: newName);
        _firestoreSaveEvent(_events[i]);
      }
    }

    notifyListeners();
    _saveCategories();
    _saveEvents();
  }

  // ---- [LEGACY COMPAT] Eski metodlar — etkinlik kategorisine yönlendirildi ----
  void addCategory(String category) => addEventCategory(category);
  void deleteCategory(String category) => deleteEventCategory(category);
  void addSubTag(String tag, String subTag) => addEventSubTag(tag, subTag);
  void deleteSubTagFromCategory(String category, String subTag) =>
      deleteEventSubTag(category, subTag);
  void addNewTag(String tag) => addEventCategory(tag);

  void setCalendarView(CalendarView view) {
    _showSeritView = false;
    _showPlanView = false;
    _showRecentView = false;
    _showDailyNotesView = false;
    _showWeekly2View = false;
    _calendarView = view;
    notifyListeners();
  }

  void setShowSeritView(bool value) {
    _showSeritView = value;
    if (value) {
      _showPlanView = false;
      _showRecentView = false;
      _showDailyNotesView = false;
      _showWeekly2View = false;
    }
    notifyListeners();
  }

  void setShowPlanView(bool value) {
    _showPlanView = value;
    if (value) {
      _showSeritView = false;
      _showRecentView = false;
      _showDailyNotesView = false;
      _showWeekly2View = false;
    }
    notifyListeners();
  }

  void setShowRecentView(bool value) {
    _showRecentView = value;
    if (value) {
      _showPlanView = false;
      _showSeritView = false;
      _showDailyNotesView = false;
      _showWeekly2View = false;
    }
    notifyListeners();
  }

  void setShowDailyNotesView(bool value) {
    _showDailyNotesView = value;
    if (value) {
      _showPlanView = false;
      _showSeritView = false;
      _showRecentView = false;
      _showWeekly2View = false;
    }
    notifyListeners();
  }

  void setShowWeekly2View(bool value) {
    _showWeekly2View = value;
    if (value) {
      _showPlanView = false;
      _showSeritView = false;
      _showRecentView = false;
      _showDailyNotesView = false;
    }
    notifyListeners();
  }

  // --- HAFTALIK-2 (HAFTA BAZLI MATRİS & ANAHTAR KELİMELER) METOTLARI ---
  DateTime get currentWeekMonday {
    final d = DateTime(_displayDate.year, _displayDate.month, _displayDate.day);
    return d.subtract(Duration(days: d.weekday - 1));
  }

  String get currentWeekKey {
    final m = currentWeekMonday;
    return '${m.year}-${m.month.toString().padLeft(2, '0')}-${m.day.toString().padLeft(2, '0')}';
  }

  String _weekKeyForMonday(DateTime monday) {
    return '${monday.year}-${monday.month.toString().padLeft(2, '0')}-${monday.day.toString().padLeft(2, '0')}';
  }

  String getWeekKeyForDate(DateTime date) {
    final monday = DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: date.weekday - 1));
    return _weekKeyForMonday(monday);
  }

  /// Eski tarihsiz ('0_8' gibi) anahtarları yalnızca bugünün haftasına taşır ve
  /// tarihsiz anahtarları tamamen siler; böylece diğer haftalara kopyalanması engellenir.
  bool _cleanUpAndMigrateUnprefixedWeekMatrixKeys() {
    final legacyKeys = _idealWeekMatrix.keys
        .where((k) => !k.contains('-'))
        .toList();
    if (legacyKeys.isEmpty) return false;

    final now = DateTime.now();
    final todayMon = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
    final todayWkKey = _weekKeyForMonday(todayMon);

    for (final k in legacyKeys) {
      final val = (_idealWeekMatrix[k] ?? '').trim();
      final targetKey = '${todayWkKey}_$k';
      if (val.isNotEmpty && !_idealWeekMatrix.containsKey(targetKey)) {
        _idealWeekMatrix[targetKey] = val;
      }
      _idealWeekMatrix.remove(k);
    }
    return true;
  }

  String getIdealWeekCell(int dayIndex, int hour) {
    final wkKey = '${currentWeekKey}_${dayIndex}_$hour';
    return _idealWeekMatrix[wkKey] ?? '';
  }

  Future<void> _saveIdealWeekMatrixLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ideal_week_matrix', json.encode(_idealWeekMatrix));
  }

  Future<void> _syncIdealWeekMatrixRemote() async {
    if (_autoSync && _user != null) {
      try {
        await _firestoreService.saveIdealWeekMatrix(_user!.uid, _idealWeekMatrix);
      } catch (e) {
        debugPrint('Firestore save ideal_week_matrix error: $e');
      }
    }
  }

  Future<void> _saveIdealWeekKeywordsLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'ideal_week_keywords',
      json.encode(_weeklyKeywordRules.map((k) => k.toJson()).toList()),
    );
  }

  Future<void> _syncIdealWeekKeywordsRemote() async {
    if (_autoSync && _user != null) {
      try {
        await _firestoreService.saveIdealWeekKeywords(
          _user!.uid,
          _weeklyKeywordRules.map((k) => k.toJson()).toList(),
        );
      } catch (e) {
        debugPrint('Firestore save ideal_week_keywords error: $e');
      }
    }
  }

  void setIdealWeekCell(int dayIndex, int hour, String value) {
    final key = '${currentWeekKey}_${dayIndex}_$hour';
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _idealWeekMatrix.remove(key);
    } else {
      _idealWeekMatrix[key] = trimmed;
    }
    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
  }

  void setIdealWeekCellsBatch(Map<String, String> updates) {
    updates.forEach((rawKey, value) {
      final key = rawKey.contains('-') ? rawKey : '${currentWeekKey}_$rawKey';
      final trimmed = value.trim();
      if (trimmed.isEmpty) {
        _idealWeekMatrix.remove(key);
      } else {
        _idealWeekMatrix[key] = trimmed;
      }
    });
    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
  }

  void copyPreviousWeekToCurrentWeek() {
    final prevMonday = currentWeekMonday.subtract(const Duration(days: 7));
    final prevWeekKey = _weekKeyForMonday(prevMonday);
    final curWeekKey = currentWeekKey;

    bool copiedAny = false;
    for (int d = 0; d < 7; d++) {
      for (int h = 0; h < 24; h++) {
        final prevVal = _idealWeekMatrix['${prevWeekKey}_${d}_$h'] ?? '';
        if (prevVal.trim().isNotEmpty) {
          _idealWeekMatrix['${curWeekKey}_${d}_$h'] = prevVal.trim();
          copiedAny = true;
        }
      }
    }
    if (copiedAny) {
      notifyListeners();
      _saveIdealWeekMatrixLocal();
      _syncIdealWeekMatrixRemote();
    }
  }

  void replaceIdealWeekMatrix(Map<String, String> newMatrix) {
    _idealWeekMatrix = Map<String, String>.from(newMatrix);
    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
  }

  void toggleWeekly2HideEmptyHours() async {
    _weekly2HideEmptyHours = !_weekly2HideEmptyHours;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('weekly2_hide_empty_hours', _weekly2HideEmptyHours);
  }

  void addWeeklyKeywordRule(WeeklyKeywordRule rule) {
    final existingIdx = _weeklyKeywordRules.indexWhere(
      (r) => r.id == rule.id || r.keyword.toLowerCase() == rule.keyword.toLowerCase(),
    );
    if (existingIdx != -1) {
      _weeklyKeywordRules[existingIdx] = rule;
    } else {
      _weeklyKeywordRules.add(rule);
    }
    notifyListeners();
    _saveIdealWeekKeywordsLocal();
    _syncIdealWeekKeywordsRemote();
  }

  void updateWeeklyKeywordRule(WeeklyKeywordRule rule) {
    final idx = _weeklyKeywordRules.indexWhere((r) => r.id == rule.id);
    if (idx != -1) {
      _weeklyKeywordRules[idx] = rule;
      notifyListeners();
      _saveIdealWeekKeywordsLocal();
      _syncIdealWeekKeywordsRemote();
    }
  }

  void deleteWeeklyKeywordRule(String id) {
    _weeklyKeywordRules.removeWhere((r) => r.id == id);
    notifyListeners();
    _saveIdealWeekKeywordsLocal();
    _syncIdealWeekKeywordsRemote();
  }

  // --- HAFTALIK ÖDEVLER / SAAT LİMİTLERİ METOTLARI ---
  Future<void> _saveWeeklyHourLimitsLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'weekly_hour_limits',
      json.encode(_weeklyHourLimits.map((l) => l.toJson()).toList()),
    );
  }

  Future<void> _syncWeeklyHourLimitsRemote() async {
    if (_autoSync && _user != null) {
      try {
        await _firestoreService.saveWeeklyHourLimits(
          _user!.uid,
          _weeklyHourLimits.map((l) => l.toJson()).toList(),
        );
      } catch (e) {
        debugPrint('Firestore save weekly_hour_limits error: $e');
      }
    }
  }

  void setWeeklyHourLimits(List<WeeklyHourLimit> limits) {
    _weeklyHourLimits = List<WeeklyHourLimit>.from(limits);
    notifyListeners();
    _saveWeeklyHourLimitsLocal();
    _syncWeeklyHourLimitsRemote();
  }

  WeeklyKeywordRule? findWeeklyKeywordRule(String keyword) {
    final lower = keyword.trim().toLowerCase();
    if (lower.isEmpty) return null;
    return _weeklyKeywordRules
        .where((r) => r.keyword.trim().toLowerCase() == lower)
        .firstOrNull;
  }

  static List<String> _tokenizeKeywordText(String text) {
    return text
        .trim()
        .toLowerCase()
        .replaceAll('\u0307', '')
        .split(RegExp(r'[\s,:.;\-_/()]+'))
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// `haystackTokens` içinde `needle` kelimesinin (veya çok kelimeli ifadesinin)
  /// tam kelime sınırlarıyla geçip geçmediğini kontrol eder.
  /// Örn: "sosyal" içinde "al" eşleşmez; "al" veya "market al" içinde "al" eşleşir.
  static bool containsWholeKeywordTokens(
    List<String> haystackTokens,
    String needle,
  ) {
    final needleTokens = _tokenizeKeywordText(needle);
    if (needleTokens.isEmpty || haystackTokens.length < needleTokens.length) {
      return false;
    }
    for (int i = 0; i <= haystackTokens.length - needleTokens.length; i++) {
      bool allMatch = true;
      for (int j = 0; j < needleTokens.length; j++) {
        if (haystackTokens[i + j] != needleTokens[j]) {
          allMatch = false;
          break;
        }
      }
      if (allMatch) return true;
    }
    return false;
  }

  /// Yeni kayıt oluşturulurken başlık içinde ":" önekiyle eşleşen akıllı kelime kuralını bulur.
  /// Yalnızca iki nokta üst üste (:) kullanıldığında ":" öncesindeki kısım eşleştirilir
  /// (örn: "Reading: George Orwell" -> "Reading"). ":" yoksa akıllı kelime tetiklenmez.
  /// Alt-kelime (substring) eşleşmesi yapılmaz; sadece birebir veya tam kelime eşleşmesi kabul edilir.
  WeeklyKeywordRule? matchWeeklyKeywordRule(String title) {
    final lower = title.trim().toLowerCase().replaceAll('\u0307', '');
    if (lower.isEmpty || _weeklyKeywordRules.isEmpty) return null;

    final int colonIdx = lower.indexOf(':');
    if (colonIdx <= 0) return null;

    final beforeColon = lower.substring(0, colonIdx).trim();
    if (beforeColon.isEmpty) return null;

    // 1. ":" öncesi birebir eşleşme
    for (final rule in _weeklyKeywordRules) {
      final kw = rule.keyword.trim().toLowerCase().replaceAll('\u0307', '');
      if (kw.isNotEmpty && beforeColon == kw) {
        return rule;
      }
    }

    // 2. ":" öncesinde birden fazla kelime varsa uzun anahtar kelimeden kısaya doğru
    //    yalnızca tam kelime sınırlarıyla eşleştir (örn: "Al" sadece "Al" kelimesini yakalar, "Sosyal"ı değil)
    final sorted = List<WeeklyKeywordRule>.from(_weeklyKeywordRules)
      ..sort(
        (a, b) => b.keyword.trim().length.compareTo(a.keyword.trim().length),
      );
    final tokens = _tokenizeKeywordText(beforeColon);
    for (final rule in sorted) {
      final kw = rule.keyword.trim().toLowerCase().replaceAll('\u0307', '');
      if (kw.isEmpty) continue;
      if (containsWholeKeywordTokens(tokens, kw)) {
        return rule;
      }
    }
    return null;
  }

  void renameWeeklyKeywordRule(String oldKeyword, String newKeyword) {
    final idx = _weeklyKeywordRules.indexWhere(
      (r) => r.keyword.trim().toLowerCase() == oldKeyword.trim().toLowerCase(),
    );
    if (idx != -1) {
      _weeklyKeywordRules[idx] =
          _weeklyKeywordRules[idx].copyWith(keyword: newKeyword.trim());
      notifyListeners();
      _saveIdealWeekKeywordsLocal();
      _syncIdealWeekKeywordsRemote();
    }
  }

  void duplicateWeeklyKeywordRule(String sourceKeyword, String newKeyword) {
    final src = findWeeklyKeywordRule(sourceKeyword);
    if (src != null) {
      final newRule = WeeklyKeywordRule(
        id: IdGenerator.generate('kw_${newKeyword.trim()}'),
        keyword: newKeyword.trim(),
        colorValue: src.colorValue,
        linkedProjectId: src.linkedProjectId,
        linkedTag: src.linkedTag,
        linkedSubTag: src.linkedSubTag,
        notificationMinutesBefore: src.notificationMinutesBefore,
      );
      addWeeklyKeywordRule(newRule);
    }
  }

  // ── Toplu Kayıt Yöneticisi Operasyonları ─────────────────────────
  static String cleanTitle(String text) {
    return text
        .trim()
        .replaceAll(RegExp(r'[:\-\._\s]+$'), '')
        .replaceAll(RegExp(r'^[:\-\._\s]+'), '')
        .trim();
  }

  static bool isTitleMatch(String source, String searchTarget) {
    final s1 = cleanTitle(source).toLowerCase();
    final s2 = cleanTitle(searchTarget).toLowerCase();
    if (s1.isEmpty || s2.isEmpty) return false;
    if (s1 == s2) return true;
    if (s1.startsWith('$s2 ') ||
        s1.startsWith('$s2:') ||
        s1.startsWith('$s2-') ||
        s1.startsWith('$s2/')) {
      return true;
    }
    final tokens = s1
        .split(RegExp(r'[\s:/\-\(\)]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.contains(s2)) return true;
    return false;
  }

  List<Event> findMatchingEvents({
    required String title,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final target = title.trim();
    if (target.isEmpty) return [];

    return _events.where((e) {
      if (!isTitleMatch(e.title, target)) return false;
      if (fromDate != null) {
        final startOfDay = DateTime(fromDate.year, fromDate.month, fromDate.day);
        if (e.from.isBefore(startOfDay)) return false;
      }
      if (toDate != null) {
        final endOfDay = DateTime(
          toDate.year,
          toDate.month,
          toDate.day,
          23,
          59,
          59,
        );
        if (e.from.isAfter(endOfDay)) return false;
      }
      return true;
    }).toList();
  }

  Map<String, String> findMatchingMatrixCells({
    required String title,
  }) {
    final target = title.trim();
    if (target.isEmpty) return {};

    final matching = <String, String>{};
    _idealWeekMatrix.forEach((key, val) {
      final segments = WeeklyFormulaParser.parse(val);
      bool match = false;
      if (segments.isNotEmpty) {
        match = segments.any((s) => isTitleMatch(s.title, target));
      } else {
        match = isTitleMatch(val, target);
      }
      if (match) {
        matching[key] = val;
      }
    });
    return matching;
  }

  List<String> getUniqueEventTitles() {
    final titles = <String>{};
    // 1. Takvim Etkinlikleri
    for (final e in _events) {
      final t = cleanTitle(e.title);
      if (t.isNotEmpty) titles.add(t);
    }
    // 2. Haftalık-2 Hücreleri
    for (final val in _idealWeekMatrix.values) {
      final segments = WeeklyFormulaParser.parse(val);
      if (segments.isNotEmpty) {
        for (final s in segments) {
          final st = cleanTitle(s.title);
          if (st.isNotEmpty) titles.add(st);
        }
      } else {
        final t = cleanTitle(val);
        if (t.isNotEmpty) titles.add(t);
      }
    }
    // 3. Dinamik Kelime Kuralları (Sol Çekmece)
    for (final rule in _weeklyKeywordRules) {
      final t = cleanTitle(rule.keyword);
      if (t.isNotEmpty) titles.add(t);
    }
    final sorted = titles.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return sorted;
  }

  Map<String, String> batchUpdateMatrixCells({
    required String oldTitle,
    required String newTitle,
  }) {
    final matching = findMatchingMatrixCells(title: oldTitle);
    if (matching.isEmpty) return {};

    final previousCells = Map<String, String>.from(matching);
    final targetOldClean = cleanTitle(oldTitle);
    final targetNewClean = cleanTitle(newTitle);

    matching.forEach((key, val) {
      final pattern = RegExp('\\b${RegExp.escape(targetOldClean)}\\b', caseSensitive: false);
      var newVal = val.replaceAll(pattern, targetNewClean);
      if (newVal == val) {
        newVal = val.replaceAll(targetOldClean, targetNewClean);
      }
      _idealWeekMatrix[key] = newVal;
    });

    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
    return previousCells;
  }

  Map<String, String> batchDeleteMatrixCells({required String title}) {
    final matching = findMatchingMatrixCells(title: title);
    if (matching.isEmpty) return {};

    final previousCells = Map<String, String>.from(matching);
    matching.forEach((key, _) {
      _idealWeekMatrix.remove(key);
    });

    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
    return previousCells;
  }

  void batchRestoreMatrixCells(Map<String, String> cells) {
    if (cells.isEmpty) return;
    cells.forEach((key, val) {
      _idealWeekMatrix[key] = val;
    });
    notifyListeners();
    _saveIdealWeekMatrixLocal();
    _syncIdealWeekMatrixRemote();
  }

  List<Event> batchUpdateEvents({
    required String oldTitle,
    required String newTitle,
    DateTime? fromDate,
    DateTime? toDate,
    int? newColorValue,
    String? newTag,
    String? newProjectId,
    List<int>? newNotificationOffsets,
  }) {
    final matching = findMatchingEvents(
      title: oldTitle,
      fromDate: fromDate,
      toDate: toDate,
    );
    if (matching.isEmpty) return [];

    final updatedEvents = <Event>[];
    for (final oldEvent in matching) {
      final index = _events.indexWhere((e) => e.id == oldEvent.id);
      if (index != -1) {
        final updated = oldEvent.copyWith(
          title: newTitle.trim(),
          colorValue: newColorValue ?? oldEvent.colorValue,
          tag: newTag ?? oldEvent.tag,
          projectId: newProjectId ?? oldEvent.projectId,
          notificationOffsets:
              newNotificationOffsets ?? oldEvent.notificationOffsets,
        );
        _events[index] = updated;
        updatedEvents.add(updated);
        _firestoreSaveEvent(updated);
        NotificationService.scheduleEventNotifications(updated);
      }
    }

    if (updatedEvents.isNotEmpty) {
      notifyListeners();
      _saveEvents();
    }
    return updatedEvents;
  }

  List<Event> batchDeleteEvents({
    required String title,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final matching = findMatchingEvents(
      title: title,
      fromDate: fromDate,
      toDate: toDate,
    );
    if (matching.isEmpty) return [];

    for (final event in matching) {
      if (!_deletedEventIds.contains(event.id)) {
        _deletedEventIds.add(event.id);
      }
      _releaseFollowUpsOf(event.id);
      NotificationService.cancelEventNotifications(event);
      _events.removeWhere((e) => e.id == event.id);
      _firestoreDeleteEvent(event.id);
    }

    _saveDeletedIds();
    notifyListeners();
    _saveEvents();
    return matching;
  }

  void batchAddEvents(List<Event> events) {
    if (events.isEmpty) return;
    for (final e in events) {
      _deletedEventIds.remove(e.id);
      _events.add(e);
      _firestoreSaveEvent(e);
      NotificationService.scheduleEventNotifications(e);
    }
    _saveDeletedIds();
    notifyListeners();
    _saveEvents();
  }

  void batchDeleteEventsByIds(List<String> ids) {
    if (ids.isEmpty) return;
    final idSet = ids.toSet();
    for (final id in ids) {
      if (!_deletedEventIds.contains(id)) {
        _deletedEventIds.add(id);
      }
      _releaseFollowUpsOf(id);
      final ev = getEventById(id);
      if (ev != null) {
        NotificationService.cancelEventNotifications(ev);
      }
      _firestoreDeleteEvent(id);
    }
    _events.removeWhere((e) => idSet.contains(e.id));
    _saveDeletedIds();
    notifyListeners();
    _saveEvents();
  }

  void batchRestoreEvents(List<Event> previousEvents) {
    if (previousEvents.isEmpty) return;
    for (final prev in previousEvents) {
      final index = _events.indexWhere((e) => e.id == prev.id);
      if (index != -1) {
        _events[index] = prev;
        _firestoreSaveEvent(prev);
        NotificationService.scheduleEventNotifications(prev);
      } else {
        _deletedEventIds.remove(prev.id);
        _events.add(prev);
        _firestoreSaveEvent(prev);
        NotificationService.scheduleEventNotifications(prev);
      }
    }
    _saveDeletedIds();
    notifyListeners();
    _saveEvents();
  }

  int resolveKeywordRuleColor(WeeklyKeywordRule rule) {
    if (rule.linkedTag != null && rule.linkedTag!.isNotEmpty) {
      return getEventTagColor(rule.linkedTag!) ??
          getTaskTagColor(rule.linkedTag!) ??
          rule.colorValue;
    }
    if (rule.linkedProjectId != null && rule.linkedProjectId!.isNotEmpty) {
      final proj = _projects.where((p) => p.id == rule.linkedProjectId).firstOrNull;
      if (proj != null) {
        return getEventTagColor(proj.tag) ??
            getTaskTagColor(proj.tag) ??
            proj.colorValue;
      }
    }
    return rule.colorValue;
  }

  Color resolveWeeklySegmentColor(String segmentTitle, int segmentIndex) {
    final lower = segmentTitle.trim().toLowerCase();
    if (lower.isEmpty) return Colors.transparent;

    // 1. Önce kullanıcının tanımladığı Anahtar Kelime Kurallarına bak (uzun kelimeler öncelikli)
    final sortedRules = List<WeeklyKeywordRule>.from(_weeklyKeywordRules)
      ..sort((a, b) => b.keyword.length.compareTo(a.keyword.length));
    final lowerTokens = _tokenizeKeywordText(lower);

    for (final rule in sortedRules) {
      final kw = rule.keyword.trim().toLowerCase().replaceAll('\u0307', '');
      if (kw.isNotEmpty &&
          (lower == kw || containsWholeKeywordTokens(lowerTokens, kw))) {
        return Color(resolveKeywordRuleColor(rule));
      }
    }

    // 2. Mevcut Projelere bak
    for (final proj in _projects) {
      final pTitle = proj.title.trim().toLowerCase();
      if (pTitle.isNotEmpty && (lower == pTitle || lower.contains(pTitle))) {
        final col = getEventTagColor(proj.tag) ??
            getTaskTagColor(proj.tag) ??
            proj.colorValue;
        return Color(col);
      }
    }

    // 3. Mevcut Etkinlik / Görev Kategorilerine (Tag) ve Alt Etiketlere bak
    for (final tag in _eventTags) {
      final tLower = tag.trim().toLowerCase();
      if (tLower.isNotEmpty && (lower == tLower || lower.contains(tLower))) {
        final col = getEventTagColor(tag);
        if (col != null) return Color(col);
      }
      final subs = _eventSubTags[tag] ?? const [];
      for (final sub in subs) {
        final sLower = sub.trim().toLowerCase();
        if (sLower.isNotEmpty && (lower == sLower || lower.contains(sLower))) {
          final col = getEventTagColor(tag);
          if (col != null) return Color(col);
        }
      }
    }

    for (final tag in _taskTags) {
      final tLower = tag.trim().toLowerCase();
      if (tLower.isNotEmpty && (lower == tLower || lower.contains(tLower))) {
        final col = getTaskTagColor(tag);
        if (col != null) return Color(col);
      }
    }

    // 4. Hiçbir kural veya kategori eşleşmediyse, dilimleri birbirinden ayırt edebilmek için
    // kelime/indeks bazlı yumuşak ama belirgin renk paletinden seç
    const fallbackPalette = [
      Color(0xFF42A5F5), // Mavi
      Color(0xFF66BB6A), // Yeşil
      Color(0xFFFFA726), // Turuncu
      Color(0xFFAB47BC), // Mor
      Color(0xFF26A69A), // Turkuaz
      Color(0xFFEC407A), // Pembe
      Color(0xFF7E57C2), // İndigo
      Color(0xFFFFCA28), // Amber
    ];
    final hash = lower.codeUnits.fold<int>(0, (a, b) => a + b) + (segmentIndex * 3);
    return fallbackPalette[hash % fallbackPalette.length];
  }

  void startSeritDraft({Serit? existing, DateTime? initialDate}) {
    _isSeritDraftActive = true;
    _draftExistingSerit = existing;
    _draftStartDate = initialDate ?? DateTime.now();
    _showSeritView = true; // Automatically switch to Serit view!
    notifyListeners();
  }

  void stopSeritDraft() {
    _isSeritDraftActive = false;
    _draftExistingSerit = null;
    notifyListeners();
  }

  int _quickAddDraftTrigger = 0;
  DateTime? _quickAddDraftInitialDate;
  bool _isAwaitingDraftPlacement = false;
  int get quickAddDraftTrigger => _quickAddDraftTrigger;
  DateTime? get quickAddDraftInitialDate => _quickAddDraftInitialDate;
  bool get isAwaitingDraftPlacement => _isAwaitingDraftPlacement;

  void setAwaitingDraftPlacement(bool value) {
    if (_isAwaitingDraftPlacement != value) {
      _isAwaitingDraftPlacement = value;
      notifyListeners();
    }
  }

  void triggerQuickCalendarDraft({DateTime? initialDate}) {
    _quickAddDraftInitialDate = initialDate;
    if (initialDate == null) {
      _isAwaitingDraftPlacement = !_isAwaitingDraftPlacement;
    } else {
      _isAwaitingDraftPlacement = false;
    }
    _quickAddDraftTrigger++;
    notifyListeners();
  }

  void jumpToToday() {
    final now = DateTime.now();
    calendarController.displayDate = now;
    _displayDate = now;
    notifyListeners();
  }

  void jumpToDate(DateTime date) {
    calendarController.displayDate = date;
    _displayDate = date;
    notifyListeners();
  }

  void navigateCalendarBackward() {
    if (_showWeekly2View) {
      _displayDate = _displayDate.subtract(const Duration(days: 7));
      calendarController.displayDate = _displayDate;
      notifyListeners();
      return;
    }
    if (_calendarView == CalendarView.month) {
      if (calendarController.backward != null) {
        calendarController.backward!();
      } else {
        _displayDate = DateTime(_displayDate.year, _displayDate.month - 1, 1);
        calendarController.displayDate = _displayDate;
      }
    } else if (_calendarView == CalendarView.week) {
      if (calendarController.backward != null) {
        calendarController.backward!();
      } else {
        _displayDate = _displayDate.subtract(const Duration(days: 7));
        calendarController.displayDate = _displayDate;
      }
    } else if (_calendarView == CalendarView.day ||
        _calendarView == CalendarView.schedule) {
      if (calendarController.backward != null) {
        calendarController.backward!();
      } else {
        _displayDate = DateTime(
          _displayDate.year,
          _displayDate.month,
          _displayDate.day - 1,
        );
        calendarController.displayDate = _displayDate;
      }
    }
    notifyListeners();
  }

  void navigateCalendarForward() {
    if (_showWeekly2View) {
      _displayDate = _displayDate.add(const Duration(days: 7));
      calendarController.displayDate = _displayDate;
      notifyListeners();
      return;
    }
    if (_calendarView == CalendarView.month) {
      if (calendarController.forward != null) {
        calendarController.forward!();
      } else {
        _displayDate = DateTime(_displayDate.year, _displayDate.month + 1, 1);
        calendarController.displayDate = _displayDate;
      }
    } else if (_calendarView == CalendarView.week) {
      if (calendarController.forward != null) {
        calendarController.forward!();
      } else {
        _displayDate = _displayDate.add(const Duration(days: 7));
        calendarController.displayDate = _displayDate;
      }
    } else if (_calendarView == CalendarView.day ||
        _calendarView == CalendarView.schedule) {
      if (calendarController.forward != null) {
        calendarController.forward!();
      } else {
        _displayDate = DateTime(
          _displayDate.year,
          _displayDate.month,
          _displayDate.day + 1,
        );
        calendarController.displayDate = _displayDate;
      }
    }
    notifyListeners();
  }

  void setCurrentTabIndex(int index) {
    _currentTabIndex = index;
    notifyListeners();
  }

  void toggleHideEmptyHours() {
    _hideEmptyHours = !_hideEmptyHours;
    notifyListeners();
  }

  void toggleFitToScreen() {
    _fitToScreen = !_fitToScreen;
    notifyListeners();
  }

  void updateFirstDayOfWeek(int day) async {
    _firstDayOfWeek = day;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('firstDayOfWeek', day);
  }

  void updateFontSizeMultiplier(double value) async {
    _fontSizeMultiplier = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('fontSizeMultiplier', value);
  }

  void paintDay(DateTime date, String? color) {
    final key =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    if (color == null) {
      _paintedDays.remove(key);
    } else {
      _paintedDays[key] = color;
    }
    notifyListeners();
    _savePaintedDays();
  }

  void clearAllPaintedDays() {
    _paintedDays.clear();
    notifyListeners();
    _savePaintedDays();
  }

  Future<void> _savePaintedDays() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('paintedDays', json.encode(_paintedDays));
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.savePaintedDays(
          _firestoreUserId!,
          _paintedDays,
        );
      } catch (e) {
        debugPrint('Firestore save paintedDays error: $e');
      }
    }
  }

  Future<void> _saveSerits() async {
    final prefs = await SharedPreferences.getInstance();
    final seritsJson = _serits.map((m) => json.encode(m.toJson())).toList();
    await prefs.setStringList('serits', seritsJson);
  }

  void addSerit(Serit serit) async {
    _serits.add(serit);
    notifyListeners();
    await _saveSerits();
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.saveSerit(_firestoreUserId!, serit);
      } catch (e) {
        debugPrint('Firestore save serit error: $e');
      }
    }
  }

  void updateSerit(Serit serit, {bool updateChained = false}) async {
    final index = _serits.indexWhere((m) => m.id == serit.id);
    if (index != -1) {
      final oldSerit = _serits[index];
      _serits[index] = serit;

      // Connected postpone shifting logic
      if (updateChained && oldSerit.endDate != serit.endDate) {
        final shiftAmount = serit.endDate.difference(oldSerit.endDate);
        _shiftChainedSerits(serit.id, shiftAmount);
      }

      notifyListeners();
      await _saveSerits();
      if (_user != null && _autoSync) {
        try {
          _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
            _user!.uid,
          );
          await _firestoreService.saveSerit(_firestoreUserId!, serit);
          if (updateChained && oldSerit.endDate != serit.endDate) {
            for (var m in _serits) {
              await _firestoreService.saveSerit(_firestoreUserId!, m);
            }
          }
        } catch (e) {
          debugPrint('Firestore update serit error: $e');
        }
      }
    }
  }

  void _shiftChainedSerits(String parentId, Duration shiftAmount) {
    for (int i = 0; i < _serits.length; i++) {
      if (_serits[i].parentSeritId == parentId) {
        final newStart = _serits[i].startDate.add(shiftAmount);
        final newEnd = _serits[i].endDate.add(shiftAmount);

        final updated = _serits[i].copyWith(
          startDate: newStart,
          endDate: newEnd,
        );
        _serits[i] = updated;

        // Recursively shift children
        _shiftChainedSerits(updated.id, shiftAmount);
      }
    }
  }

  int countChainedSerits(String parentId) {
    int count = 0;
    for (var m in _serits) {
      if (m.parentSeritId == parentId) {
        count += 1 + countChainedSerits(m.id);
      }
    }
    return count;
  }

  void deleteSerit(String id) async {
    // Clear parent links for chained serits
    for (int i = 0; i < _serits.length; i++) {
      if (_serits[i].parentSeritId == id) {
        _serits[i] = _serits[i].copyWith(parentSeritId: 'clear_parent');
        if (_user != null && _autoSync) {
          try {
            _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
              _user!.uid,
            );
            await _firestoreService.saveSerit(_firestoreUserId!, _serits[i]);
          } catch (e) {
            debugPrint('Firestore save serit parent link clear error: $e');
          }
        }
      }
    }
    _serits.removeWhere((m) => m.id == id);
    notifyListeners();
    await _saveSerits();
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(
          _user!.uid,
        );
        await _firestoreService.deleteSerit(_firestoreUserId!, id);
      } catch (e) {
        debugPrint('Firestore delete serit error: $e');
      }
    }
  }

  void cleanUnusedDefaultCategories() {
    // Disabled: categories must never be automatically cleaned up just because they have no events/tasks.
  }

  Future<void> _saveTopics() async {
    final prefs = await SharedPreferences.getInstance();
    final topicsJson = _topics.map((t) => json.encode(t.toJson())).toList();
    await prefs.setStringList('topics', topicsJson);
  }

  Future<void> _saveTopicPlans() async {
    final prefs = await SharedPreferences.getInstance();
    final plansJson = _topicPlans.map((p) => json.encode(p.toJson())).toList();
    await prefs.setStringList('topicPlans', plansJson);
  }

  void addTopic(Topic topic) async {
    _topics.add(topic);
    notifyListeners();
    await _saveTopics();
    _firestoreSaveTopic(topic);
  }

  void updateTopic(Topic topic) async {
    final idx = _topics.indexWhere((t) => t.id == topic.id);
    if (idx != -1) {
      _topics[idx] = topic;
      notifyListeners();
      await _saveTopics();
      _firestoreSaveTopic(topic);
    }
  }

  void deleteTopic(String id) async {
    _topics.removeWhere((t) => t.id == id);
    // Delete plans associated with the topic
    final toDelete = _topicPlans.where((p) => p.topicId == id).toList();
    for (final p in toDelete) {
      _firestoreDeleteTopicPlan(p.id);
    }
    _topicPlans.removeWhere((p) => p.topicId == id);
    notifyListeners();
    await _saveTopics();
    await _saveTopicPlans();
    _firestoreDeleteTopic(id);
  }

  void addTopicPlan(TopicPlan plan) async {
    _topicPlans.add(plan);
    _expandParentIfNeeded(plan);
    notifyListeners();
    await _saveTopicPlans();
    for (var p in _topicPlans) {
      _firestoreSaveTopicPlan(p);
    }
    if (!plan.isInPool && plan.projectId != null) {
      await repackColumns(plan.projectId!);
    }
  }

  void _runWaitingPlansCatchUp() {
    bool changedGlobal = false;
    for (int i = 0; i < _topicPlans.length; i++) {
      final planItem = _topicPlans[i];
      if (planItem.status == 'Bekleyenler' && planItem.waitingSince != null) {
        final start = planItem.waitingSince!;
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final normalizedStart = DateTime(start.year, start.month, start.day);

        final updatedReports = Map<String, PlanDayReport>.from(
          planItem.dayReports,
        );
        var current = normalizedStart;
        bool changed = false;
        while (!current.isAfter(today)) {
          final key =
              '${current.year}-${current.month.toString().padLeft(2, '0')}-${current.day.toString().padLeft(2, '0')}';
          if (!updatedReports.containsKey(key)) {
            updatedReports[key] = PlanDayReport(
              offset: 0,
              hoursWorked: 0,
              isWaiting: true,
            );
            changed = true;
          } else if (updatedReports[key]!.hoursWorked == 0 &&
              !updatedReports[key]!.isWaiting) {
            updatedReports[key] = PlanDayReport(
              offset: updatedReports[key]!.offset,
              note: updatedReports[key]!.note,
              hoursWorked: 0,
              isWaiting: true,
            );
            changed = true;
          }
          current = current.add(const Duration(days: 1));
        }
        if (changed) {
          _topicPlans[i] = planItem.copyWith(dayReports: updatedReports);
          changedGlobal = true;
        }
      }
    }
    if (changedGlobal) {
      _saveTopicPlans();
    }
  }

  void updateTopicPlan(TopicPlan plan, {bool forceStatus = false}) async {
    var updatedPlan = plan;
    if (!forceStatus) {
      final hasHours = updatedPlan.dayReports.values.any(
        (r) => r.hoursWorked > 0,
      );
      if (hasHours &&
          (updatedPlan.status == 'Yapılacak' ||
              updatedPlan.status == 'Bekleyenler' ||
              updatedPlan.status == 'Başlanmadı')) {
        updatedPlan = updatedPlan.copyWith(status: 'Yapılıyor');
      } else if (!hasHours &&
          (updatedPlan.status == 'Yapılıyor' ||
              updatedPlan.status == 'Yapılanlar')) {
        updatedPlan = updatedPlan.copyWith(status: 'Yapılacak');
      }
    }

    if (updatedPlan.status == 'Bekleyenler') {
      if (updatedPlan.waitingSince == null) {
        updatedPlan = updatedPlan.copyWith(waitingSince: DateTime.now());
      }
      final start = updatedPlan.waitingSince!;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final normalizedStart = DateTime(start.year, start.month, start.day);

      final updatedReports = Map<String, PlanDayReport>.from(
        updatedPlan.dayReports,
      );
      var current = normalizedStart;
      while (!current.isAfter(today)) {
        final key =
            '${current.year}-${current.month.toString().padLeft(2, '0')}-${current.day.toString().padLeft(2, '0')}';
        if (!updatedReports.containsKey(key)) {
          updatedReports[key] = PlanDayReport(
            offset: 0,
            hoursWorked: 0,
            isWaiting: true,
          );
        } else if (updatedReports[key]!.hoursWorked == 0 &&
            !updatedReports[key]!.isWaiting) {
          updatedReports[key] = PlanDayReport(
            offset: updatedReports[key]!.offset,
            note: updatedReports[key]!.note,
            hoursWorked: 0,
            isWaiting: true,
          );
        }
        current = current.add(const Duration(days: 1));
      }
      updatedPlan = updatedPlan.copyWith(dayReports: updatedReports);
    } else {
      if (updatedPlan.waitingSince != null) {
        updatedPlan = updatedPlan.copyWith(clearWaitingSince: true);
      }
    }

    if (updatedPlan.id.startsWith('general_plan_')) {
      final projectId = updatedPlan.projectId;
      final generalEvals = _evaluations
          .where(
            (e) =>
                e.projectId == projectId &&
                e.sessionDate.year == updatedPlan.year &&
                e.stepId == null,
          )
          .toList();

      // Add or update evaluations based on plan.dayReports
      for (var entry in plan.dayReports.entries) {
        final dateKey = entry.key;
        final report = entry.value;
        final dateParts = dateKey.split('-');
        final date = DateTime(
          int.parse(dateParts[0]),
          int.parse(dateParts[1]),
          int.parse(dateParts[2]),
        );

        final existingIdx = _evaluations.indexWhere(
          (e) => e.projectId == projectId && e.sessionDate == date,
        );
        if (existingIdx != -1) {
          final old = _evaluations[existingIdx];
          _evaluations[existingIdx] = ProjectEvaluation(
            id: old.id,
            projectId: old.projectId,
            sessionDate: old.sessionDate,
            score: report.performancePercent ?? old.score,
            isSkipped: report.offset == 1,
            durationHours: old.durationHours,
            note: report.note,
            isTimeless: old.isTimeless,
            performancePercent: report.performancePercent,
            trackingValues: old.trackingValues,
            stepId: null,
            checkedSteps: old.checkedSteps,
            checkStepsSnapshot: old.checkStepsSnapshot,
          );
          _firestoreSaveEvaluation(_evaluations[existingIdx]);
        } else {
          final proj = _projects.where((p) => p.id == projectId).firstOrNull;
          final newEval = ProjectEvaluation(
            id: IdGenerator.generate('degerlendirme_$projectId'),
            projectId: projectId!,
            sessionDate: date,
            score: report.performancePercent ?? 0.0,
            isSkipped: report.offset == 1,
            durationHours: 1.0,
            note: report.note,
            isTimeless: true,
            performancePercent: report.performancePercent,
            trackingValues: const [],
            stepId: null,
            checkStepsSnapshot: proj?.checkSteps,
          );
          _evaluations.add(newEval);
          _firestoreSaveEvaluation(newEval);
        }
      }

      // Delete evaluations that were removed
      for (var oldEval in generalEvals) {
        final dayKey =
            '${oldEval.sessionDate.year}-${oldEval.sessionDate.month.toString().padLeft(2, '0')}-${oldEval.sessionDate.day.toString().padLeft(2, '0')}';
        if (!plan.dayReports.containsKey(dayKey)) {
          _evaluations.remove(oldEval);
          _firestoreDeleteEvaluation(projectId!, oldEval.sessionDate);
        }
      }

      notifyListeners();
      _saveEvaluations();
      return;
    }

    final idx = _topicPlans.indexWhere((p) => p.id == updatedPlan.id);
    if (idx != -1) {
      final oldPlan = _topicPlans[idx];
      _topicPlans[idx] = updatedPlan;
      _expandParentIfNeeded(updatedPlan);
      _resolveAllDependencies(updatedPlan, oldPlan);
      notifyListeners();
      await _saveTopicPlans();
      for (var p in _topicPlans) {
        _firestoreSaveTopicPlan(p);
      }
      if (!updatedPlan.isInPool && updatedPlan.projectId != null) {
        await repackColumns(updatedPlan.projectId!);
      }
    }
  }

  int _getWeekOfMonth(DateTime date) {
    int day = date.day;
    if (day <= 7) return 1;
    if (day <= 14) return 2;
    if (day <= 21) return 3;
    return 4;
  }

  void _expandParentIfNeeded(TopicPlan childPlan) {
    if (childPlan.parentId == null) return;
    final parentIdx = _topicPlans.indexWhere((p) => p.id == childPlan.parentId);
    if (parentIdx == -1) return;
    final parent = _topicPlans[parentIdx];

    bool parentChanged = false;
    DateTime newStart = parent.startDate;
    DateTime newEnd = parent.endDate;

    if (childPlan.startDate.isBefore(parent.startDate)) {
      newStart = childPlan.startDate;
      parentChanged = true;
    }
    if (childPlan.actualEndDate.isAfter(parent.actualEndDate)) {
      final diff = childPlan.actualEndDate
          .difference(parent.actualEndDate)
          .inDays;
      newEnd = parent.endDate.add(Duration(days: diff));
      parentChanged = true;
    }

    if (parentChanged) {
      final updatedParent = parent.copyWith(
        startDate: newStart,
        endDate: newEnd,
        year: newStart.year,
        startMonth: newStart.month,
        startWeek: _getWeekOfMonth(newStart),
        endMonth: newEnd.month,
        endWeek: _getWeekOfMonth(newEnd),
      );
      _topicPlans[parentIdx] = updatedParent;

      _resolveAllDependencies(updatedParent, parent);
      _expandParentIfNeeded(updatedParent);
    }
  }

  void _resolveAllDependencies(TopicPlan updatedPlan, TopicPlan oldPlan) {
    void propagateShift(TopicPlan parentNew, TopicPlan parentOld) {
      final int deltaDays = parentNew.dependsOnType == 'SS'
          ? parentNew.startDate.difference(parentOld.startDate).inDays
          : parentNew.actualEndDate.difference(parentOld.actualEndDate).inDays;

      for (int i = 0; i < _topicPlans.length; i++) {
        final child = _topicPlans[i];
        if (child.dependsOnPlanId == parentNew.id) {
          if (deltaDays != 0) {
            final newStart = child.startDate.add(Duration(days: deltaDays));
            final newEnd = child.endDate.add(Duration(days: deltaDays));

            final updatedChild = child.copyWith(
              startDate: newStart,
              endDate: newEnd,
              year: newStart.year,
              startMonth: newStart.month,
              startWeek: _getWeekOfMonth(newStart),
              endMonth: newEnd.month,
              endWeek: _getWeekOfMonth(newEnd),
            );

            _topicPlans[i] = updatedChild;
            _expandParentIfNeeded(updatedChild);

            propagateShift(updatedChild, child);
          }
        }
      }
    }

    propagateShift(updatedPlan, oldPlan);
  }

  void deleteTopicPlan(String id) async {
    final targetPlans = _topicPlans
        .where((p) => p.id == id || p.parentId == id)
        .toList();
    final topicIdsToCheck = targetPlans
        .map((p) => p.topicId)
        .where((tid) => tid.isNotEmpty)
        .toSet();
    final projectIdsToRepack = targetPlans
        .map((p) => p.projectId)
        .where((pid) => pid != null)
        .toSet();

    final toDelete = _topicPlans
        .where((p) => p.id == id || p.parentId == id)
        .toList();
    for (final p in toDelete) {
      _firestoreDeleteTopicPlan(p.id);
    }
    _topicPlans.removeWhere((p) => p.id == id || p.parentId == id);
    // Clear dependencies pointing to this plan
    for (int i = 0; i < _topicPlans.length; i++) {
      if (_topicPlans[i].dependsOnPlanId == id) {
        _topicPlans[i] = _topicPlans[i].copyWith(clearDependency: true);
        _firestoreSaveTopicPlan(_topicPlans[i]);
      }
    }
    notifyListeners();
    await _saveTopicPlans();

    for (final topicId in topicIdsToCheck) {
      final hasPlansLeft = _topicPlans.any((p) => p.topicId == topicId);
      if (!hasPlansLeft) {
        deleteTopic(topicId);
      }
    }

    for (final projectId in projectIdsToRepack) {
      if (projectId != null) {
        await repackColumns(projectId);
      }
    }
  }

  bool isPlanActiveOnDate(TopicPlan plan, DateTime date) {
    final targetDate = DateTime(date.year, date.month, date.day);
    final String dateKey =
        '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';
    if (plan.dayReports.containsKey(dateKey) &&
        (plan.dayReports[dateKey]?.hoursWorked ?? 0) > 0) {
      return true;
    }
    if (plan.status == 'Yapılacak' ||
        plan.status == 'Bekleyenler' ||
        plan.status == 'Başlanmadı') {
      return false;
    }

    DateTime? firstEntryDate;
    for (var entry in plan.dayReports.entries) {
      if (entry.value.hoursWorked > 0) {
        try {
          final entryDate = DateTime.parse(entry.key);
          if (firstEntryDate == null || entryDate.isBefore(firstEntryDate)) {
            firstEntryDate = entryDate;
          }
        } catch (_) {}
      }
    }

    final occupationStart =
        firstEntryDate ??
        DateTime(plan.startDate.year, plan.startDate.month, plan.startDate.day);
    final normalizedStart = DateTime(
      occupationStart.year,
      occupationStart.month,
      occupationStart.day,
    );

    if (targetDate.isBefore(normalizedStart)) {
      return false;
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (plan.status == 'Tamamlandı') {
      DateTime? lastEntryDate;
      for (var entry in plan.dayReports.entries) {
        if (entry.value.hoursWorked > 0) {
          try {
            final entryDate = DateTime.parse(entry.key);
            if (lastEntryDate == null || entryDate.isAfter(lastEntryDate)) {
              lastEntryDate = entryDate;
            }
          } catch (_) {}
        }
      }
      final occupationEnd =
          lastEntryDate ??
          DateTime(plan.endDate.year, plan.endDate.month, plan.endDate.day);
      final normalizedEnd = DateTime(
        occupationEnd.year,
        occupationEnd.month,
        occupationEnd.day,
      );
      return !targetDate.isAfter(normalizedEnd);
    } else {
      return !targetDate.isAfter(today);
    }
  }

  Future<void> repackColumns(String projectId) async {
    final projectPlans = _topicPlans
        .where((p) => p.projectId == projectId && !p.isInPool)
        .toList();

    DateTime getPlanStart(TopicPlan p) {
      DateTime? firstEntryDate;
      for (var entry in p.dayReports.entries) {
        if (entry.value.hoursWorked > 0) {
          try {
            final entryDate = DateTime.parse(entry.key);
            if (firstEntryDate == null || entryDate.isBefore(firstEntryDate)) {
              firstEntryDate = entryDate;
            }
          } catch (_) {}
        }
      }
      return firstEntryDate ?? p.startDate;
    }

    projectPlans.sort((a, b) => getPlanStart(a).compareTo(getPlanStart(b)));

    final projectTopics = _topics
        .where((t) => t.projectId == projectId)
        .toList();

    bool plansOverlap(TopicPlan a, TopicPlan b) {
      final startA = getPlanStart(a);
      final startB = getPlanStart(b);
      final minStart = startA.isBefore(startB) ? startA : startB;

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      DateTime endA;
      if (a.status == 'Tamamlandı' || a.status == 'Yapılanlar') {
        endA = DateTime(a.endDate.year, a.endDate.month, a.endDate.day);
      } else {
        endA = today.isBefore(startB) ? startB : today;
      }

      DateTime endB;
      if (b.status == 'Tamamlandı' || b.status == 'Yapılanlar') {
        endB = DateTime(b.endDate.year, b.endDate.month, b.endDate.day);
      } else {
        endB = today.isBefore(startA) ? startA : today;
      }

      final maxEnd = endA.isAfter(endB) ? endA : endB;

      for (int i = 0; i <= maxEnd.difference(minStart).inDays; i++) {
        final checkDate = minStart.add(Duration(days: i));
        if (isPlanActiveOnDate(a, checkDate) &&
            isPlanActiveOnDate(b, checkDate)) {
          return true;
        }
      }
      return false;
    }

    final List<List<TopicPlan>> columns = [];

    for (final plan in projectPlans) {
      int colIdx = -1;
      for (int i = 0; i < columns.length; i++) {
        bool hasOverlap = false;
        for (final existingPlan in columns[i]) {
          if (plansOverlap(existingPlan, plan)) {
            hasOverlap = true;
            break;
          }
        }
        if (!hasOverlap) {
          colIdx = i;
          break;
        }
      }

      if (colIdx == -1) {
        columns.add([plan]);
        colIdx = columns.length - 1;
      } else {
        columns[colIdx].add(plan);
      }

      while (projectTopics.length <= colIdx) {
        final newTopicNum = projectTopics.length + 1;
        final newTopic = Topic(
          id: IdGenerator.generate('kolon_Kolon'),
          name: 'Kolon $newTopicNum',
          projectId: projectId,
        );
        _topics.add(newTopic);
        _firestoreSaveTopic(newTopic);
        projectTopics.add(newTopic);
      }

      final targetTopicId = projectTopics[colIdx].id;
      if (plan.topicId != targetTopicId) {
        final updatedPlan = plan.copyWith(topicId: targetTopicId);
        final idx = _topicPlans.indexWhere((p) => p.id == plan.id);
        if (idx != -1) {
          _topicPlans[idx] = updatedPlan;
          _firestoreSaveTopicPlan(updatedPlan);
        }
      }
    }

    final topicsToDelete = <Topic>[];
    for (final topic in projectTopics) {
      final hasPlans = _topicPlans.any(
        (p) => p.topicId == topic.id && !p.isInPool,
      );
      if (!hasPlans) {
        topicsToDelete.add(topic);
      }
    }

    for (final t in topicsToDelete) {
      _topics.removeWhere((x) => x.id == t.id);
      _firestoreDeleteTopic(t.id);
    }

    final updatedTopics = _topics
        .where((t) => t.projectId == projectId)
        .toList();
    for (int i = 0; i < updatedTopics.length; i++) {
      final oldTopic = updatedTopics[i];
      final newName = 'Kolon ${i + 1}';
      if (oldTopic.name != newName) {
        final idx = _topics.indexWhere((t) => t.id == oldTopic.id);
        if (idx != -1) {
          _topics[idx] = Topic(
            id: oldTopic.id,
            name: newName,
            projectId: oldTopic.projectId,
          );
          _firestoreSaveTopic(_topics[idx]);
        }
      }
    }

    notifyListeners();
    await _saveTopics();
    await _saveTopicPlans();
  }

  Future<void> _saveFilterPresetsToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> presetsJson = _savedFilterPresets.map((p) => json.encode(p.toJson())).toList();
    await prefs.setStringList('savedFilterPresets', presetsJson);
  }

  Future<void> saveFilterPreset(String name) async {
    _savedFilterPresets.removeWhere((p) => p.name == name);
    _savedFilterPresets.add(SavedFilterPreset(
      name: name,
      selectedEventTags: List<String>.from(_selectedEventTags),
      selectedEventSubTags: List<String>.from(_selectedEventSubTags),
      selectedTaskTags: List<String>.from(_selectedTaskTags),
      selectedTaskSubTags: List<String>.from(_selectedTaskSubTags),
      selectedImportances: List<int>.from(_selectedImportances),
      selectedProjectIds: List<String>.from(_selectedProjectIds),
    ));
    await _saveFilterPresetsToPrefs();
    notifyListeners();

    if (_user != null && _autoSync) {
      try {
        final userId = await _firestoreService.getOrCreateSiralId(_user!.uid);
        await _firestoreService.saveFilterPresets(userId, _savedFilterPresets.map((p) => p.toJson()).toList());
      } catch (e) {
        debugPrint('Firestore save presets error: $e');
      }
    }
  }

  Future<void> deleteFilterPreset(String name) async {
    _savedFilterPresets.removeWhere((p) => p.name == name);
    await _saveFilterPresetsToPrefs();
    notifyListeners();

    if (_user != null && _autoSync) {
      try {
        final userId = await _firestoreService.getOrCreateSiralId(_user!.uid);
        await _firestoreService.saveFilterPresets(userId, _savedFilterPresets.map((p) => p.toJson()).toList());
      } catch (e) {
        debugPrint('Firestore delete preset error: $e');
      }
    }
  }

  void applyFilterPreset(SavedFilterPreset preset) {
    _selectedEventTags = List<String>.from(preset.selectedEventTags);
    _selectedEventSubTags = List<String>.from(preset.selectedEventSubTags);
    _selectedTaskTags = List<String>.from(preset.selectedTaskTags);
    _selectedTaskSubTags = List<String>.from(preset.selectedTaskSubTags);
    _selectedImportances = List<int>.from(preset.selectedImportances);
    _selectedProjectIds = List<String>.from(preset.selectedProjectIds);
    notifyListeners();
  }

  Future<void> savePlanSettings(
    String projectId,
    double dailyCapacityHours,
    List<int> excludedWeekdays,
    List<String> excludedDatesSerialized,
  ) async {
    if (_user != null && _autoSync) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(_user!.uid);
        await _firestoreService.savePlanSettings(
          _firestoreUserId!,
          projectId,
          dailyCapacityHours,
          excludedWeekdays,
          excludedDatesSerialized,
        );
      } catch (e) {
        debugPrint('Firestore save plan settings error: $e');
      }
    }
  }

  Future<Map<String, dynamic>?> loadPlanSettings(String projectId) async {
    if (_user != null) {
      try {
        _firestoreUserId ??= await _firestoreService.getOrCreateSiralId(_user!.uid);
        return await _firestoreService.getPlanSettings(_firestoreUserId!, projectId);
      } catch (e) {
        debugPrint('Firestore load plan settings error: $e');
      }
    }
    return null;
  }

  int getPasCount(String projectId, DateTime date) {
    final evals = _evaluations.where((e) => e.projectId == projectId).toList();
    if (evals.isEmpty) return 0;
    evals.sort((a, b) => a.sessionDate.compareTo(b.sessionDate));
    final earliestDate = DateTime(evals.first.sessionDate.year, evals.first.sessionDate.month, evals.first.sessionDate.day);
    final targetDate = DateTime(date.year, date.month, date.day);
    if (targetDate.isBefore(earliestDate)) return 0;

    int count = 0;
    DateTime currentDay = targetDate;
    while (!currentDay.isBefore(earliestDate)) {
      final dayEval = evals.firstWhere(
        (e) => e.sessionDate.year == currentDay.year &&
               e.sessionDate.month == currentDay.month &&
               e.sessionDate.day == currentDay.day,
        orElse: () => ProjectEvaluation(
          id: '',
          projectId: '',
          sessionDate: DateTime(2000),
          score: 0,
          isSkipped: false,
          durationHours: 0,
        ),
      );

      if (dayEval.id.isEmpty) {
        count++;
      } else if (dayEval.isEffectivePas) {
        count++;
      } else {
        // Successful log entry found, reset/stop counting!
        break;
      }
      currentDay = currentDay.subtract(const Duration(days: 1));
    }
    return count;
  }

  int getTaskPasCount(TopicPlan plan, DateTime date) {
    if (plan.dayReports.isEmpty) return 0;
    final start = plan.startDate;
    final earliestDate = DateTime(start.year, start.month, start.day);
    final targetDate = DateTime(date.year, date.month, date.day);
    if (targetDate.isBefore(earliestDate)) return 0;

    int count = 0;
    DateTime currentDay = targetDate;
    while (!currentDay.isBefore(earliestDate)) {
      final key = '${currentDay.year}-${currentDay.month.toString().padLeft(2, '0')}-${currentDay.day.toString().padLeft(2, '0')}';
      final report = plan.dayReports[key];

      if (report == null) {
        count++;
      } else if (report.offset == 1 || report.isWaiting) {
        count++;
      } else if (report.hoursWorked > 0) {
        break;
      } else {
        count++;
      }
      currentDay = currentDay.subtract(const Duration(days: 1));
    }
    return count;
  }
}

class SavedFilterPreset {
  final String name;
  final List<String> selectedEventTags;
  final List<String> selectedEventSubTags;
  final List<String> selectedTaskTags;
  final List<String> selectedTaskSubTags;
  final List<int> selectedImportances;
  final List<String> selectedProjectIds;

  SavedFilterPreset({
    required this.name,
    required this.selectedEventTags,
    required this.selectedEventSubTags,
    required this.selectedTaskTags,
    required this.selectedTaskSubTags,
    required this.selectedImportances,
    required this.selectedProjectIds,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'selectedEventTags': selectedEventTags,
    'selectedEventSubTags': selectedEventSubTags,
    'selectedTaskTags': selectedTaskTags,
    'selectedTaskSubTags': selectedTaskSubTags,
    'selectedImportances': selectedImportances,
    'selectedProjectIds': selectedProjectIds,
  };

  factory SavedFilterPreset.fromJson(Map<String, dynamic> json) {
    return SavedFilterPreset(
      name: json['name'] as String,
      selectedEventTags: List<String>.from(json['selectedEventTags'] ?? []),
      selectedEventSubTags: List<String>.from(json['selectedEventSubTags'] ?? []),
      selectedTaskTags: List<String>.from(json['selectedTaskTags'] ?? []),
      selectedTaskSubTags: List<String>.from(json['selectedTaskSubTags'] ?? []),
      selectedImportances: List<int>.from(json['selectedImportances'] ?? []),
      selectedProjectIds: List<String>.from(json['selectedProjectIds'] ?? []),
    );
  }
}
