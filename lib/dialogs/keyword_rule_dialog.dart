import 'package:flutter/material.dart';
import '../models/weekly_matrix_model.dart';
import '../providers/app_state.dart';
import '../utils/id_generator.dart';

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

