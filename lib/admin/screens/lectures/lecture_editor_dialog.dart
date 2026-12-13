import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/lecture_model.dart';
import '../../../providers/content_providers.dart';
import '../../admin_theme.dart';
import '../../providers/admin_providers.dart';
import '../../services/web_file_picker.dart';

/// Create/edit form for a lecture, including audio upload to Storage.
class LectureEditorDialog extends ConsumerStatefulWidget {
  const LectureEditorDialog({super.key, this.existing});
  final LectureModel? existing;

  @override
  ConsumerState<LectureEditorDialog> createState() =>
      _LectureEditorDialogState();
}

class _LectureEditorDialogState extends ConsumerState<LectureEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _album;
  late final TextEditingController _order;
  late final TextEditingController _duration;
  String? _sheikhId;
  String? _category;
  late String _language;
  late bool _featured;

  /// The lecture's date. Sorting is newest-first, so this controls where the
  /// lecture lands in albums and Fresh Content. Defaults to today; backdate an
  /// old lecture to send it to the bottom instead of the top.
  late DateTime _date;

  /// Existing album/series names for the selected scholar — offered in the album
  /// dropdown so lectures group under the same series reliably.
  List<String> _albumOptions = const [];

  /// When true the album picker shows a text box to type a brand-new album name
  /// (toggled by the "＋ New album…" dropdown entry).
  bool _newAlbumMode = false;

  /// Sentinel dropdown value that switches into "type a new album" mode.
  static const String _newAlbumSentinel = '__new_album__';
  static const Set<String> _audioExtensions = {
    'mp3',
    'm4a',
    'm4b',
    'mp4',
    'aac',
    'opus',
    'ogg',
    'wav',
    'flac',
  };

  PickedFile? _picked; // newly chosen audio (null = keep existing)
  late String _audioUrl; // existing url on edit
  late double _fileSizeMb;
  double? _uploadProgress;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final l = widget.existing;
    _title = TextEditingController(text: l?.title ?? '');
    _album = TextEditingController(text: l?.album ?? '');
    _order = TextEditingController(
        text: (l?.order ?? 0) == 0 ? '' : l!.order.toString());
    _duration = TextEditingController(
        text: l == null ? '' : _fmtDuration(l.durationSeconds));
    _sheikhId = l?.sheikhId;
    _category = l?.category.isNotEmpty == true ? l!.category : null;
    _language = l?.language ?? AppConstants.supportedLanguages.first;
    _featured = l?.isFeatured ?? false;
    _date = l?.dateAdded ?? DateTime.now();
    _audioUrl = l?.audioUrl ?? '';
    _fileSizeMb = l?.fileSizeMb ?? 0;
    if (_sheikhId != null) _loadAlbums(_sheikhId!);
  }

  @override
  void dispose() {
    _title.dispose();
    _album.dispose();
    _order.dispose();
    _duration.dispose();
    super.dispose();
  }

  /// Loads the chosen scholar's existing album names to fill the album dropdown.
  Future<void> _loadAlbums(String sheikhId) async {
    try {
      final albums =
          await ref.read(adminServiceProvider).albumsForSheikh(sheikhId);
      if (mounted) setState(() => _albumOptions = albums);
    } catch (_) {/* suggestions are best-effort */}
  }

  Future<void> _choose() async {
    final f = await pickFile('audio/*');
    if (f == null) return;
    final extension =
        f.name.contains('.') ? f.name.split('.').last.toLowerCase() : '';
    if (!_audioExtensions.contains(extension)) {
      setState(() => _error =
          'Unsupported audio file. Use MP3, M4A, AAC, Opus, OGG, WAV or FLAC.');
      return;
    }
    if (f.sizeBytes == 0) {
      setState(() => _error = 'The selected audio file is empty.');
      return;
    }
    setState(() {
      _picked = f;
      _error = null;
    });
  }

  Future<void> _save(String sheikhName, String categoryName) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_picked == null && _audioUrl.isEmpty) {
      return setState(() => _error = 'Add an audio file.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final admin = ref.read(adminServiceProvider);
      final duplicate = await admin.lectureTitleExists(
        sheikhId: _sheikhId!,
        title: _title.text,
        excludingId: widget.existing?.id,
      );
      if (duplicate) {
        setState(() => _error =
            'This scholar already has a lecture with the same title. Open the existing lecture or make the title distinct.');
        return;
      }

      final confirmed = await _confirmSave(
        sheikhName: sheikhName,
        categoryName: categoryName,
      );
      if (confirmed != true) return;

      var url = _audioUrl;
      var sizeMb = _fileSizeMb;
      if (_picked != null) {
        setState(() => _uploadProgress = 0);
        final res = await admin.uploadAudio(
          _sheikhId!,
          _picked!.bytes,
          _picked!.name,
          onProgress: (p) => setState(() => _uploadProgress = p),
        );
        url = res.url;
        sizeMb = res.sizeMb;
      }
      final model = LectureModel(
        id: widget.existing?.id ?? '',
        title: _title.text.trim(),
        sheikhId: _sheikhId!,
        sheikhName: sheikhName,
        audioUrl: url,
        durationSeconds: _parseDurationSeconds(_duration.text),
        language: _language,
        category: _category ?? '',
        album: _album.text.trim(),
        order: int.tryParse(_order.text.trim()) ?? 0,
        isFeatured: _featured,
        dateAdded: _date,
        fileSizeMb: sizeMb,
        playCount: widget.existing?.playCount ?? 0,
        commentCount: widget.existing?.commentCount ?? 0,
        artworkUrl: widget.existing?.artworkUrl ?? '',
      );
      await admin.saveLecture(model, id: widget.existing?.id);
      ref.invalidate(latestLecturesProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = 'Save failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sheikhs = ref.watch(sheikhsProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];
    final sheikhName = sheikhs
            .where((s) => s.id == _sheikhId)
            .map((s) => s.name)
            .firstOrNull ??
        widget.existing?.sheikhName ??
        '';
    final categoryName = categories
            .where((c) => c.id == _category)
            .map((c) => c.name)
            .firstOrNull ??
        '';

    return Dialog(
      backgroundColor: AdminTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 760,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AdminTheme.space8),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: AdminTheme.badge(AdminTheme.olive),
                      child: const Icon(Icons.library_music_outlined,
                          color: AdminTheme.olive),
                    ),
                    const SizedBox(width: AdminTheme.space3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_isEdit ? 'Edit lecture' : 'Upload a lecture',
                              style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 2),
                          Text(
                            'Add the details, attach the correct audio, then review everything before publishing.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: AdminTheme.space6),
                const _WorkflowSteps(),
                const SizedBox(height: AdminTheme.space6),
                const _SectionTitle(
                  number: '1',
                  title: 'Lecture details',
                  description:
                      'Identify the lecture exactly as listeners will see it.',
                ),
                const SizedBox(height: AdminTheme.space4),
                _label('Title *'),
                TextFormField(
                  controller: _title,
                  autofocus: !_isEdit,
                  maxLength: 140,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText:
                        'Use the title spoken or printed on the recording',
                    counterText: '',
                  ),
                  validator: (value) {
                    final title = value?.trim() ?? '';
                    if (title.isEmpty) return 'Enter the lecture title.';
                    if (title.length < 4) return 'The title is too short.';
                    return null;
                  },
                ),
                const SizedBox(height: AdminTheme.space4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label('Scholar *'),
                          DropdownButtonFormField<String>(
                            initialValue: _sheikhId,
                            isExpanded: true,
                            hint: const Text('Select scholar'),
                            items: [
                              for (final s in sheikhs)
                                DropdownMenuItem(
                                    value: s.id,
                                    child: Text(s.name,
                                        overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (v) {
                              setState(() {
                                final changed = _sheikhId != v;
                                _sheikhId = v;
                                _albumOptions = const [];
                                if (changed) {
                                  _album.clear();
                                  _order.clear();
                                  _newAlbumMode = false;
                                }
                              });
                              if (v != null) _loadAlbums(v);
                            },
                            validator: (v) => v == null
                                ? 'Choose the scholar on this recording.'
                                : null,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label('Category *'),
                          DropdownButtonFormField<String>(
                            initialValue: _category,
                            isExpanded: true,
                            hint: const Text('Select category'),
                            items: [
                              for (final c in categories)
                                DropdownMenuItem(
                                    value: c.id,
                                    child: Text(c.name,
                                        overflow: TextOverflow.ellipsis)),
                            ],
                            onChanged: (v) => setState(() => _category = v),
                            validator: (v) => v == null
                                ? 'Choose where listeners should find it.'
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label('Language *'),
                          DropdownButtonFormField<String>(
                            initialValue: _language,
                            isExpanded: true,
                            items: [
                              for (final l in AppConstants.supportedLanguages)
                                DropdownMenuItem(
                                    value: l,
                                    child: Text(Formatters.titleCase(l))),
                            ],
                            onChanged: (v) =>
                                setState(() => _language = v ?? _language),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _label('Duration (mm:ss) *'),
                          TextFormField(
                            controller: _duration,
                            keyboardType: TextInputType.datetime,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9:]'))
                            ],
                            decoration:
                                const InputDecoration(hintText: 'e.g. 32:29'),
                            validator: _validateDuration,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AdminTheme.space6),
                const _SectionTitle(
                  number: '2',
                  title: 'Series and publishing',
                  description:
                      'Place it correctly and control when it appears.',
                ),
                const SizedBox(height: AdminTheme.space4),
                _label('Album / series (optional)'),
                _albumSection(),
                const SizedBox(height: 14),
                _label('Date'),
                InkWell(
                  onTap: _pickDate,
                  borderRadius: BorderRadius.circular(8),
                  child: InputDecorator(
                    decoration: const InputDecoration(),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(_fmtDate(_date),
                            style: const TextStyle(color: AdminTheme.ink)),
                        const Icon(Icons.calendar_today,
                            size: 17, color: AdminTheme.subtle),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Newest date shows on top (albums & Fresh). Back-date an old '
                    'lecture to send it to the bottom.',
                    style: TextStyle(color: AdminTheme.subtle, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 14),
                _label('Order in album (optional)'),
                TextFormField(
                  controller: _order,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    hintText:
                        'Only for a fixed course (1,2,3…). Blank = by date.',
                  ),
                  validator: (value) {
                    if ((value?.trim().isNotEmpty ?? false) &&
                        _album.text.trim().isEmpty) {
                      return 'Choose an album before setting its order.';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  value: _featured,
                  onChanged: (v) => setState(() => _featured = v),
                  activeThumbColor: AdminTheme.gold,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Featured on home banner'),
                ),
                const SizedBox(height: AdminTheme.space6),
                const _SectionTitle(
                  number: '3',
                  title: 'Audio file',
                  description:
                      'Confirm the filename and size before uploading.',
                ),
                const SizedBox(height: AdminTheme.space4),
                _AudioField(
                  picked: _picked,
                  existingUrl: _audioUrl,
                  progress: _uploadProgress,
                  onChoose: _busy ? null : _choose,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(
                          color: Colors.redAccent, fontSize: 13)),
                ],
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed:
                          _busy ? null : () => _save(sheikhName, categoryName),
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: AdminTheme.sidebar))
                          : Text(
                              _isEdit ? 'Review changes' : 'Review & upload'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text,
            style: const TextStyle(
                color: AdminTheme.ink,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      );

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec' //
  ];

  String _fmtDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  String? _validateDuration(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Enter the audio duration.';
    final parts = text.split(':');
    if (parts.length != 2) return 'Use minutes:seconds, for example 32:29.';
    final minutes = int.tryParse(parts[0]);
    final seconds = int.tryParse(parts[1]);
    if (minutes == null || seconds == null || seconds < 0 || seconds > 59) {
      return 'Enter a valid duration; seconds must be 00–59.';
    }
    if (minutes == 0 && seconds == 0) return 'Duration cannot be zero.';
    return null;
  }

  Future<bool?> _confirmSave({
    required String sheikhName,
    required String categoryName,
  }) {
    final audioDescription = _picked == null
        ? 'Keep current audio'
        : '${_picked!.name} · ${Formatters.fileSize(_picked!.sizeBytes / (1024 * 1024))}';
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isEdit ? 'Review changes' : 'Review before upload'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Check the scholar and audio carefully. Once published, listeners can see this lecture immediately.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AdminTheme.space4),
                Container(
                  padding: const EdgeInsets.all(AdminTheme.space4),
                  decoration: AdminTheme.panel,
                  child: Column(
                    children: [
                      _ReviewRow(label: 'Title', value: _title.text.trim()),
                      _ReviewRow(label: 'Scholar', value: sheikhName),
                      _ReviewRow(label: 'Category', value: categoryName),
                      _ReviewRow(
                        label: 'Language',
                        value: Formatters.titleCase(_language),
                      ),
                      _ReviewRow(
                        label: 'Duration',
                        value: _duration.text.trim(),
                      ),
                      _ReviewRow(
                        label: 'Series',
                        value: _album.text.trim().isEmpty
                            ? 'Standalone lecture'
                            : _album.text.trim(),
                      ),
                      _ReviewRow(label: 'Date', value: _fmtDate(_date)),
                      _ReviewRow(
                        label: 'Audio',
                        value: audioDescription,
                        isLast: true,
                      ),
                    ],
                  ),
                ),
                if (_isEdit && _picked != null) ...[
                  const SizedBox(height: AdminTheme.space3),
                  const _ReviewWarning(
                    text:
                        'The selected file will replace the current audio for this lecture.',
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Go back'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, true),
            icon: Icon(
                _isEdit ? Icons.save_outlined : Icons.cloud_upload_outlined),
            label: Text(_isEdit ? 'Save changes' : 'Upload & publish'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _date = picked);
  }

  /// Formats total seconds as "mm:ss" for the duration field on edit.
  String _fmtDuration(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Parses the duration field into total seconds. Accepts "mm:ss" (e.g.
  /// 32:29) or a plain number treated as whole minutes (e.g. 32 → 32:00), so
  /// old habits still work.
  int _parseDurationSeconds(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return 0;
    if (text.contains(':')) {
      final parts = text.split(':');
      final m = int.tryParse(parts[0].trim()) ?? 0;
      final s = parts.length > 1 ? (int.tryParse(parts[1].trim()) ?? 0) : 0;
      return m * 60 + s;
    }
    return (int.tryParse(text) ?? 0) * 60; // plain number = minutes
  }

  /// Album / series picker. Pick "No album", one of the scholar's existing
  /// albums, or "＋ New album…" to type a brand-new series name. Empty = a
  /// standalone lecture. Grouping in the app is by exact name, so reusing an
  /// existing entry keeps a weekly series together.
  Widget _albumSection() {
    if (_sheikhId == null) {
      return const TextField(
        enabled: false,
        decoration: InputDecoration(hintText: 'Pick a scholar first'),
      );
    }

    // Typing a brand-new album name.
    if (_newAlbumMode) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _album,
            autofocus: true,
            decoration: const InputDecoration(
                hintText: 'New album name, e.g. Friday Tafsir series'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                _newAlbumMode = false;
                _album.clear();
              }),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Choose an existing album'),
              style: TextButton.styleFrom(foregroundColor: AdminTheme.olive),
            ),
          ),
        ],
      );
    }

    // Dropdown of existing albums (+ standalone + create-new). Include the
    // lecture's own album even if the scholar's list hasn't loaded yet.
    final current = _album.text.trim();
    final opts = <String>{..._albumOptions};
    if (current.isNotEmpty) opts.add(current);
    final list = opts.toList()..sort();

    return DropdownButtonFormField<String>(
      key: ValueKey('album-$_sheikhId-$current'),
      initialValue: current.isEmpty ? '' : current,
      isExpanded: true,
      items: [
        const DropdownMenuItem(
            value: '', child: Text('No album (standalone lecture)')),
        for (final a in list)
          DropdownMenuItem(
              value: a, child: Text(a, overflow: TextOverflow.ellipsis)),
        const DropdownMenuItem(
          value: _newAlbumSentinel,
          child: Text('＋  New album…',
              style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
      onChanged: (v) {
        if (v == _newAlbumSentinel) {
          setState(() {
            _newAlbumMode = true;
            _album.clear();
          });
        } else {
          setState(() => _album.text = v ?? '');
        }
      },
    );
  }
}

class _WorkflowSteps extends StatelessWidget {
  const _WorkflowSteps();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AdminTheme.space4,
        vertical: AdminTheme.space3,
      ),
      decoration: AdminTheme.panel,
      child: const Row(
        children: [
          Expanded(child: _WorkflowStep(number: '1', label: 'Details')),
          _StepConnector(),
          Expanded(child: _WorkflowStep(number: '2', label: 'Placement')),
          _StepConnector(),
          Expanded(child: _WorkflowStep(number: '3', label: 'Audio & review')),
        ],
      ),
    );
  }
}

class _WorkflowStep extends StatelessWidget {
  const _WorkflowStep({required this.number, required this.label});

  final String number;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: AdminTheme.badge(AdminTheme.olive),
          child: Text(
            number,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AdminTheme.olive,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ),
        const SizedBox(width: AdminTheme.space2),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AdminTheme.ink,
                ),
          ),
        ),
      ],
    );
  }
}

