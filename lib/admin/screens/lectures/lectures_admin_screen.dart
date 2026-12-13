import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/formatters.dart';
import '../../../models/category_model.dart';
import '../../../models/lecture_model.dart';
import '../../../models/sheikh_model.dart';
import '../../../providers/content_providers.dart';
import '../../../providers/firebase_service_provider.dart';
import '../../admin_theme.dart';
import '../../providers/admin_providers.dart';
import '../widgets/admin_page.dart';
import '../widgets/admin_table.dart';
import 'lecture_editor_dialog.dart';

/// Scholar-first lecture management. Selecting a scholar scopes the Firestore
/// query before results are grouped by category, so admins never need to scan a
/// single unbounded list of every lecture in the catalogue.
class LecturesAdminScreen extends ConsumerStatefulWidget {
  const LecturesAdminScreen({super.key});

  @override
  ConsumerState<LecturesAdminScreen> createState() =>
      _LecturesAdminScreenState();
}

class _LecturesAdminScreenState extends ConsumerState<LecturesAdminScreen> {
  String? _selectedSheikhId;
  String? _selectedCategory;
  String _scholarQuery = '';
  String _lectureQuery = '';
  List<LectureModel> _lectures = const [];
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  Future<void> _selectScholar(String id) async {
    if (_selectedSheikhId == id) return;
    setState(() {
      _selectedSheikhId = id;
      _selectedCategory = null;
      _lectureQuery = '';
    });
    await _load(reset: true);
  }

  Future<void> _selectCategory(String? category) async {
    if (_selectedCategory == category) return;
    setState(() {
      _selectedCategory = category;
      _lectureQuery = '';
    });
    await _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    final sheikhId = _selectedSheikhId;
    if (sheikhId == null) return;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _lectures = const [];
        _cursor = null;
        _hasMore = false;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }

