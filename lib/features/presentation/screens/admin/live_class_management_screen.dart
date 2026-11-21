import 'package:easyedubd_app/core/providers/supabase_provider.dart';
import 'package:easyedubd_app/features/presentation/screens/live_stream/live_class.dart';
import 'package:easyedubd_app/shared/widgets/confirm_dialog.dart';
import 'package:easyedubd_app/shared/widgets/secure_youtube_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// (id, title) of every course, for the course picker.
final _courseOptionsProvider =
    FutureProvider.autoDispose<List<(int, String)>>((ref) async {
  final rows = await ref
      .read(supabaseProvider)
      .from('course')
      .select('id, title')
      .order('title')
      .timeout(const Duration(seconds: 8));
  return [
    for (final r in rows) ((r['id'] as num).toInt(), (r['title'] ?? '').toString()),
  ];
});

/// Admin: schedule live classes (stream = unlisted YouTube Live id).
class AdminLiveClassManagementScreen extends ConsumerWidget {
  const AdminLiveClassManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(adminLiveClassesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Live Classes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, ref, null),
        icon: const Icon(Icons.add),
        label: const Text('Schedule class'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(adminLiveClassesProvider.future),
        child: classes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            const SizedBox(height: 120),
            Center(child: Text('Couldn\'t load: $e', textAlign: TextAlign.center)),
          ]),
          data: (list) => list.isEmpty
              ? ListView(children: const [
                  SizedBox(height: 120),
                  Center(child: Text('No live classes yet.')),
                ])
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  itemCount: list.length,
                  itemBuilder: (_, i) {
                    final c = list[i];
                    return Card(
                      child: ListTile(
                        title: Text(c.title),
                        subtitle: Text(
                          '${c.status.toUpperCase()} · ${c.isFree ? 'Free' : 'Paid'} · '
                          '${c.startsAt.day}/${c.startsAt.month} '
                          '${c.startsAt.hour.toString().padLeft(2, '0')}:${c.startsAt.minute.toString().padLeft(2, '0')}',
                        ),
                        onTap: () => _openEditor(context, ref, c),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) async {
                            final repo = ref.read(liveClassRepositoryProvider);
                            if (v == 'delete') {
                              final ok = await showConfirmDialog(context,
                                  title: 'Delete class?', content: c.title,
                                  confirmLabel: 'Delete', isDestructive: true);
                              if (!ok) return;
                              await repo.delete(c.id);
                            } else {
                              await repo.setStatus(c.id, v);
                            }
                            ref.invalidate(adminLiveClassesProvider);
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'live', child: Text('Mark LIVE now')),
                            PopupMenuItem(value: 'ended', child: Text('Mark ended')),
                            PopupMenuItem(value: 'scheduled', child: Text('Mark scheduled')),
                            PopupMenuItem(value: 'cancelled', child: Text('Cancel class')),
                            PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  Future<void> _openEditor(BuildContext context, WidgetRef ref, LiveClass? c) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _LiveClassEditor(existing: c),
    ));
    if (saved == true) ref.invalidate(adminLiveClassesProvider);
  }
}

class _LiveClassEditor extends ConsumerStatefulWidget {
  const _LiveClassEditor({this.existing});
  final LiveClass? existing;

  @override
  ConsumerState<_LiveClassEditor> createState() => _LiveClassEditorState();
}

class _LiveClassEditorState extends ConsumerState<_LiveClassEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _desc = TextEditingController(text: widget.existing?.description);
  late final _teacher = TextEditingController(text: widget.existing?.teacherName);
  final _youtube = TextEditingController();
  late DateTime _startsAt =
      widget.existing?.startsAt ?? DateTime.now().add(const Duration(hours: 1));
  late int _duration = widget.existing?.durationMinutes ?? 60;
  late bool _isFree = widget.existing?.isFree ?? false;
  late int? _courseId = widget.existing?.courseId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final id = widget.existing?.id;
    if (id != null) {
      ref.read(liveClassRepositoryProvider).adminStreamId(id).then((v) {
        if (mounted && v != null) _youtube.text = v;
      });
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _teacher.dispose();
    _youtube.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _startsAt,
      firstDate: DateTime.now().subtract(const Duration(days: 60)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startsAt),
    );
    if (time == null) return;
    setState(() => _startsAt =
        DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!_isFree && _courseId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('A paid class must belong to a course.'),
      ));
      return;
    }
    setState(() => _saving = true);
    try {
      final yt = _youtube.text.trim();
      await ref.read(liveClassRepositoryProvider).save(
            LiveClass(
              id: widget.existing?.id ?? 0,
              title: _title.text.trim(),
              description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
              teacherName: _teacher.text.trim().isEmpty ? null : _teacher.text.trim(),
              courseId: _courseId,
              isFree: _isFree,
              startsAt: _startsAt,
              durationMinutes: _duration,
              status: widget.existing?.status ?? 'scheduled',
            ),
            id: widget.existing?.id,
            youtubeId: yt.isEmpty ? null : (parseYoutubeVideoId(yt) ?? yt),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = ref.watch(_courseOptionsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(widget.existing == null ? 'Schedule class' : 'Edit class')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _teacher,
              decoration: const InputDecoration(labelText: 'Teacher', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _desc,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text('Starts: ${_startsAt.day}/${_startsAt.month}/${_startsAt.year} '
                  '${_startsAt.hour.toString().padLeft(2, '0')}:${_startsAt.minute.toString().padLeft(2, '0')}'),
              trailing: const Icon(Icons.edit),
              onTap: _pickDateTime,
            ),
            DropdownButtonFormField<int>(
              initialValue: _duration,
              decoration: const InputDecoration(labelText: 'Duration', border: OutlineInputBorder()),
              items: const [30, 45, 60, 90, 120, 180]
                  .map((m) => DropdownMenuItem(value: m, child: Text('$m minutes')))
                  .toList(),
              onChanged: (v) => setState(() => _duration = v ?? 60),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Free class'),
              subtitle: const Text('Off = only students enrolled in the course can join'),
              value: _isFree,
              onChanged: (v) => setState(() => _isFree = v),
            ),
            DropdownButtonFormField<int?>(
              initialValue: courses.any((c) => c.$1 == _courseId) ? _courseId : null,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _isFree ? 'Course (optional)' : 'Course (required for paid)',
                border: const OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('— None —')),
                for (final c in courses)
                  DropdownMenuItem<int?>(value: c.$1, child: Text(c.$2, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _courseId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _youtube,
              decoration: const InputDecoration(
                labelText: 'YouTube Live link or video id',
                helperText: 'Set the stream to UNLISTED and allow embedding. '
                    'Students never see this link.',
                helperMaxLines: 2,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }
}