class _StepConnector extends StatelessWidget {
  const _StepConnector();

  @override
  Widget build(BuildContext context) {
    return Container(width: 28, height: 1, color: AdminTheme.borderStrong);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.number,
    required this.title,
    required this.description,
  });

  final String number;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AdminTheme.gold.withValues(alpha: .18),
            borderRadius: BorderRadius.circular(AdminTheme.radiusPill),
          ),
          child: Text(
            number,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AdminTheme.goldDeep,
                ),
          ),
        ),
        const SizedBox(width: AdminTheme.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 2),
              Text(description, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(bottom: isLast ? 0 : AdminTheme.space3),
      margin: EdgeInsets.only(bottom: isLast ? 0 : AdminTheme.space3),
      decoration: isLast
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: AdminTheme.border)),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(label, style: Theme.of(context).textTheme.labelMedium),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AdminTheme.ink,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewWarning extends StatelessWidget {
  const _ReviewWarning({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AdminTheme.space3),
      decoration: AdminTheme.badge(AdminTheme.warning),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded,
              color: AdminTheme.warning, size: 19),
          const SizedBox(width: AdminTheme.space2),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AdminTheme.ink,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AudioField extends StatelessWidget {
  const _AudioField({
    required this.picked,
    required this.existingUrl,
    required this.progress,
    required this.onChoose,
  });
  final PickedFile? picked;
  final String existingUrl;
  final double? progress;
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final String status;
    if (picked != null) {
      status =
          '${picked!.name}  ·  ${Formatters.fileSize(picked!.sizeBytes / (1024 * 1024))}';
    } else if (existingUrl.isNotEmpty) {
      status = 'Current audio kept — choose a file to replace it';
    } else {
      status = 'No audio selected';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AdminTheme.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AdminTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.audiotrack, color: AdminTheme.olive, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AdminTheme.subtle, fontSize: 13)),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: onChoose,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Choose file'),
                style: OutlinedButton.styleFrom(
                    foregroundColor: AdminTheme.ink,
                    side: const BorderSide(color: AdminTheme.border)),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: AdminTheme.border,
                color: AdminTheme.gold,
              ),
            ),
            const SizedBox(height: 4),
            Text('Uploading… ${((progress ?? 0) * 100).round()}%',
                style: const TextStyle(color: AdminTheme.subtle, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
