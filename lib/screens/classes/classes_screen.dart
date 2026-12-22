import 'package:flutter/material.dart';

import '../../data/app_state.dart';
import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import 'class_detail_screen.dart';
import 'import_class.dart';

class ClassesScreen extends StatefulWidget {
  const ClassesScreen({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  State<ClassesScreen> createState() => _ClassesScreenState();
}

class _ClassesScreenState extends State<ClassesScreen> {
  bool _searching = false;
  String _query = '';

  Future<void> _addOrRename({SchoolClass? existing}) async {
    final name = await showClassNameDialog(context, initial: existing?.name);
    if (name == null || !mounted) return;
    if (existing == null) {
      if (await runApi(context, () => appState.addClass(name)) && mounted) {
        showSuccess(context, 'Class added successfully!');
      }
    } else {
      if (await runApi(context, () => appState.renameClass(existing, name)) &&
          mounted) {
        showSuccess(context, 'Class renamed successfully!');
      }
    }
  }

  /// Students of [c] who have not punched on the fingerprint machine by the
  /// chosen time are marked absent (and their parents get the absence SMS).
  Future<void> _setCutoff(SchoolClass c) async {
    final parts = (c.cutoffTime ?? '17:15').split(':').map(int.parse).toList();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parts[0], minute: parts[1]),
      helpText: '${c.name}: absent if not punched by',
    );
    if (picked == null || !mounted) return;
    final hhmm =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    // Say the time in words (am/pm is easy to miss in the clock), and warn
    // when it has already passed: the absent marking then happens right away.
    final label = switch (hhmm) {
      '12:00' => '12:00 pm (noon)',
      '00:00' => '12:00 am (midnight)',
      _ => formatHm(hhmm),
    };
    final now = TimeOfDay.now();
    final passed =
        picked.hour * 60 + picked.minute <= now.hour * 60 + now.minute;
    final ok = await confirmDialog(
      context,
      title: 'Cutoff $label?',
      message:
          'Every day, students of ${c.name} who have not punched by $label '
          'will be marked absent.'
          '${passed ? '\n\n⚠ $label has already passed today: students of ${c.name} who have not punched today will be marked absent within a minute.' : ''}',
      confirmLabel: 'SET',
      confirmColor: AppColors.primary,
    );
    if (!ok || !mounted) return;
    if (await runApi(context, () => appState.setClassCutoff(c, hhmm)) &&
        mounted) {
      showSuccess(
        context,
        '${c.name}: students not punched by ${formatHm(hhmm)} will be marked absent',
      );
    }
  }

