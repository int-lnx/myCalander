import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:reorderables/reorderables.dart';
import '../providers/app_state.dart';
import '../models/note.dart';
import '../utils/id_generator.dart';

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  bool _isExpanded = false;
  bool _isSearching = false;
  String _searchQuery = '';
  String? _selectedTagFilter;
  static const int _maxVisibleTagChips = 6;
  final _searchController = TextEditingController();
  final _titleController = TextEditingController();
  final _contentController = FormattedTextEditingController();
  final _tagController = TextEditingController();
  late final FocusNode _contentFocusNode;

  @override
  void initState() {
    super.initState();
    _contentFocusNode = FocusNode(
      onKeyEvent: (node, event) =>
          _BulletListHelper.handleTabKeyEvent(event, _contentController),
    );
  }
  
  int _selectedColorValue = 0xFFFFFFFF; // Default White
  bool _isPinned = false;
  List<String> _tags = [];

  final List<int> _noteColors = const [
    0xFFFFFFFF, // White
    0xFFF28B82, // Red
    0xFFFBBC04, // Orange
    0xFFFFF475, // Yellow
    0xFFCCFF90, // Green
    0xFFA7FFEB, // Teal
    0xFFCBF0F8, // Blue
    0xFFAECBFA, // Dark Blue
    0xFFD7AEFB, // Purple
    0xFFFDCFE8, // Pink
    0xFFE6C9A8, // Brown
    0xFFE8EAED, // Grey
  ];

  void _applyFormatting(TextEditingController controller, String prefix, String suffix) {
    final text = controller.text;
    final selection = controller.selection;
    if (!selection.isValid) return;

    final start = selection.start;
    final end = selection.end;

    if (start != end) {
      final selectedText = text.substring(start, end);
      final newText = text.replaceRange(start, end, '$prefix$selectedText$suffix');
      controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection(
          baseOffset: start,
          extentOffset: end + prefix.length + suffix.length,
        ),
      );
    } else {
      final newText = text.replaceRange(start, end, '$prefix$suffix');
      controller.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(offset: start + prefix.length),
      );
    }
  }

  static Widget buildFormattedText(String text, TextStyle baseStyle, {int? maxLines, TextOverflow? overflow}) {
    final RegExp exp = RegExp(
      r'(%%%(?!%)[^\n]+?(?<!%)%%%|%%(?!%)[^\n]+?(?<!%)%%|(?<!_)__(?!_)[^\n]+?(?<!_)__(?!_)|~~(?!~)[^\n]+?(?<!~)~~)',
    );
    final List<TextSpan> spans = [];
    int start = 0;

    for (final Match match in exp.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start), style: baseStyle));
      }
      final String matchText = match.group(0)!;
      if (matchText.startsWith('%%%') && matchText.endsWith('%%%') && matchText.length > 6) {
        final inner = matchText.substring(3, matchText.length - 3);
        if (inner.replaceAll('%', '').trim().isNotEmpty) {
          spans.add(TextSpan(
            text: inner,
            style: baseStyle.copyWith(fontWeight: FontWeight.bold, fontStyle: FontStyle.italic),
          ));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('%%') && matchText.endsWith('%%') && matchText.length > 4) {
        final inner = matchText.substring(2, matchText.length - 2);
        if (inner.replaceAll('%', '').trim().isNotEmpty) {
          spans.add(TextSpan(
            text: inner,
            style: baseStyle.copyWith(fontWeight: FontWeight.bold),
          ));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('__') && matchText.endsWith('__') && matchText.length > 4) {
        final inner = matchText.substring(2, matchText.length - 2);
        if (inner.replaceAll('_', '').trim().isNotEmpty) {
          spans.add(TextSpan(
            text: inner,
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('~~') && matchText.endsWith('~~') && matchText.length > 4) {
        final inner = matchText.substring(2, matchText.length - 2);
        if (inner.replaceAll('~', '').trim().isNotEmpty) {
          spans.add(TextSpan(
            text: inner,
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          ));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else {
        spans.add(TextSpan(text: matchText, style: baseStyle));
      }
      start = match.end;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }

    return RichText(
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
      text: TextSpan(children: spans),
    );
  }

  @override
  void dispose() {
    _contentFocusNode.dispose();
    _searchController.dispose();
    _titleController.dispose();
    _contentController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  void _resetInputArea() {
    _titleController.clear();
    _contentController.clear();
    _tagController.clear();
    setState(() {
      _selectedColorValue = 0xFFFFFFFF;
      _isPinned = false;
      _tags = [];
      _isExpanded = false;
    });
  }

  void _saveNote(AppState appState) {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty && content.isEmpty) {
      _resetInputArea();
      return;
    }

    final newNote = Note(
      id: IdGenerator.generate(title.isNotEmpty ? title : 'note'),
      title: title,
      content: content,
      colorValue: _selectedColorValue,
      isPinned: _isPinned,
      tags: List.from(_tags),
    );

    appState.addNote(newNote);
    _resetInputArea();
  }

  void _showColorPickerBottomSheet(BuildContext context, ValueChanged<int> onColorSelected) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Arka Plan Rengi Seç',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _noteColors.length,
                  itemBuilder: (context, index) {
                    final colorVal = _noteColors[index];
                    return GestureDetector(
                      onTap: () {
                        onColorSelected(colorVal);
                        Navigator.pop(context);
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(colorVal),
                          border: Border.all(
                            color: Colors.grey.shade400,
                            width: colorVal == 0xFFFFFFFF ? 1.5 : 0.5,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showTagsDialog(BuildContext context, List<String> currentTags, ValueChanged<List<String>> onTagsUpdated) {
    final tagsList = List<String>.from(currentTags);
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Etiketleri Düzenle'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _tagController,
                            decoration: const InputDecoration(
                              hintText: 'Yeni etiket ekle...',
                              isDense: true,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add, color: Colors.blue),
                          onPressed: () {
                            final text = _tagController.text.trim();
                            if (text.isNotEmpty && !tagsList.contains(text)) {
                              setDialogState(() {
                                tagsList.add(text);
                              });
                              _tagController.clear();
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      children: tagsList.map((tag) {
                        return Chip(
                          label: Text(tag, style: const TextStyle(fontSize: 12)),
                          onDeleted: () {
                            setDialogState(() {
                              tagsList.remove(tag);
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('İptal'),
                ),
                ElevatedButton(
                  onPressed: () {
                    onTagsUpdated(tagsList);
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

  void _editNoteDialog(BuildContext context, AppState appState, Note note) {
    showDialog(
      context: context,
      builder: (ctx) {
        return EditNoteDialog(
          appState: appState,
          note: note,
          noteColors: _noteColors,
          onTagsDialogRequested: (currentTags, onTagsUpdated) {
            _showTagsDialog(context, currentTags, onTagsUpdated);
          },
          onColorPickerRequested: (onColorSelected) {
            _showColorPickerBottomSheet(context, onColorSelected);
          },
        );
      },
    );
  }

  void _showAllTagsFilterPopup(
    BuildContext context,
    List<MapEntry<String, int>> sortedTags,
    int totalNotesCount,
    bool isDark,
  ) {
    final searchCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final q = searchCtrl.text.trim().toLowerCase();
            final visible = q.isEmpty
                ? sortedTags
                : sortedTags
                    .where((e) => e.key.toLowerCase().contains(q))
                    .toList();
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.label_outline, size: 20),
                  const SizedBox(width: 8),
                  Text('Tüm Etiketler (${sortedTags.length})'),
                ],
              ),
              content: SizedBox(
                width: 420,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sortedTags.length > 8) ...[
                      TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setDialogState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Etiket ara...',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.45,
                      ),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: Text('Tümü ($totalNotesCount)'),
                              selected: _selectedTagFilter == null,
                              onSelected: (_) {
                                setState(() => _selectedTagFilter = null);
                                Navigator.pop(ctx);
                              },
                            ),
                            ...visible.map((entry) {
                              final isSel = _selectedTagFilter == entry.key;
                              return ChoiceChip(
                                label: Text('${entry.key} (${entry.value})'),
                                selected: isSel,
                                onSelected: (_) {
                                  setState(() {
                                    _selectedTagFilter = isSel ? null : entry.key;
                                  });
                                  Navigator.pop(ctx);
                                },
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (_selectedTagFilter != null)
                  TextButton(
                    onPressed: () {
                      setState(() => _selectedTagFilter = null);
                      Navigator.pop(ctx);
                    },
                    child: const Text('Filtreyi Temizle'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Kapat'),
                ),
              ],
            );
          },
        );
      },
    ).then((_) => searchCtrl.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final appState = Provider.of<AppState>(context);
    final isDark = appState.isDarkMode;
    final allNotes = appState.notes;

    if (appState.lastFirebaseError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Firebase Hatası: ${appState.lastFirebaseError}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Kapat',
              textColor: Colors.white,
              onPressed: () => appState.clearFirebaseError(),
            ),
          ),
        );
        appState.clearFirebaseError();
      });
    }

    // Tüm notlardan benzersiz etiketleri ve kullanım sayılarını topla (en çok kullanılandan aza)
    final Map<String, int> tagCounts = {};
    for (final note in allNotes) {
      for (final rawTag in note.tags) {
        final t = rawTag.trim();
        if (t.isEmpty) continue;
        tagCounts[t] = (tagCounts[t] ?? 0) + 1;
      }
    }
    final List<MapEntry<String, int>> sortedTags = tagCounts.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        if (cmp != 0) return cmp;
        return a.key.toLowerCase().compareTo(b.key.toLowerCase());
      });
    final String? activeTagFilter =
        (_selectedTagFilter != null && tagCounts.containsKey(_selectedTagFilter))
            ? _selectedTagFilter
            : null;

    final query = _searchQuery.trim().toLowerCase();
    final filteredNotes = allNotes.where((n) {
      if (activeTagFilter != null && !n.tags.contains(activeTagFilter)) {
        return false;
      }
      if (query.isEmpty) return true;
      return n.title.toLowerCase().contains(query) ||
          n.content.toLowerCase().contains(query) ||
          n.tags.any((t) => t.toLowerCase().contains(query));
    }).toList();

    final String sortMode = appState.notesSortMode;
    final bool isTimeSorted = sortMode == 'updated_desc';

    List<Note> sortNoteList(List<Note> list) {
      if (sortMode == 'updated_desc') {
        final copy = List<Note>.from(list);
        copy.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        return copy;
      }
      // 'manual' veya diğer modlar için mevcut liste sırası korunur
      return list;
    }

    final pinnedNotes = sortNoteList(filteredNotes.where((n) => n.isPinned).toList());
    final otherNotes = sortNoteList(filteredNotes.where((n) => !n.isPinned).toList());

    return Scaffold(
      backgroundColor: isDark ? Colors.grey.shade900 : Colors.grey.shade50,
      body: SafeArea(
        child: GestureDetector(
          onTap: () {
            if (_isExpanded) {
              _saveNote(appState);
            }
          },
          child: Column(
            children: [
              if (sortedTags.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: Text(
                                'Tümü (${allNotes.length})',
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: activeTagFilter == null,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onSelected: (_) {
                                setState(() => _selectedTagFilter = null);
                              },
                            ),
                            ...(() {
                              final visibleTags = sortedTags
                                  .take(_maxVisibleTagChips)
                                  .toList();
                              if (activeTagFilter != null &&
                                  !visibleTags
                                      .any((e) => e.key == activeTagFilter)) {
                                final activeEntry = sortedTags.firstWhere(
                                  (e) => e.key == activeTagFilter,
                                );
                                visibleTags.add(activeEntry);
                              }
                              return visibleTags.map((entry) {
                                final isSel = activeTagFilter == entry.key;
                                return Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: ChoiceChip(
                                    label: Text(
                                      '${entry.key} (${entry.value})',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    selected: isSel,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onSelected: (_) {
                                      setState(() {
                                        _selectedTagFilter =
                                            isSel ? null : entry.key;
                                      });
                                    },
                                  ),
                                );
                              });
                            })(),
                            if (sortedTags.length > _maxVisibleTagChips) ...[
                              const SizedBox(width: 6),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.label_outline,
                                  size: 15,
                                ),
                                label: Text(
                                  'Tümü (+${sortedTags.length - _maxVisibleTagChips})',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                onPressed: () => _showAllTagsFilterPopup(
                                  context,
                                  sortedTags,
                                  allNotes.length,
                                  isDark,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
                child: Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 800),
                    decoration: BoxDecoration(
                      color: Color(_selectedColorValue),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 4,
                          offset: Offset(0, 2),
                        )
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isExpanded)
                          Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                                  child: TextField(
                                    controller: _titleController,
                                    enableInteractiveSelection: true,
                                    selectionControls:
                                        materialTextSelectionControls,
                                    contextMenuBuilder: _buildNoteContextMenu,
                                    decoration: const InputDecoration(
                                      hintText: 'Başlık',
                                      border: InputBorder.none,
                                    ),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(_isPinned ? Icons.push_pin : Icons.push_pin_outlined),
                                onPressed: () {
                                  setState(() {
                                    _isPinned = !_isPinned;
                                  });
                                },
                              ),
                            ],
                          ),
                        GestureDetector(
                          onTap: () {
                            if (!_isExpanded && !_isSearching) {
                              setState(() {
                                _isExpanded = true;
                              });
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16.0),
                            child: _isExpanded
                                ? ConstrainedBox(
                                    constraints: const BoxConstraints(maxHeight: 250),
                                    child: Scrollbar(
                                      child: SingleChildScrollView(
                                        child: TextField(
                                          controller: _contentController,
                                          focusNode: _contentFocusNode,
                                          maxLines: null,
                                          keyboardType: TextInputType.multiline,
                                          inputFormatters: [
                                            _BulletListInputFormatter(),
                                          ],
                                          enableInteractiveSelection: true,
                                          selectionControls:
                                              materialTextSelectionControls,
                                          contextMenuBuilder:
                                              _buildNoteContextMenu,
                                          decoration: const InputDecoration(
                                            hintText: 'Not alın...',
                                            border: InputBorder.none,
                                          ),
                                          style: const TextStyle(fontSize: 14),
                                        ),
                                      ),
                                    ),
                                  )
                                : Row(
                                    children: [
                                      Expanded(
                                        child: _isSearching
                                            ? TextField(
                                                controller: _searchController,
                                                autofocus: true,
                                                onChanged: (val) {
                                                  setState(() {
                                                    _searchQuery = val;
                                                  });
                                                },
                                                decoration: const InputDecoration(
                                                  hintText: 'Notlarda ara (başlık, içerik, etiket)...',
                                                  border: InputBorder.none,
                                                  isDense: true,
                                                ),
                                                style: const TextStyle(fontSize: 14),
                                              )
                                            : const Padding(
                                                padding: EdgeInsets.symmetric(vertical: 14.0),
                                                child: Text(
                                                  'Not alın...',
                                                  style: TextStyle(
                                                    color: Colors.grey,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                              ),
                                      ),
                                      IconButton(
                                        tooltip: _isSearching ? 'Aramayı Kapat' : 'Notlarda Ara',
                                        icon: Icon(
                                          _isSearching ? Icons.close : Icons.search,
                                          color: _isSearching ? Colors.red : Colors.grey.shade600,
                                          size: 22,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _isSearching = !_isSearching;
                                            if (!_isSearching) {
                                              _searchController.clear();
                                              _searchQuery = '';
                                            }
                                          });
                                        },
                                      ),
                                      PopupMenuButton<String>(
                                        tooltip: isTimeSorted
                                            ? 'Sıralama: Son Değişiklik'
                                            : 'Sıralama: Manuel Sıra',
                                        initialValue: sortMode,
                                        icon: Icon(
                                          isTimeSorted ? Icons.schedule : Icons.drag_indicator,
                                          color: isTimeSorted ? Colors.blue.shade600 : Colors.grey.shade600,
                                          size: 21,
                                        ),
                                        onSelected: (val) {
                                          appState.setNotesSortMode(val);
                                        },
                                        itemBuilder: (ctx) => [
                                          PopupMenuItem<String>(
                                            value: 'updated_desc',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.schedule,
                                                  size: 18,
                                                  color: sortMode == 'updated_desc' ? Colors.blue : Colors.grey,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'Zamana Göre (Son Değişiklik)',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: sortMode == 'updated_desc'
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          PopupMenuItem<String>(
                                            value: 'manual',
                                            child: Row(
                                              children: [
                                                Icon(
                                                  Icons.drag_indicator,
                                                  size: 18,
                                                  color: sortMode == 'manual' ? Colors.blue : Colors.grey,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'Varsayılan (Manuel Sıra)',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: sortMode == 'manual'
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        if (_isExpanded) ...[
                          if (_tags.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Wrap(
                                  spacing: 6,
                                  children: _tags.map((tag) => Chip(
                                    label: Text(tag, style: const TextStyle(fontSize: 10)),
                                    padding: EdgeInsets.zero,
                                    onDeleted: () {
                                      setState(() {
                                        _tags.remove(tag);
                                      });
                                    },
                                  )).toList(),
                                ),
                              ),
                            ),
                          const Divider(height: 1),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.format_bold, size: 20),
                                      tooltip: 'Kalın (%%yazı%%)',
                                      onPressed: () => _applyFormatting(_contentController, '%%', '%%'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.format_italic, size: 20),
                                      tooltip: 'İtalik (__yazı__)',
                                      onPressed: () => _applyFormatting(_contentController, '__', '__'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.format_strikethrough, size: 20),
                                      onPressed: () => _applyFormatting(_contentController, '~~', '~~'),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.format_list_bulleted, size: 20),
                                      tooltip: 'Madde Başlığı (Tab ile alt madde)',
                                      onPressed: () => _BulletListHelper.toggleBullet(_contentController),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.format_indent_increase, size: 20),
                                      tooltip: 'Alt Maddeye İlerlet (Tab)',
                                      onPressed: () => _BulletListHelper.indentLines(_contentController, increase: true),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.format_indent_decrease, size: 20),
                                      tooltip: 'Üst Maddeye Geri Al (Shift+Tab)',
                                      onPressed: () => _BulletListHelper.indentLines(_contentController, increase: false),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.palette_outlined, size: 20),
                                      onPressed: () {
                                        _showColorPickerBottomSheet(context, (color) {
                                          setState(() {
                                            _selectedColorValue = color;
                                          });
                                        });
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.label_outline, size: 20),
                                      onPressed: () {
                                        _showTagsDialog(context, _tags, (updatedTags) {
                                          setState(() {
                                            _tags = updatedTags;
                                          });
                                        });
                                      },
                                    ),
                                  ],
                                ),
                                TextButton(
                                  onPressed: () => _saveNote(appState),
                                  child: const Text('Kapat', style: TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: allNotes.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.lightbulb_outline, size: 80, color: isDark ? Colors.grey.shade700 : Colors.grey.shade300),
                            const SizedBox(height: 16),
                            const Text(
                              'Burada eklediğiniz notlar görünecektir',
                              style: TextStyle(color: Colors.grey, fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final double horizontalPadding = 16.0;
                          final double availableWidth = constraints.maxWidth - (horizontalPadding * 2);
                          
                          // Sütun sayısı ve kart genişliği hesabı:
                          // Mobilde (< 600px): 2 sütun
                          // Tablette (600px - 950px): 3 sütun
                          // Küçük masaüstünde (950px - 1250px): 4 sütun
                          // Geniş masaüstünde (>= 1250px): 5 sütun
                          final int crossAxisCount = availableWidth < 600
                              ? 2
                              : (availableWidth < 950
                                  ? 3
                                  : (availableWidth < 1250 ? 4 : 5));

                          const double spacing = 12.0;
                          final double totalSpacing = spacing * (crossAxisCount - 1);
                          final double cardWidth = (availableWidth - totalSpacing) / crossAxisCount;
                          final double cardHeight = (cardWidth * 1.15).clamp(210.0, 310.0);

                          Widget buildNoteItem(Note note) {
                            return SizedBox(
                              key: ValueKey(note.id),
                              width: cardWidth,
                              height: cardHeight,
                              child: NoteCard(
                                appState: appState,
                                note: note,
                                isDarkTheme: isDark,
                                onTap: () => _editNoteDialog(context, appState, note),
                              ),
                            );
                          }

                          return SingleChildScrollView(
                            padding: EdgeInsets.all(horizontalPadding),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                    if (pinnedNotes.isNotEmpty) ...[
                                      const Padding(
                                        padding: EdgeInsets.only(left: 8.0, bottom: 8.0),
                                        child: Text(
                                          'SABİTLENDİ',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.grey,
                                            letterSpacing: 1.2,
                                          ),
                                        ),
                                      ),
                                      (query.isNotEmpty || isTimeSorted)
                                          ? Wrap(
                                              spacing: 12,
                                              runSpacing: 12,
                                              children: pinnedNotes.map(buildNoteItem).toList(),
                                            )
                                          : ReorderableWrap(
                                              spacing: 12,
                                              runSpacing: 12,
                                              needsLongPressDraggable: true,
                                              onReorder: (oldIndex, newIndex) {
                                                final updatedPinned = List<Note>.from(pinnedNotes);
                                                final movedItem = updatedPinned.removeAt(oldIndex);
                                                updatedPinned.insert(newIndex, movedItem);

                                                // Recombine with non-pinned notes and persist
                                                final newAllNotes = <Note>[
                                                  ...updatedPinned,
                                                  ...allNotes.where((n) => !n.isPinned),
                                                ];
                                                appState.reorderNotes(newAllNotes);
                                              },
                                              children: pinnedNotes.map(buildNoteItem).toList(),
                                            ),
                                      const SizedBox(height: 24),
                                    ],
                                    if (otherNotes.isNotEmpty) ...[
                                      if (pinnedNotes.isNotEmpty)
                                        const Padding(
                                          padding: EdgeInsets.only(left: 8.0, bottom: 8.0),
                                          child: Text(
                                            'DİĞER',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.grey,
                                              letterSpacing: 1.2,
                                            ),
                                          ),
                                        ),
                                      (query.isNotEmpty || isTimeSorted)
                                          ? Wrap(
                                              spacing: 12,
                                              runSpacing: 12,
                                              children: otherNotes.map(buildNoteItem).toList(),
                                            )
                                          : ReorderableWrap(
                                              spacing: 12,
                                              runSpacing: 12,
                                              needsLongPressDraggable: true,
                                              onReorder: (oldIndex, newIndex) {
                                                final updatedOther = List<Note>.from(otherNotes);
                                                final movedItem = updatedOther.removeAt(oldIndex);
                                                updatedOther.insert(newIndex, movedItem);

                                                // Recombine with pinned notes and persist
                                                final newAllNotes = <Note>[
                                                  ...allNotes.where((n) => n.isPinned),
                                                  ...updatedOther,
                                                ];
                                                appState.reorderNotes(newAllNotes);
                                              },
                                              children: otherNotes.map(buildNoteItem).toList(),
                                            ),
                                    ],
                                  ],
                                ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NoteCard extends StatefulWidget {
  final AppState appState;
  final Note note;
  final bool isDarkTheme;
  final VoidCallback onTap;

  const NoteCard({
    super.key,
    required this.appState,
    required this.note,
    required this.isDarkTheme,
    required this.onTap,
  });

  @override
  State<NoteCard> createState() => _NoteCardState();
}

class _NoteCardState extends State<NoteCard> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final isNoteDark = Color(note.colorValue).computeLuminance() < 0.5;
    final cardColor = Color(note.colorValue);

    return Card(
      elevation: 1.5,
      color: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: widget.isDarkTheme ? Colors.grey.shade800 : Colors.grey.shade300,
          width: note.colorValue == 0xFFFFFFFF ? 1.0 : 0.0,
        ),
      ),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      note.title,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: isNoteDark ? Colors.white : Colors.black87,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () {
                      widget.appState.updateNote(note.copyWith(isPinned: !note.isPinned));
                    },
                    child: Icon(
                      note.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                      size: 16,
                      color: isNoteDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                ],
              ),
              if (note.title.isNotEmpty && note.content.isNotEmpty)
                const SizedBox(height: 8),
              if (note.content.isNotEmpty)
                Expanded(
                  child: ClipRect(
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.topLeft,
                      child: _NotesScreenState.buildFormattedText(
                        note.content,
                        TextStyle(
                          fontSize: 12,
                          color: isNoteDark ? Colors.white70 : Colors.black87,
                        ),
                        maxLines: 8,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              if (note.tags.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: note.tags.map((tag) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isNoteDark ? Colors.white10 : Colors.black12,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: isNoteDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BulletListHelper {
  static const List<String> symbols = ['•', '◦', '▪', '▫'];
  static const String indentUnit = '    ';
  static final RegExp bulletLineRegex = RegExp(r'^([ \t]*)([•◦▪▫])( )?');

  static String symbolForLevel(int level) => symbols[level % symbols.length];

  static int levelFromIndent(String indent) {
    final expanded = indent.replaceAll('\t', indentUnit);
    return (expanded.length / indentUnit.length).floor();
  }

  static KeyEventResult handleTabKeyEvent(
    KeyEvent event,
    TextEditingController controller,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.tab) {
      return KeyEventResult.ignored;
    }
    final bool isShift = HardwareKeyboard.instance.isShiftPressed;
    indentLines(controller, increase: !isShift);
    return KeyEventResult.handled;
  }

  static void toggleBullet(TextEditingController controller) {
    final text = controller.text;
    final sel = controller.selection;
    final int selStart = sel.isValid ? sel.start : text.length;
    final int selEnd = sel.isValid ? sel.end : text.length;

    final int lineStart =
        selStart == 0 ? 0 : text.lastIndexOf('\n', selStart - 1) + 1;
    int lineEnd = text.indexOf('\n', selEnd);
    if (lineEnd == -1) lineEnd = text.length;

    final block = text.substring(lineStart, lineEnd);
    final lines = block.split('\n');

    final nonEmptyLines = lines.where((l) => l.trim().isNotEmpty).toList();
    final bool allBulleted = lines.length == 1
        ? bulletLineRegex.hasMatch(lines.first)
        : (nonEmptyLines.isNotEmpty &&
            nonEmptyLines.every((l) => bulletLineRegex.hasMatch(l)));

    final List<String> updatedLines = [];
    int firstLineDelta = 0;
    int totalDelta = 0;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      String nextLine;
      if (allBulleted) {
        final m = bulletLineRegex.firstMatch(line);
        nextLine = m != null ? line.substring(m.end) : line;
      } else {
        if (bulletLineRegex.hasMatch(line)) {
          nextLine = line;
        } else {
          nextLine = '${symbols[0]} $line';
        }
      }
      final delta = nextLine.length - line.length;
      if (i == 0) firstLineDelta = delta;
      totalDelta += delta;
      updatedLines.add(nextLine);
    }

    final newBlock = updatedLines.join('\n');
    final newText = text.replaceRange(lineStart, lineEnd, newBlock);
    final int newBase = (selStart + firstLineDelta).clamp(lineStart, newText.length);
    final int newExtent = (selEnd + totalDelta).clamp(lineStart, newText.length);

    controller.value = TextEditingValue(
      text: newText,
      selection: selStart == selEnd
          ? TextSelection.collapsed(offset: newExtent)
          : TextSelection(baseOffset: newBase, extentOffset: newExtent),
    );
  }

  static void indentLines(
    TextEditingController controller, {
    required bool increase,
  }) {
    final text = controller.text;
    final sel = controller.selection;
    final int selStart = sel.isValid ? sel.start : text.length;
    final int selEnd = sel.isValid ? sel.end : text.length;

    final int lineStart =
        selStart == 0 ? 0 : text.lastIndexOf('\n', selStart - 1) + 1;
    int lineEnd = text.indexOf('\n', selEnd);
    if (lineEnd == -1) lineEnd = text.length;

    final block = text.substring(lineStart, lineEnd);
    final lines = block.split('\n');

    final List<String> updatedLines = [];
    int firstLineDelta = 0;
    int totalDelta = 0;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      String nextLine = line;
      final m = bulletLineRegex.firstMatch(line);
      if (m != null) {
        final currentLevel = levelFromIndent(m.group(1)!);
        final nextLevel = increase
            ? (currentLevel + 1).clamp(0, 6)
            : (currentLevel - 1).clamp(0, 6);
        final rest = line.substring(m.end);
        nextLine = '${indentUnit * nextLevel}${symbolForLevel(nextLevel)} $rest';
      } else if (increase) {
        nextLine = '$indentUnit$line';
      } else {
        if (line.startsWith(indentUnit)) {
          nextLine = line.substring(indentUnit.length);
        } else if (line.startsWith('\t')) {
          nextLine = line.substring(1);
        } else {
          int spaces = 0;
          while (spaces < indentUnit.length &&
              spaces < line.length &&
              line[spaces] == ' ') {
            spaces++;
          }
          if (spaces > 0) {
            nextLine = line.substring(spaces);
          }
        }
      }
      final delta = nextLine.length - line.length;
      if (i == 0) firstLineDelta = delta;
      totalDelta += delta;
      updatedLines.add(nextLine);
    }

    final newBlock = updatedLines.join('\n');
    final newText = text.replaceRange(lineStart, lineEnd, newBlock);
    final int newBase = (selStart + firstLineDelta).clamp(lineStart, newText.length);
    final int newExtent = (selEnd + totalDelta).clamp(lineStart, newText.length);

    controller.value = TextEditingValue(
      text: newText,
      selection: selStart == selEnd
          ? TextSelection.collapsed(offset: newExtent)
          : TextSelection(baseOffset: newBase, extentOffset: newExtent),
    );
  }
}

class _BulletListInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    // Yalnızca tek bir Enter (\n) eklenmesini yakala
    if (newValue.text.length != oldValue.text.length + 1) {
      return newValue;
    }
    final int insertPos = oldValue.selection.start;
    if (!oldValue.selection.isCollapsed ||
        insertPos < 0 ||
        insertPos >= newValue.text.length ||
        newValue.text[insertPos] != '\n') {
      return newValue;
    }

    final int prevLineStart = insertPos == 0
        ? 0
        : oldValue.text.lastIndexOf('\n', insertPos - 1) + 1;
    final String prevLine = oldValue.text.substring(prevLineStart, insertPos);
    final m = _BulletListHelper.bulletLineRegex.firstMatch(prevLine);
    if (m == null) {
      return newValue;
    }

    final String indent = m.group(1)!;
    final String sym = m.group(2)!;
    final String rest = prevLine.substring(m.end);

    if (rest.trim().isEmpty) {
      // Boş madde satırında Enter: alt seviyedeyse bir seviye geri al, seviye 0 ise maddeden çık
      final int level = _BulletListHelper.levelFromIndent(indent);
      if (level > 0) {
        final String replacement =
            '${_BulletListHelper.indentUnit * (level - 1)}${_BulletListHelper.symbolForLevel(level - 1)} ';
        final String updatedText = newValue.text.replaceRange(
          prevLineStart,
          insertPos + 1,
          replacement,
        );
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(
            offset: prevLineStart + replacement.length,
          ),
        );
      } else {
        final String updatedText = newValue.text.replaceRange(
          prevLineStart,
          insertPos + 1,
          '',
        );
        return TextEditingValue(
          text: updatedText,
          selection: TextSelection.collapsed(offset: prevLineStart),
        );
      }
    }

    // Dolu madde satırında Enter: aynı girinti ve sembolle yeni madde başlat
    final String nextPrefix = '$indent$sym ';
    final String updatedText = newValue.text.replaceRange(
      insertPos + 1,
      insertPos + 1,
      nextPrefix,
    );
    return TextEditingValue(
      text: updatedText,
      selection: TextSelection.collapsed(
        offset: insertPos + 1 + nextPrefix.length,
      ),
    );
  }
}

Widget _buildNoteContextMenu(
  BuildContext context,
  EditableTextState editableTextState,
) {
  return AdaptiveTextSelectionToolbar.buttonItems(
    anchors: editableTextState.contextMenuAnchors,
    buttonItems: editableTextState.contextMenuButtonItems,
  );
}

class EditNoteDialog extends StatefulWidget {
  final AppState appState;
  final Note note;
  final List<int> noteColors;
  final void Function(List<String> currentTags, ValueChanged<List<String>> onTagsUpdated) onTagsDialogRequested;
  final void Function(ValueChanged<int> onColorSelected) onColorPickerRequested;

  const EditNoteDialog({
    super.key,
    required this.appState,
    required this.note,
    required this.noteColors,
    required this.onTagsDialogRequested,
    required this.onColorPickerRequested,
  });

  @override
  State<EditNoteDialog> createState() => _EditNoteDialogState();
}

class _EditNoteDialogState extends State<EditNoteDialog> {
  late TextEditingController _titleController;
  late FormattedTextEditingController _contentController;
  late FocusNode _contentFocusNode;
  late int _colorValue;
  late bool _isPinned;
  late List<String> _tags;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note.title);
    _contentController = FormattedTextEditingController(text: widget.note.content);
    _contentFocusNode = FocusNode(
      onKeyEvent: (node, event) =>
          _BulletListHelper.handleTabKeyEvent(event, _contentController),
    );
    _colorValue = widget.note.colorValue;
    _isPinned = widget.note.isPinned;
    _tags = List.from(widget.note.tags);
  }

  @override
  void dispose() {
    _contentFocusNode.dispose();
    _titleController.dispose();
    _contentController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNoteDark = Color(_colorValue).computeLuminance() < 0.5;
    return AlertDialog(
      backgroundColor: Color(_colorValue),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _titleController,
              enableInteractiveSelection: true,
              selectionControls: materialTextSelectionControls,
              contextMenuBuilder: _buildNoteContextMenu,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 18,
                color: isNoteDark ? Colors.white : Colors.black87,
              ),
              decoration: InputDecoration(
                hintText: 'Başlık',
                border: InputBorder.none,
                hintStyle: TextStyle(
                  color: isNoteDark ? Colors.white70 : Colors.black45,
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              _isPinned ? Icons.push_pin : Icons.push_pin_outlined,
              color: isNoteDark ? Colors.white : Colors.black87,
            ),
            onPressed: () {
              setState(() {
                _isPinned = !_isPinned;
              });
            },
          ),
        ],
      ),
      content: Container(
        width: double.maxFinite,
        constraints: BoxConstraints(
          maxWidth: 750,
          maxHeight: MediaQuery.of(context).size.height * 0.45,
        ),
        child: Scrollbar(
          controller: _scrollController,
          thumbVisibility: true,
          trackVisibility: true,
          thickness: 6,
          radius: const Radius.circular(3),
          child: SingleChildScrollView(
            controller: _scrollController,
            child: Padding(
              padding: const EdgeInsets.only(right: 12.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _contentController,
                    focusNode: _contentFocusNode,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    inputFormatters: [
                      _BulletListInputFormatter(),
                    ],
                    enableInteractiveSelection: true,
                    selectionControls: materialTextSelectionControls,
                    contextMenuBuilder: _buildNoteContextMenu,
                    style: TextStyle(
                      fontSize: 14,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Not alın...',
                      border: InputBorder.none,
                      hintStyle: TextStyle(
                        color: isNoteDark ? Colors.white60 : Colors.black45,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_tags.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: _tags.map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: isNoteDark ? Colors.white10 : Colors.black12,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              fontSize: 10,
                              color: isNoteDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      actions: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_bold,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    onPressed: () {
                      final text = _contentController.text;
                      final selection = _contentController.selection;
                      if (!selection.isValid) return;
                      final start = selection.start;
                      final end = selection.end;
                      if (start != end) {
                        final selectedText = text.substring(start, end);
                        final newText = text.replaceRange(start, end, '**$selectedText**');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection(baseOffset: start, extentOffset: end + 4),
                        );
                      } else {
                        final newText = text.replaceRange(start, end, '****');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection.collapsed(offset: start + 2),
                        );
                      }
                    },
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_italic,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    onPressed: () {
                      final text = _contentController.text;
                      final selection = _contentController.selection;
                      if (!selection.isValid) return;
                      final start = selection.start;
                      final end = selection.end;
                      if (start != end) {
                        final selectedText = text.substring(start, end);
                        final newText = text.replaceRange(start, end, '*$selectedText*');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection(baseOffset: start, extentOffset: end + 2),
                        );
                      } else {
                        final newText = text.replaceRange(start, end, '**');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection.collapsed(offset: start + 1),
                        );
                      }
                    },
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_strikethrough,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    onPressed: () {
                      final text = _contentController.text;
                      final selection = _contentController.selection;
                      if (!selection.isValid) return;
                      final start = selection.start;
                      final end = selection.end;
                      if (start != end) {
                        final selectedText = text.substring(start, end);
                        final newText = text.replaceRange(start, end, '~~$selectedText~~');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection(baseOffset: start, extentOffset: end + 4),
                        );
                      } else {
                        final newText = text.replaceRange(start, end, '~~~~');
                        _contentController.value = TextEditingValue(
                          text: newText,
                          selection: TextSelection.collapsed(offset: start + 2),
                        );
                      }
                    },
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_list_bulleted,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    tooltip: 'Madde Başlığı (Tab ile alt madde)',
                    onPressed: () =>
                        _BulletListHelper.toggleBullet(_contentController),
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_indent_increase,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    tooltip: 'Alt Maddeye İlerlet (Tab)',
                    onPressed: () => _BulletListHelper.indentLines(
                      _contentController,
                      increase: true,
                    ),
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.format_indent_decrease,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    tooltip: 'Üst Maddeye Geri Al (Shift+Tab)',
                    onPressed: () => _BulletListHelper.indentLines(
                      _contentController,
                      increase: false,
                    ),
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.palette_outlined,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    onPressed: () {
                      widget.onColorPickerRequested((color) {
                        setState(() {
                          _colorValue = color;
                        });
                      });
                    },
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      Icons.label_outline,
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      size: 20,
                    ),
                    onPressed: () {
                      widget.onTagsDialogRequested(_tags, (updatedTags) {
                        setState(() {
                          _tags = updatedTags;
                        });
                      });
                    },
                  ),
                  IconButton(
                    padding: const EdgeInsets.all(8),
                    constraints: const BoxConstraints(),
                    icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                    onPressed: () {
                      widget.appState.deleteNote(widget.note.id);
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'İptal',
                    style: TextStyle(
                      color: isNoteDark ? Colors.white70 : Colors.black87,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    final updatedNote = widget.note.copyWith(
                      title: _titleController.text.trim(),
                      content: _contentController.text.trim(),
                      colorValue: _colorValue,
                      isPinned: _isPinned,
                      tags: _tags,
                    );
                    widget.appState.updateNote(updatedNote);
                    Navigator.pop(context);
                  },
                  child: const Text('Kaydet', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class FormattedTextEditingController extends TextEditingController {
  FormattedTextEditingController({super.text});

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final baseStyle = style ?? const TextStyle();
    final RegExp exp = RegExp(
      r'(%%%(?!%)[^\n]+?(?<!%)%%%|%%(?!%)[^\n]+?(?<!%)%%|(?<!_)__(?!_)[^\n]+?(?<!_)__(?!_)|~~(?!~)[^\n]+?(?<!~)~~)',
    );
    final List<TextSpan> spans = [];
    int start = 0;

    for (final Match match in exp.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start), style: baseStyle));
      }
      final String matchText = match.group(0)!;
      if (matchText.startsWith('%%%') && matchText.endsWith('%%%') && matchText.length > 6) {
        final innerText = matchText.substring(3, matchText.length - 3);
        if (innerText.replaceAll('%', '').trim().isNotEmpty) {
          spans.add(TextSpan(text: '%%%', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
          spans.add(TextSpan(
            text: innerText,
            style: baseStyle.copyWith(fontWeight: FontWeight.bold, fontStyle: FontStyle.italic),
          ));
          spans.add(TextSpan(text: '%%%', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('%%') && matchText.endsWith('%%') && matchText.length > 4) {
        final innerText = matchText.substring(2, matchText.length - 2);
        if (innerText.replaceAll('%', '').trim().isNotEmpty) {
          spans.add(TextSpan(text: '%%', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
          spans.add(TextSpan(
            text: innerText,
            style: baseStyle.copyWith(fontWeight: FontWeight.bold),
          ));
          spans.add(TextSpan(text: '%%', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('__') && matchText.endsWith('__') && matchText.length > 4) {
        final innerText = matchText.substring(2, matchText.length - 2);
        if (innerText.replaceAll('_', '').trim().isNotEmpty) {
          spans.add(TextSpan(text: '__', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
          spans.add(TextSpan(
            text: innerText,
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ));
          spans.add(TextSpan(text: '__', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else if (matchText.startsWith('~~') && matchText.endsWith('~~') && matchText.length > 4) {
        final innerText = matchText.substring(2, matchText.length - 2);
        if (innerText.replaceAll('~', '').trim().isNotEmpty) {
          spans.add(TextSpan(text: '~~', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
          spans.add(TextSpan(
            text: innerText,
            style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
          ));
          spans.add(TextSpan(text: '~~', style: baseStyle.copyWith(color: Colors.transparent, fontSize: 0.1)));
        } else {
          spans.add(TextSpan(text: matchText, style: baseStyle));
        }
      } else {
        spans.add(TextSpan(text: matchText, style: baseStyle));
      }
      start = match.end;
    }

    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }

    return TextSpan(children: spans);
  }
}

