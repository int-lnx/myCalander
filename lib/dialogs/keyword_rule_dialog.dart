import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/weekly_matrix_model.dart';
import '../providers/app_state.dart';
import '../utils/id_generator.dart';
import 'record_manager_dialog.dart';

/// Akıllı Kelimeler pop-up yönetim penceresi.
/// Sol menüde yer kaplamadan tüm kuralları arama, ekleme, düzenleme ve silme imkânı verir.
Future<void> showSmartKeywordsManagerDialog(BuildContext context) async {
  final searchCtrl = TextEditingController();
  String searchQuery = '';

  await showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (dialogCtx, setDialogState) {
          return Consumer<AppState>(
            builder: (ctx, appState, _) {
              final isDark = appState.isDarkMode;
              final q = searchQuery.trim().toLowerCase();
              final rules = appState.weeklyKeywordRules.where((r) {
                if (q.isEmpty) return true;
                if (r.keyword.toLowerCase().contains(q)) return true;
                if ((r.linkedTag ?? '').toLowerCase().contains(q)) return true;
                if ((r.linkedSubTag ?? '').toLowerCase().contains(q)) {
                  return true;
                }
                if (r.linkedProjectId != null) {
                  final proj = appState.projects
                      .where((p) => p.id == r.linkedProjectId)
                      .firstOrNull;
                  if (proj != null && proj.title.toLowerCase().contains(q)) {
                    return true;
                  }
                }
                return false;
              }).toList();

              return Dialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 480,
                    maxHeight: 620,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Başlık Barı
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: Colors.purple.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.auto_awesome,
                                color: Colors.purple,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Text(
                                        'Akıllı Kelimeler',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.purple.withValues(
                                            alpha: 0.14,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '${appState.weeklyKeywordRules.length}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.purple,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'Yeni kayıtlarda otomatik kategori, proje & bildirim uygular',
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
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.purple,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              onPressed: () {
                                showWeeklyKeywordRuleDialog(ctx, appState);
                              },
                              icon: const Icon(Icons.add, size: 16),
                              label: const Text(
                                'Ekle',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              icon: const Icon(Icons.close, size: 20),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              onPressed: () => Navigator.pop(dialogCtx),
                            ),
                          ],
                        ),
                      ),

                      // Arama Kutusu
                      if (appState.weeklyKeywordRules.length > 3)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                          child: SizedBox(
                            height: 36,
                            child: TextField(
                              controller: searchCtrl,
                              style: const TextStyle(fontSize: 13),
                              onChanged: (v) =>
                                  setDialogState(() => searchQuery = v),
                              decoration: InputDecoration(
                                hintText: 'Kelime, kategori veya proje ara...',
                                hintStyle: const TextStyle(fontSize: 12),
                                prefixIcon: const Icon(Icons.search, size: 17),
                                suffixIcon: searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear, size: 15),
                                        onPressed: () {
                                          searchCtrl.clear();
                                          setDialogState(
                                            () => searchQuery = '',
                                          );
                                        },
                                      )
                                    : null,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 10,
                                ),
                                filled: true,
                                fillColor: isDark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : Colors.grey.shade100,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ),

                      const Divider(height: 1),

                      // Kural Listesi
                      Flexible(
                        child: rules.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.auto_awesome_outlined,
                                      size: 36,
                                      color: Colors.purple.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      appState.weeklyKeywordRules.isEmpty
                                          ? 'Henüz akıllı kelime kuralı tanımlanmadı.\nÖrneğin "Canik" kelimesini İş kategorisi ve projesine bağlamak için "Ekle" butonuna basın.'
                                          : 'Aramanızla eşleşen kural bulunamadı.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: isDark
                                            ? Colors.white60
                                            : Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                padding: const EdgeInsets.all(12),
                                itemCount: rules.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (context, idx) {
                                  final rule = rules[idx];
                                  final colVal = appState
                                      .resolveKeywordRuleColor(rule);
                                  final baseCol = Color(colVal);

                                  final List<String> linkParts = [];
                                  if (rule.linkedTag != null &&
                                      rule.linkedTag!.isNotEmpty) {
                                    final sub =
                                        (rule.linkedSubTag != null &&
                                            rule.linkedSubTag!.isNotEmpty)
                                        ? ' / ${rule.linkedSubTag}'
                                        : '';
                                    linkParts.add(
                                      'Kategori: ${rule.linkedTag}$sub',
                                    );
                                  }
                                  if (rule.linkedProjectId != null &&
                                      rule.linkedProjectId!.isNotEmpty) {
                                    final proj = appState.projects
                                        .where(
                                          (p) => p.id == rule.linkedProjectId,
                                        )
                                        .firstOrNull;
                                    if (proj != null) {
                                      linkParts.add('Proje: ${proj.title}');
                                    }
                                  }
                                  final String? linkSubtitle =
                                      linkParts.isNotEmpty
                                      ? linkParts.join(' • ')
                                      : null;

                                  return InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      showWeeklyKeywordRuleDialog(
                                        ctx,
                                        appState,
                                        existingRule: rule,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: baseCol.withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: baseCol.withValues(alpha: 0.7),
                                          width: 1.2,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              color: baseCol,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  rule.keyword,
                                                  style: const TextStyle(
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                if (linkSubtitle != null)
                                                  Text(
                                                    linkSubtitle,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: isDark
                                                          ? Colors.white70
                                                          : Colors.black54,
                                                    ),
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                if (rule.notificationLabel !=
                                                    null)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 2,
                                                        ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .notifications_active,
                                                          size: 11,
                                                          color: Colors
                                                              .blue
                                                              .shade400,
                                                        ),
                                                        const SizedBox(
                                                          width: 3,
                                                        ),
                                                        Text(
                                                          rule.notificationLabel!,
                                                          style: TextStyle(
                                                            fontSize: 10,
                                                            color: isDark
                                                                ? Colors
                                                                      .blue
                                                                      .shade300
                                                                : Colors
                                                                      .blue
                                                                      .shade700,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.tune,
                                              size: 17,
                                              color: Colors.blue,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            tooltip:
                                                'Toplu Yönet (Düzelt / Tekrarla / Sil)',
                                            onPressed: () {
                                              Navigator.pop(dialogCtx);
                                              RecordManagerDialog.show(
                                                context,
                                                initialKeyword: rule.keyword,
                                              );
                                            },
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 17,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            tooltip: 'Düzenle',
                                            onPressed: () {
                                              showWeeklyKeywordRuleDialog(
                                                ctx,
                                                appState,
                                                existingRule: rule,
                                              );
                                            },
                                          ),
                                          IconButton(
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 17,
                                              color: Colors.redAccent,
                                            ),
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            tooltip: 'Sil',
                                            onPressed: () {
                                              appState.deleteWeeklyKeywordRule(
                                                rule.id,
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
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
    },
  );
  searchCtrl.dispose();
}

/// Log girişi sırasında tanımlı Akıllı Kelimeleri öneren yatay şerit.
/// Yazdıkça filtreler; tek dokunuşla başlığı doldurup kuralı uygular.
class SmartKeywordSuggestionBar extends StatelessWidget {
  final AppState appState;
  final String query;
  final String? selectedRuleId;
  final ValueChanged<WeeklyKeywordRule> onSelectRule;
  final EdgeInsetsGeometry padding;

  const SmartKeywordSuggestionBar({
    super.key,
    required this.appState,
    required this.query,
    required this.onSelectRule,
    this.selectedRuleId,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
  });

  static List<WeeklyKeywordRule> filterRules(AppState appState, String query) {
    final all = appState.weeklyKeywordRules;
    if (all.isEmpty) return const [];
    final String raw = query.trim().toLowerCase().replaceAll('\u0307', '');
    if (raw.isEmpty) return all;

    final int colonIdx = raw.indexOf(':');
    final bool hasColon = colonIdx > 0;
    final String q = hasColon ? raw.substring(0, colonIdx).trim() : raw;
    if (q.isEmpty) return all;

    final List<WeeklyKeywordRule> exact = [];
    final List<WeeklyKeywordRule> startsWith = [];
    final List<WeeklyKeywordRule> wordStartsWith = [];
    final List<String> qTokens = q
        .split(RegExp(r'[\s,.;\-_/()]+'))
        .where((s) => s.isNotEmpty)
        .toList();

    for (final rule in all) {
      final kw = rule.keyword.trim().toLowerCase().replaceAll('\u0307', '');
      if (kw.isEmpty) continue;
      if (kw == q) {
        exact.add(rule);
      } else if (hasColon) {
        // ":" yazıldıysa önek tamamlanmıştır; yalnızca tam kelime olarak geçen kuralları göster.
        // Örn: "Al: Market" yazıldığında "Sosyal" (sonu "al" ile bitiyor diye) önerilmez.
        if (AppState.containsWholeKeywordTokens(qTokens, kw)) {
          wordStartsWith.add(rule);
        }
      } else {
        // ":" henüz yazılmadıysa baştan eşleşen veya çok kelimeli kurallarda kelime başıyla eşleşenleri öner.
        // Kelime ortası/sonu alt-metin eşleşmesi (örn: "al" -> "sosyal") yapılmaz.
        if (kw.startsWith(q)) {
          startsWith.add(rule);
        } else {
          final kwWords = kw
              .split(RegExp(r'[\s,.;\-_/()]+'))
              .where((s) => s.isNotEmpty);
          if (kwWords.any((w) => w.startsWith(q))) {
            wordStartsWith.add(rule);
          }
        }
      }
    }
    return [...exact, ...startsWith, ...wordStartsWith];
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = filterRules(appState, query);
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final isDark = appState.isDarkMode;

    return Padding(
      padding: padding,
      child: SizedBox(
        height: 28,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: suggestions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final rule = suggestions[index];
            final col = Color(appState.resolveKeywordRuleColor(rule));
            final bool isSelected = selectedRuleId == rule.id;

            final List<String> metaParts = [];
            if (rule.linkedTag != null && rule.linkedTag!.isNotEmpty) {
              metaParts.add(rule.linkedTag!);
            }
            if (rule.linkedProjectId != null &&
                rule.linkedProjectId!.isNotEmpty) {
              final proj = appState.projects
                  .where((p) => p.id == rule.linkedProjectId)
                  .firstOrNull;
              if (proj != null) metaParts.add(proj.title);
            }
            final String tooltipMsg = metaParts.isEmpty
                ? rule.keyword
                : '${rule.keyword} (${metaParts.join(' • ')})';

            return Tooltip(
              message: tooltipMsg,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelectRule(rule),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? col.withValues(alpha: isDark ? 0.38 : 0.24)
                        : col.withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected ? col : col.withValues(alpha: 0.45),
                      width: isSelected ? 1.4 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: col,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        rule.keyword,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      if (rule.linkedTag != null &&
                          rule.linkedTag!.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Text(
                          '· ${rule.linkedTag}',
                          style: TextStyle(
                            fontSize: 10,
                            color: isDark ? Colors.white60 : Colors.black54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Yeni oluşturulacak etkinlik/görevler için varsayılan kategori, alt kategori,
/// proje, renk ve bildirim kurallarını yöneten pencere.
/// Mevcut / geçmiş kayıtları kesinlikle değiştirmez.
Future<void> showWeeklyKeywordRuleDialog(
  BuildContext context,
  AppState appState, {
  WeeklyKeywordRule? existingRule,
}) async {
  final keywordCtrl = TextEditingController(text: existingRule?.keyword ?? '');
  int selectedColorValue =
      existingRule?.colorValue ?? 0xFF8E24AA; // Varsayılan Mor
  bool useCustomColor =
      existingRule != null &&
      (existingRule.linkedTag == null || existingRule.linkedTag!.isEmpty) &&
      (existingRule.linkedProjectId == null ||
          existingRule.linkedProjectId!.isEmpty);
  String? selectedTag = existingRule?.linkedTag;
  String? selectedSubTag = existingRule?.linkedSubTag;
  String? selectedProjectId = existingRule?.linkedProjectId;
  int? selectedNotificationMinutes = existingRule?.notificationMinutesBefore;

  const List<int> colorPalette = [
    0xFF8E24AA, // Mor (Canik)
    0xFF43A047, // Yeşil (Havuz)
    0xFFFDD835, // Sarı (Sosyal)
    0xFF1E88E5, // Mavi
    0xFFE53935, // Kırmızı
    0xFFFB8C00, // Turuncu
    0xFF00ACC1, // Turkuaz
    0xFFD81B60, // Pembe
    0xFF3949AB, // İndigo
    0xFF00897B, // Teal
    0xFF6D4C41, // Kahverengi
    0xFF546E7A, // Mavi Gri
    0xFF7CB342, // Açık Yeşil
    0xFFF4511E, // Koyu Turuncu
    0xFF5E35B1, // Koyu Mor
    0xFFC0CA33, // Lime
  ];

  final allTags = <String>{
    ...appState.eventTags,
    ...appState.taskTags,
  }.toList();

  if (selectedTag != null && !allTags.contains(selectedTag)) {
    selectedTag = null;
  }
  if (selectedProjectId != null &&
      !appState.projects.any((p) => p.id == selectedProjectId)) {
    selectedProjectId = null;
  }

  await showDialog(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = appState.isDarkMode;

          // Seçili kategoriye ait alt kategorileri topla
          final List<String> availableSubTags = selectedTag == null
              ? const []
              : <String>{
                  ...(appState.eventSubTags[selectedTag!] ?? const []),
                  ...(appState.taskSubTags[selectedTag!] ?? const []),
                }.toList();
          if (selectedSubTag != null &&
              !availableSubTags.contains(selectedSubTag)) {
            selectedSubTag = null;
          }

          // Önizleme rengi hesapla
          int previewColorValue = selectedColorValue;
          if (!useCustomColor) {
            if (selectedTag != null && selectedTag!.isNotEmpty) {
              previewColorValue =
                  appState.getEventTagColor(selectedTag!) ??
                  appState.getTaskTagColor(selectedTag!) ??
                  selectedColorValue;
            } else if (selectedProjectId != null &&
                selectedProjectId!.isNotEmpty) {
              final proj = appState.projects
                  .where((p) => p.id == selectedProjectId)
                  .firstOrNull;
              if (proj != null) {
                previewColorValue =
                    appState.getEventTagColor(proj.tag) ??
                    appState.getTaskTagColor(proj.tag) ??
                    proj.colorValue;
              }
            }
          }

          final previewColor = Color(previewColorValue);

          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: previewColor.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.auto_awesome,
                    color: previewColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    existingRule == null
                        ? 'Akıllı Kelime Kuralı Ekle'
                        : 'Kelime Kuralını Düzenle',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: keywordCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Anahtar Kelime (Örn: Canik, Havuz, Toplantı)',
                        hintText: 'Başlıkta geçecek kelimeyi yazın...',
                        isDense: true,
                        prefixIcon: const Icon(Icons.key, size: 18),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (_) => setDialogState(() {}),
                    ),
                    const SizedBox(height: 14),

                    // 1. Kategori (Etiket)
                    DropdownButtonFormField<String?>(
                      initialValue: selectedTag,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Varsayılan Kategori (Etiket)',
                        isDense: true,
                        prefixIcon: const Icon(Icons.label_outline, size: 18),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Seçilmedi (Otomatik değiştirme)',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                        ),
                        ...allTags.map((tag) {
                          final tCol = Color(
                            appState.getEventTagColor(tag) ??
                                appState.getTaskTagColor(tag) ??
                                0xFF2196F3,
                          );
                          return DropdownMenuItem<String?>(
                            value: tag,
                            child: Row(
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: tCol,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    tag,
                                    style: const TextStyle(fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedTag = val;
                          selectedSubTag = null;
                          if (val != null) {
                            useCustomColor = false;
                          }
                        });
                      },
                    ),

                    if (availableSubTags.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String?>(
                        initialValue: selectedSubTag,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Varsayılan Alt Kategori (Opsiyonel)',
                          isDense: true,
                          prefixIcon: const Icon(
                            Icons.subdirectory_arrow_right,
                            size: 18,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text(
                              'Alt kategori yok',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey,
                              ),
                            ),
                          ),
                          ...availableSubTags.map(
                            (sub) => DropdownMenuItem<String?>(
                              value: sub,
                              child: Text(
                                sub,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          setDialogState(() {
                            selectedSubTag = val;
                          });
                        },
                      ),
                    ],

                    const SizedBox(height: 12),

                    // 2. Proje Bağlantısı
                    DropdownButtonFormField<String?>(
                      initialValue: selectedProjectId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Varsayılan Proje (Opsiyonel)',
                        isDense: true,
                        prefixIcon: const Icon(
                          Icons.rocket_launch_outlined,
                          size: 18,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Proje bağlantısı yok',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey),
                          ),
                        ),
                        ...appState.projects.map((p) {
                          final pCol = Color(
                            appState.getEventTagColor(p.tag) ??
                                appState.getTaskTagColor(p.tag) ??
                                p.colorValue,
                          );
                          return DropdownMenuItem<String?>(
                            value: p.id,
                            child: Row(
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                    color: pCol,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    p.title,
                                    style: const TextStyle(fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                      onChanged: (val) {
                        setDialogState(() {
                          selectedProjectId = val;
                          if (val != null) {
                            final proj = appState.projects
                                .where((p) => p.id == val)
                                .firstOrNull;
                            if (proj != null &&
                                selectedTag == null &&
                                allTags.contains(proj.tag)) {
                              selectedTag = proj.tag;
                            }
                            useCustomColor = false;
                          }
                        });
                      },
                    ),

                    const SizedBox(height: 12),

                    // 3. Özel Renk Tercihi
                    Row(
                      children: [
                        const Icon(
                          Icons.palette_outlined,
                          size: 16,
                          color: Colors.purple,
                        ),
                        const SizedBox(width: 6),
                        const Expanded(
                          child: Text(
                            'Özel Renk Kullan',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: useCustomColor,
                          onChanged: (val) {
                            setDialogState(() {
                              useCustomColor = val;
                            });
                          },
                        ),
                      ],
                    ),
                    if (useCustomColor) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: colorPalette.map((colVal) {
                          final isSelected = selectedColorValue == colVal;
                          return GestureDetector(
                            onTap: () {
                              setDialogState(() {
                                selectedColorValue = colVal;
                              });
                            },
                            child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Color(colVal),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? (isDark ? Colors.white : Colors.black)
                                      : Colors.transparent,
                                  width: isSelected ? 2.5 : 1,
                                ),
                              ),
                              child: isSelected
                                  ? const Icon(
                                      Icons.check,
                                      size: 16,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          );
                        }).toList(),
                      ),
                    ],

                    const SizedBox(height: 12),
                    // 4. Otomatik Bildirim Ayarı
                    Row(
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          size: 16,
                          color: Colors.blue,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Otomatik Bildirim:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        if (selectedNotificationMinutes != null)
                          Text(
                            WeeklyKeywordRule(
                                  id: '',
                                  keyword: '',
                                  colorValue: 0,
                                  notificationMinutesBefore:
                                      selectedNotificationMinutes,
                                ).notificationLabel ??
                                '',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Colors.blue,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        ChoiceChip(
                          label: const Text(
                            'Kapalı',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == null,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = null,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            'Tam vaktinde',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 0,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 0,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            '15 dk önce',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 15,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 15,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            '30 dk önce',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 30,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 30,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            '1 saat önce',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 60,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 60,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            '2 saat önce',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 120,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 120,
                              );
                            }
                          },
                        ),
                        ChoiceChip(
                          label: const Text(
                            '1 gün önce',
                            style: TextStyle(fontSize: 11),
                          ),
                          selected: selectedNotificationMinutes == 1440,
                          onSelected: (val) {
                            if (val) {
                              setDialogState(
                                () => selectedNotificationMinutes = 1440,
                              );
                            }
                          },
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: previewColor.withValues(
                          alpha: isDark ? 0.2 : 0.1,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: previewColor.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: previewColor,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Sadece yeni eklenecek kayıtları otomatik doldurur; mevcut geçmiş kayıtlarınızı değiştirmez.',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? Colors.white70 : Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (existingRule != null)
                TextButton(
                  onPressed: () {
                    appState.deleteWeeklyKeywordRule(existingRule.id);
                    Navigator.pop(ctx);
                  },
                  child: const Text('Sil', style: TextStyle(color: Colors.red)),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('İptal'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final kw = keywordCtrl.text.trim();
                  if (kw.isEmpty) return;

                  final rule = WeeklyKeywordRule(
                    id: existingRule?.id ?? IdGenerator.generate('kw_$kw'),
                    keyword: kw,
                    colorValue: previewColorValue,
                    linkedProjectId: selectedProjectId,
                    linkedTag: selectedTag,
                    linkedSubTag: selectedSubTag,
                    notificationMinutesBefore: selectedNotificationMinutes,
                  );

                  if (existingRule == null) {
                    appState.addWeeklyKeywordRule(rule);
                  } else {
                    appState.updateWeeklyKeywordRule(rule);
                  }
                  Navigator.pop(ctx);
                },
                child: const Text('Kaydet'),
              ),
            ],
          );
        },
      );
    },
  );
}

