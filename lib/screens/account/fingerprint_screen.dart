import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../data/models.dart' show parseDate;
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../utils/receipt_pdf.dart' show pdfTheme;
import '../../widgets/common.dart';

/// Address the machine's keypad can type (it has no "-"): the server's IP.
/// "https://13-236-232-113.sslip.io/api/v1" → "13.236.232.113".
String get _machineServer {
  final host = Uri.parse(apiBaseUrl).host;
  final m = RegExp(r'^(\d+)-(\d+)-(\d+)-(\d+)\.sslip\.io$').firstMatch(host);
  return m == null ? host : [1, 2, 3, 4].map(m.group).join('.');
}

/// Admin's fingerprint machine screen: link the machine, choose parent SMS,
/// send students (Machine ID + name) to it, print the Machine ID list.
class FingerprintScreen extends StatefulWidget {
  const FingerprintScreen({super.key});

  @override
  State<FingerprintScreen> createState() => _FingerprintScreenState();
}

class _FingerprintScreenState extends State<FingerprintScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await api.get('/devices');
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(res as Map);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Runs [call] (which returns the screen's data) behind a spinner.
  Future<bool> _do(Future<dynamic> Function() call) async {
    final res = await runApiValue(context, call);
    if (res == null || !mounted) return false;
    setState(() => _data = Map<String, dynamic>.from(res as Map));
    // Students' Machine IDs may have changed.
    appState.loadAll().ignore();
    return true;
  }

  Future<void> _link() async {
    final ctrl = TextEditingController();
    final sn = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link machine'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'On the machine: M/OK → System Info → Device Info → Serial Number.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Serial number',
                hintText: 'e.g. NFZ8240400324',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('LINK'),
          ),
        ],
      ),
    );
    if (sn == null || sn.isEmpty || !mounted) return;
    if (await _do(() => api.post('/devices', {'sn': sn})) && mounted) {
      showSuccess(
        context,
        'Machine linked. Every student now has a Machine ID.',
      );
    }
  }

  Future<void> _unlink(String sn) async {
    final ok = await confirmDialog(
      context,
      title: 'Unlink machine $sn?',
      message:
          'Punches from this machine will no longer mark attendance. '
          'Attendance already marked and Machine IDs stay.',
      confirmLabel: 'UNLINK',
    );
    if (ok && mounted) await _do(() => api.delete('/devices/$sn'));
  }

  Future<void> _setSms(String mode) =>
      _do(() => api.patch('/devices/settings', {'attendanceSms': mode}));

  Future<void> _sendStudents(Map<String, dynamic> d) async {
    final users = (d['users'] as num?)?.toInt() ?? 0;
    final known = (d['knownIds'] as num?)?.toInt() ?? 0;
    // Old users on the machine whose IDs Kaksha does not know could clash.
    if (users > known) {
      final ok = await confirmDialog(
        context,
        title: 'Old users on the machine',
        message:
            'The machine has $users users, but Kaksha knows the IDs of only $known. '
            'If an old user has the same ID as one of your students, their name '
            'on the machine will be replaced and their finger will mark that student.\n\n'
            'Best: delete old users on the machine first (M/OK → User Mgt). '
            'Send anyway?',
        confirmLabel: 'SEND',
        confirmColor: AppColors.primary,
      );
      if (!ok || !mounted) return;
    }
    final res = await runApiValue(
      context,
      () => api.post('/devices/${d['sn']}/send-students'),
    );
    if (res == null || !mounted) return;
    setState(() => _data = Map<String, dynamic>.from(res as Map));
    appState.loadAll().ignore();
    final n = (res['queued'] as num).toInt();
    showNotice(
      context,
      n == 0
          ? 'All students are already on the machine.'
          : '$n students will appear on the machine within a minute '
                '(it must be on and online).\n\n'
                'Then enrol each finger on the machine: M/OK → User Mgt → '
                'All Users → choose the name → Edit → Fingerprint → press the '
                'finger 3 times.',
      title: 'Sending students',
    );
  }

  Future<void> _printList() async {
    final res = await runApiValue(context, () => api.get('/devices/students'));
    if (res == null) return;
    final rows = (res['students'] as List).cast<Map<String, dynamic>>();
    final theme = await pdfTheme();
    final doc = pw.Document(theme: theme);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(
            '${appState.instituteName} · Fingerprint machine IDs',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: ['Machine ID', 'Student', 'Class', 'Finger enrolled ✓'],
            data: [
              for (final r in rows)
                ['${r['machineId'] ?? '—'}', r['name'], r['className'], ''],
            ],
            cellStyle: const pw.TextStyle(fontSize: 11),
            headerStyle: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
    await Printing.layoutPdf(
      name: 'Machine-IDs.pdf',
      onLayout: (_) => doc.save(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fingerprint machine'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: data == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          TextButton(
                            onPressed: _load,
                            child: const Text('TRY AGAIN'),
                          ),
                        ],
                      ),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: _content(data),
              ),
            ),
    );
  }

  List<Widget> _content(Map<String, dynamic> data) {
    final devices = (data['devices'] as List).cast<Map<String, dynamic>>();
    if (devices.isEmpty) return [_setupCard(), const SizedBox(height: 10)];
    final d = devices.first;
    return [
      _statusCard(d, data),
      const SizedBox(height: 10),
      _smsCard(data['attendanceSms'] as String? ?? 'absent'),
      const SizedBox(height: 10),
      _studentsCard(d, data),
      const SizedBox(height: 10),
      _helpCard(),
    ];
  }

  Widget _setupCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Connect your eSSL / ZKTeco machine',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          const Text('1. Connect the machine to the router with a LAN cable.'),
          const SizedBox(height: 6),
          Text(
            '2. On the machine: M/OK → COMM. → Cloud Server Setting:\n'
            '     Server mode: ADMS\n'
            '     Enable domain name: OFF\n'
            '     Server address: $_machineServer\n'
            '     Server port: 80\n'
            '     HTTPS: OFF',
          ),
          const SizedBox(height: 6),
          const Text(
            '3. Find the serial number: M/OK → System Info → Device Info.',
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _link,
              icon: const Icon(Icons.link),
              label: const Text('LINK MACHINE'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _statusCard(Map<String, dynamic> d, Map<String, dynamic> data) {
    final online = d['online'] == true;
    final seen = parseDate(d['lastSeenAt']);
    final last = data['lastPunch'] as Map<String, dynamic>?;
    final unknown = (data['unknownToday'] as List).cast<Map<String, dynamic>>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: online ? AppColors.success : AppColors.danger,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    online ? 'Online' : 'Offline',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (_) => _unlink(d['sn'] as String),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'unlink',
                      child: Text('Unlink machine'),
                    ),
                  ],
                ),
              ],
            ),
            Text('Serial number: ${d['sn']}'),
            Text(
              seen == null
                  ? 'Not connected yet — check the Cloud Server setting.'
                  : 'Last seen: ${formatDate(seen)} '
                        '${TimeOfDay.fromDateTime(seen).format(context)}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            if (d['users'] != null)
              Text(
                'On the machine: ${d['users']} users · ${d['fingers']} fingerprints',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                ),
              ),
            const Divider(height: 20),
            Text('Punched today: ${data['punchedToday']}'),
            if (last != null)
              Text(
                'Last punch: ${last['name'] ?? 'ID ${last['machineId']}'} · '
                '${formatHm(last['time'] as String)}, '
                '${formatDate(DateTime.tryParse(last['date'] as String))}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 13,
                ),
              ),
            if (unknown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 12),
                child: Text(
                  'Punched today but no student has the ID: '
                  '${unknown.map((u) => '${u['machineId']} (${formatHm(u['time'] as String)})').join(', ')}',
                  style: const TextStyle(
                    color: AppColors.warning,
                    fontSize: 13,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _smsCard(String mode) {
    const options = {
      'absent': 'Absent only',
      'present': 'Present only',
      'both': 'Both present and absent',
      'off': 'No SMS',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'Parent SMS from fingerprint attendance',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
            RadioGroup<String>(
              groupValue: mode,
              onChanged: (v) {
                if (v != null && v != mode) _setSms(v);
              },
              child: Column(
                children: [
                  for (final e in options.entries)
                    RadioListTile<String>(
                      value: e.key,
                      dense: true,
                      title: Text(e.value),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'SMS wait in Pending SMS; send them from your phone with one tap. '
                'Present SMS go when a student punches; absent SMS at the class '
                'cutoff time (set it per class: Classes → hold a class).'
                '${mode == 'present' || mode == 'both' ? '\n⚠ Present SMS = one SMS per student every day. Many SIM plans allow only ~100 SMS a day.' : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _studentsCard(Map<String, dynamic> d, Map<String, dynamic> data) {
    final waiting = (d['waiting'] as num?)?.toInt() ?? 0;
    final failed = (d['failed'] as num?)?.toInt() ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Students on the machine',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '${data['students']} students. Each has a Machine ID '
              '(shown in the student\'s details).',
              style: const TextStyle(fontSize: 13),
            ),
            if (waiting > 0)
              Text(
                '$waiting waiting to reach the machine…',
                style: const TextStyle(fontSize: 13, color: AppColors.warning),
              ),
            if (failed > 0)
              Text(
                '$failed could not be added on the machine.',
                style: const TextStyle(fontSize: 13, color: AppColors.danger),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _sendStudents(d),
                icon: const Icon(Icons.send_to_mobile_outlined),
                label: const Text('SEND STUDENTS TO MACHINE'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _printList,
                icon: const Icon(Icons.print_outlined),
                label: const Text('PRINT MACHINE ID LIST'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _helpCard() => const Card(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: Text(
        'How it works\n'
        '• A punch marks the student present in all their classes, within seconds.\n'
        '• At a class\'s cutoff time, students who did not punch are marked absent '
        '(only if someone of that class punched — holidays stay empty).\n'
        '• A punch after the cutoff changes absent to present (late).\n'
        '• A teacher\'s own mark is never changed by the machine.',
        style: TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4),
      ),
    ),
  );
}