    try {
      final page = await ref.read(firebaseServiceProvider).getLecturesBySheikh(
            sheikhId,
            category: _selectedCategory,
            startAfter: reset ? null : _cursor,
            pageSize: 30,
          );
      if (!mounted || _selectedSheikhId != sheikhId) return;
      setState(() {
        _lectures = reset ? page.items : [..._lectures, ...page.items];
        _cursor = page.lastDoc;
        _hasMore = page.hasMore;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _edit(BuildContext context, {LectureModel? lecture}) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => LectureEditorDialog(existing: lecture),
    );
    if (changed == true && mounted) await _load(reset: true);
  }

  Future<void> _delete(LectureModel lecture) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete lecture?'),
        content: Text(
          'Delete “${lecture.title}” by ${lecture.sheikhName}? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AdminTheme.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(adminServiceProvider).deleteLecture(lecture.id);
    ref.invalidate(latestLecturesProvider);
    if (mounted) await _load(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    final sheikhsAsync = ref.watch(sheikhsProvider);
    final categories =
        ref.watch(categoriesProvider).asData?.value ?? const <CategoryModel>[];

    return AdminPage(
      title: 'Lecture library',
      subtitle:
          'Choose a scholar, narrow by category, then edit the exact upload.',
      action: FilledButton.icon(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.cloud_upload_outlined, size: 20),
        label: const Text('Upload lecture'),
      ),
      child: sheikhsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load scholars: $e')),
        data: (sheikhs) {
          if (sheikhs.isEmpty) {
            return const _EmptyState(
              icon: Icons.person_add_alt_1_outlined,
              title: 'Add a scholar first',
              body: 'Lectures are organised under their scholar.',
            );
          }
          final selected =
              sheikhs.where((s) => s.id == _selectedSheikhId).firstOrNull;
          return LayoutBuilder(
            builder: (context, constraints) {
              final scholars = _ScholarPane(
                sheikhs: sheikhs,
                selectedId: _selectedSheikhId,
                query: _scholarQuery,
                onQueryChanged: (value) =>
                    setState(() => _scholarQuery = value),
                onSelected: _selectScholar,
              );
              final detail = _buildDetail(
                selected: selected,
                categories: categories,
              );
              if (constraints.maxWidth < 900) {
                return Column(
                  children: [
                    SizedBox(height: 230, child: scholars),
                    const SizedBox(height: AdminTheme.space4),
                    Expanded(child: detail),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 300, child: scholars),
                  const SizedBox(width: AdminTheme.space5),
                  Expanded(child: detail),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildDetail({
    required SheikhModel? selected,
    required List<CategoryModel> categories,
  }) {
    if (selected == null) {
      return DecoratedBox(
        decoration: AdminTheme.card,
        child: const _EmptyState(
          icon: Icons.account_circle_outlined,
          title: 'Choose a scholar',
          body: 'Their uploads will appear here, grouped by category.',
        ),
      );
    }

    final categoryNames = {for (final c in categories) c.id: c.name};
    final query = _lectureQuery.trim().toLowerCase();
    final visible = query.isEmpty
        ? _lectures
        : _lectures.where((lecture) {
            return lecture.title.toLowerCase().contains(query) ||
                lecture.album.toLowerCase().contains(query);
          }).toList();

    return Container(
      decoration: AdminTheme.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _ScholarHeader(
            scholar: selected,
            loadedCount: _lectures.length,
            category: _selectedCategory == null
                ? 'All categories'
                : categoryNames[_selectedCategory] ??
                    Formatters.titleCase(_selectedCategory!),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AdminTheme.space5,
              AdminTheme.space4,
              AdminTheme.space5,
              AdminTheme.space3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CategoryFilters(
                  categories: categories,
                  selected: _selectedCategory,
                  onSelected: _selectCategory,
                ),
                const SizedBox(height: AdminTheme.space3),
                TextField(
                  onChanged: (value) => setState(() => _lectureQuery = value),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 20),
                    hintText: 'Search loaded titles or album names',
                    suffixIcon: Tooltip(
                      message: 'Search applies to the pages loaded below',
                      child: Icon(Icons.info_outline, size: 18),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? _LoadError(
                        message: _error!,
                        onRetry: () => _load(reset: true),
                      )
                    : visible.isEmpty
                        ? _EmptyState(
                            icon: query.isEmpty
                                ? Icons.library_music_outlined
                                : Icons.search_off_outlined,
                            title: query.isEmpty
                                ? 'No lectures in this category'
                                : 'No loaded lecture matches',
                            body: query.isEmpty
                                ? 'Upload a lecture or choose another category.'
                                : 'Clear the search or load more pages.',
                          )
                        : _GroupedLectureList(
                            lectures: visible,
                            categoryNames: categoryNames,
                            groupByCategory: _selectedCategory == null,
                            hasMore: _hasMore,
                            loadingMore: _loadingMore,
                            onLoadMore: () => _load(reset: false),
                            onEdit: (lecture) =>
                                _edit(context, lecture: lecture),
                            onDelete: _delete,
                          ),
          ),
        ],
      ),
    );
  }
}

class _ScholarPane extends StatelessWidget {
  const _ScholarPane({
    required this.sheikhs,
    required this.selectedId,
    required this.query,
    required this.onQueryChanged,
    required this.onSelected,
  });

  final List<SheikhModel> sheikhs;
  final String? selectedId;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final normalized = query.trim().toLowerCase();
    final visible = normalized.isEmpty
        ? sheikhs
        : sheikhs
            .where((s) => s.name.toLowerCase().contains(normalized))
            .toList();
    return Container(
      decoration: AdminTheme.card,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AdminTheme.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Scholars', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 2),
                Text(
                  '${sheikhs.length} scholars · select one to manage uploads',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AdminTheme.space3),
                TextField(
                  onChanged: onQueryChanged,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 19),
                    hintText: 'Find scholar',
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: visible.isEmpty
                ? const Center(child: Text('No scholar matches.'))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      vertical: AdminTheme.space2,
                    ),
                    itemCount: visible.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: AdminTheme.space1),
                    itemBuilder: (context, index) {
                      final scholar = visible[index];
                      return _ScholarTile(
                        scholar: scholar,
                        selected: scholar.id == selectedId,
                        onTap: () => onSelected(scholar.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ScholarTile extends StatelessWidget {
  const _ScholarTile({
    required this.scholar,
    required this.selected,
    required this.onTap,
  });

  final SheikhModel scholar;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AdminTheme.space2),
      child: Material(
        color: selected
            ? AdminTheme.gold.withValues(alpha: .14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
          child: Padding(
            padding: const EdgeInsets.all(AdminTheme.space3),
            child: Row(
              children: [
                _ScholarAvatar(scholar: scholar, size: 40),
                const SizedBox(width: AdminTheme.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        scholar.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: AdminTheme.ink,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${scholar.lectureCount} lectures · ${Formatters.titleCase(scholar.language)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.chevron_right : Icons.arrow_forward_ios,
                  size: selected ? 22 : 13,
                  color: selected ? AdminTheme.goldDeep : AdminTheme.faint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScholarAvatar extends StatelessWidget {
  const _ScholarAvatar({required this.scholar, required this.size});

  final SheikhModel scholar;
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = scholar.name.trim().isEmpty
        ? '?'
        : scholar.name.trim().characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AdminTheme.olive.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(AdminTheme.radiusMd),
      ),
      child: scholar.photoUrl.isEmpty
          ? Text(
              initial,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AdminTheme.olive,
                    fontWeight: FontWeight.w800,
                  ),
            )
          : Image.network(
              scholar.photoUrl,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Text(initial),
            ),
    );
  }
}

class _ScholarHeader extends StatelessWidget {
  const _ScholarHeader({
    required this.scholar,
    required this.loadedCount,
    required this.category,
  });

  final SheikhModel scholar;
  final int loadedCount;
  final String category;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AdminTheme.space5),
      child: Row(
        children: [
          _ScholarAvatar(scholar: scholar, size: 52),
          const SizedBox(width: AdminTheme.space4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(scholar.name,
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 3),
                Text(
                  '${scholar.lectureCount} total · $loadedCount loaded · $category',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AdminTheme.space3,
              vertical: AdminTheme.space2,
            ),
            decoration: AdminTheme.badge(AdminTheme.olive),
            child: Text(
              Formatters.titleCase(scholar.language),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AdminTheme.olive,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryFilters extends StatelessWidget {
  const _CategoryFilters({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<CategoryModel> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterChip(
            label: 'All categories',
            selected: selected == null,
            onTap: () => onSelected(null),
          ),
          for (final category in categories) ...[
            const SizedBox(width: AdminTheme.space2),
            _FilterChip(
              label: category.name,
              selected: selected == category.id,
              onTap: () => onSelected(category.id),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      selectedColor: AdminTheme.gold.withValues(alpha: .22),
      side: BorderSide(
        color: selected ? AdminTheme.gold : AdminTheme.borderStrong,
      ),
      labelStyle: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: selected ? AdminTheme.ink : AdminTheme.subtle,
          ),
    );
  }
}

class _GroupedLectureList extends StatelessWidget {
  const _GroupedLectureList({
    required this.lectures,
    required this.categoryNames,
    required this.groupByCategory,
    required this.hasMore,
    required this.loadingMore,
    required this.onLoadMore,
    required this.onEdit,
    required this.onDelete,
  });

  final List<LectureModel> lectures;
  final Map<String, String> categoryNames;
  final bool groupByCategory;
  final bool hasMore;
  final bool loadingMore;
  final VoidCallback onLoadMore;
  final ValueChanged<LectureModel> onEdit;
  final ValueChanged<LectureModel> onDelete;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<LectureModel>>{};
    for (final lecture in lectures) {
      final key = groupByCategory
          ? (lecture.category.isEmpty ? '__uncategorized__' : lecture.category)
          : '__selected__';
      groups.putIfAbsent(key, () => []).add(lecture);
    }
    final entries = groups.entries.toList()
      ..sort((a, b) {
        final aName = categoryNames[a.key] ?? a.key;
        final bName = categoryNames[b.key] ?? b.key;
        return aName.compareTo(bName);
      });

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AdminTheme.space5,
        AdminTheme.space4,
        AdminTheme.space5,
        AdminTheme.space5,
      ),
      children: [
        for (var groupIndex = 0; groupIndex < entries.length; groupIndex++) ...[
          _CategoryGroup(
            title: groupByCategory
                ? _categoryLabel(entries[groupIndex].key)
                : null,
            lectures: entries[groupIndex].value,
            onEdit: onEdit,
            onDelete: onDelete,
          ),
          if (groupIndex != entries.length - 1)
            const SizedBox(height: AdminTheme.space5),
        ],
        if (hasMore) ...[
          const SizedBox(height: AdminTheme.space5),
          Center(
            child: OutlinedButton.icon(
              onPressed: loadingMore ? null : onLoadMore,
              icon: loadingMore
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.expand_more, size: 19),
              label: Text(loadingMore ? 'Loading…' : 'Load older lectures'),
            ),
          ),
        ],
      ],
    );
  }

  String _categoryLabel(String id) {
    if (id == '__uncategorized__') return 'Uncategorised';
    return categoryNames[id] ?? Formatters.titleCase(id);
  }
}

class _CategoryGroup extends StatelessWidget {
  const _CategoryGroup({
    required this.title,
    required this.lectures,
    required this.onEdit,
    required this.onDelete,
  });

  final String? title;
  final List<LectureModel> lectures;
  final ValueChanged<LectureModel> onEdit;
  final ValueChanged<LectureModel> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Row(
            children: [
              Container(
                width: 4,
                height: 22,
                decoration: BoxDecoration(
                  color: AdminTheme.gold,
                  borderRadius: BorderRadius.circular(AdminTheme.radiusPill),
                ),
              ),
              const SizedBox(width: AdminTheme.space2),
              Text(title!, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: AdminTheme.space2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AdminTheme.space2,
                  vertical: 2,
                ),
                decoration: AdminTheme.badge(AdminTheme.info),
                child: Text(
                  '${lectures.length} loaded',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AdminTheme.info,
                      ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AdminTheme.space3),
        ],
        Container(
          decoration: AdminTheme.panel,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < lectures.length; i++) ...[
                _LectureRow(
                  lecture: lectures[i],
                  onEdit: () => onEdit(lectures[i]),
                  onDelete: () => onDelete(lectures[i]),
                ),
                if (i != lectures.length - 1) const Divider(),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _LectureRow extends StatelessWidget {
  const _LectureRow({
    required this.lecture,
    required this.onEdit,
    required this.onDelete,
  });

  final LectureModel lecture;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AdminTheme.space4,
        AdminTheme.space3,
        AdminTheme.space3,
        AdminTheme.space3,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AdminTheme.olive.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(AdminTheme.radiusSm),
            ),
            child: const Icon(
              Icons.graphic_eq,
              size: 20,
              color: AdminTheme.olive,
            ),
          ),
          const SizedBox(width: AdminTheme.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        lecture.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              color: AdminTheme.ink,
                            ),
                      ),
                    ),
                    if (lecture.isFeatured) ...[
                      const SizedBox(width: AdminTheme.space2),
                      const Icon(Icons.star_rounded,
                          color: AdminTheme.goldDeep, size: 16),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (lecture.album.isNotEmpty) lecture.album,
                    Formatters.duration(lecture.durationSeconds),
                    _shortDate(lecture.dateAdded),
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          AdminTableActions(onEdit: onEdit, onDelete: onDelete),
        ],
      ),
    );
  }

  static String _shortDate(DateTime value) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${value.day} ${months[value.month - 1]} ${value.year}';
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AdminTheme.space8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: AdminTheme.badge(AdminTheme.olive),
              child: Icon(icon, color: AdminTheme.olive, size: 28),
            ),
            const SizedBox(height: AdminTheme.space4),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AdminTheme.space2),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AdminTheme.space6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined,
                color: AdminTheme.danger, size: 30),
            const SizedBox(height: AdminTheme.space3),
            Text('Could not load lectures',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AdminTheme.space2),
            Text(
              message,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AdminTheme.space4),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