  /// Punches of [c]'s students from the chosen time on count as leaving.
  Future<void> _setOutTime(SchoolClass c) async {
    final parts = (c.outTime ?? '19:00').split(':').map(int.parse).toList();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: parts[0], minute: parts[1]),
      helpText: '${c.name}: punch from this time = leaving',
    );
    if (picked == null || !mounted) return;
    final hhmm =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    final label = switch (hhmm) {
      '12:00' => '12:00 pm (noon)',
      '00:00' => '12:00 am (midnight)',
      _ => formatHm(hhmm),
    };
    final cutoff = c.cutoffTime;
    final beforeCutoff = cutoff != null && hhmm.compareTo(cutoff) <= 0;
    final ok = await confirmDialog(
      context,
      title: 'Out time $label?',
      message:
          'Every day, a punch of a ${c.name} student from $label on counts as '
          'leaving. Punches before $label count as arriving.\n\n'
          'Tip: set it a few minutes before the class ends.'
          '${beforeCutoff ? '\n\n⚠ This is not after the cutoff time (${formatHm(cutoff)}). Students arriving late would be counted as leaving.' : ''}',
      confirmLabel: 'SET',
      confirmColor: AppColors.primary,
    );
    if (!ok || !mounted) return;
    if (await runApi(context, () => appState.setClassOutTime(c, hhmm)) &&
        mounted) {
      showSuccess(
        context,
        '${c.name}: punches from ${formatHm(hhmm)} = leaving',
      );
    }
  }

  Future<void> _showOptions(SchoolClass c) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename class'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            // Fingerprint machine: when students who did not punch are absent.
            if (appState.isOwner) ...[
              ListTile(
                leading: const Icon(Icons.fingerprint),
                title: const Text('Fingerprint cutoff time'),
                subtitle: Text(
                  c.cutoffTime == null
                      ? 'Not set · no automatic absent'
                      : 'Not punched by ${formatHm(c.cutoffTime)} = absent',
                ),
                onTap: () => Navigator.pop(ctx, 'cutoff'),
              ),
              if (c.cutoffTime != null)
                ListTile(
                  leading: const Icon(Icons.timer_off_outlined),
                  title: const Text('Remove cutoff time'),
                  onTap: () => Navigator.pop(ctx, 'cutoff-off'),
                ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Fingerprint out time'),
                subtitle: Text(
                  c.outTime == null
                      ? 'Not set · no out punch'
                      : 'Punch from ${formatHm(c.outTime)} = leaving',
                ),
                onTap: () => Navigator.pop(ctx, 'out'),
              ),
              if (c.outTime != null)
                ListTile(
                  leading: const Icon(Icons.timer_off_outlined),
                  title: const Text('Remove out time'),
                  onTap: () => Navigator.pop(ctx, 'out-off'),
                ),
            ],
            // Only the admin can delete classes.
            if (appState.isOwner)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.danger,
                ),
                title: const Text(
                  'Delete class',
                  style: TextStyle(color: AppColors.danger),
                ),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'rename') _addOrRename(existing: c);
    if (action == 'cutoff') _setCutoff(c);
    if (action == 'cutoff-off' &&
        await runApi(context, () => appState.setClassCutoff(c, null)) &&
        mounted) {
      showSuccess(context, 'Cutoff removed for ${c.name}');
    }
    if (action == 'out') _setOutTime(c);
    if (action == 'out-off' &&
        await runApi(context, () => appState.setClassOutTime(c, null)) &&
        mounted) {
      showSuccess(context, 'Out time removed for ${c.name}');
    }
    if (action == 'delete') {
      final ok = await confirmDialog(
        context,
        title: 'Delete ${c.name}?',
        message:
            'All students, attendance and tests of this class will be removed.',
      );
      if (ok && mounted) {
        if (await runApi(context, () => appState.deleteClass(c)) && mounted) {
          showSuccess(context, 'Class deleted');
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (_searching) {
              setState(() {
                _searching = false;
                _query = '';
              });
            } else {
              widget.onBack();
            }
          },
        ),
        title: _searching
            ? SearchTitleField(
                hint: 'Search classes…',
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('Classes'),
        actions: [
          if (!_searching)
            IconButton(
              icon: const Icon(Icons.search, size: 21),
              onPressed: () => setState(() => _searching = true),
            ),
          // Bring a class over from Teachers App (or a Kaksha export).
          if (appState.isOwner)
            IconButton(
              tooltip: 'Import class',
              icon: const Icon(Icons.upload_file, size: 22),
              onPressed: () => importClassFile(context),
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'sort') appState.sortClassesByName();
              if (v == 'import') importClassFile(context);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'sort', child: Text('Sort by name')),
              if (appState.isOwner)
                const PopupMenuItem(
                  value: 'import',
                  child: Text('Import class (Teachers App CSV)'),
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addOrRename(),
        child: const Icon(Icons.add, size: 28),
      ),
      body: ListenableBuilder(
        listenable: appState,
        builder: (context, _) {
          final classes = appState.classes
              .where((c) => c.name.toLowerCase().contains(_query.toLowerCase()))
              .toList();
          if (appState.classes.isEmpty) {
            return const EmptyState(
              icon: Icons.school_outlined,
              message: 'No classes yet. Click + to add a class.',
            );
          }
          if (classes.isEmpty) {
            return const EmptyState(
              icon: Icons.search_off,
              message: 'No matching classes.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: classes.length,
            separatorBuilder: (_, _) => const SizedBox(height: 9),
            itemBuilder: (context, i) {
              final c = classes[i];
              final count = appState.studentsOf(c.id).length;
              return Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ClassDetailScreen(schoolClass: c),
                    ),
                  ),
                  onLongPress: () => _showOptions(c),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Class: ${c.name}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$count Students',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// "Add Class" dialog (screens 7-8). Returns the trimmed name or null.
Future<String?> showClassNameDialog(BuildContext context, {String? initial}) {
  final ctrl = TextEditingController(text: initial);
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      void submit() {
        if (formKey.currentState!.validate()) {
          Navigator.pop(ctx, ctrl.text.trim());
        }
      }

      return AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 14),
        contentPadding: const EdgeInsets.fromLTRB(18, 15, 18, 18),
        title: Text(
          initial == null ? 'Add Class' : 'Rename Class',
          style: const TextStyle(fontSize: 20),
        ),
        content: SizedBox(
          width: 400,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LabeledField(
                  label: 'Class name',
                  hint: 'Enter class name',
                  controller: ctrl,
                  autofocus: true,
                  validator: (v) {
                    final name = v?.trim() ?? '';
                    if (name.isEmpty) return 'Please enter a class name';
                    final duplicate = appState.classes.any(
                      (c) =>
                          c.name.toLowerCase() == name.toLowerCase() &&
                          c.name != initial,
                    );
                    return duplicate ? 'This class already exists' : null;
                  },
                ),
                const Divider(height: 18),
                DialogButtons(
                  primaryLabel: initial == null ? 'ADD' : 'SAVE',
                  onPrimary: submit,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
