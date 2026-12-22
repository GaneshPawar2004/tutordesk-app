import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../data/api.dart';
import '../../data/app_state.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../utils/receipt_pdf.dart' show pdfTheme;
import '../../widgets/common.dart';
import 'fingerprint_screen.dart';

/// "135" → "2h 15m".
String _hours(int minutes) =>
    minutes < 60 ? '${minutes}m' : '${minutes ~/ 60}h ${minutes % 60}m';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "2026-12-01" → "01 Tue".
String _dayLabel(String date) {
  final d = DateTime.parse(date);
  return '${date.substring(8)} ${_weekdays[d.weekday - 1]}';
}

/// Admin's teacher attendance from the fingerprint machine: today, a month
/// report per teacher (days, in/out, hours) and its PDF; sends teachers
/// (Machine ID + name) to the machine.
class TeacherAttendanceScreen extends StatefulWidget {
  const TeacherAttendanceScreen({super.key});

  @override
  State<TeacherAttendanceScreen> createState() =>
      _TeacherAttendanceScreenState();
}

class _TeacherAttendanceScreenState extends State<TeacherAttendanceScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  String? _month; // "YYYY-MM"; null = this month

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await api.get(
        '/staff-attendance${_month == null ? '' : '?month=$_month'}',
      );
      if (!mounted) return;
      setState(() {
        _data = Map<String, dynamic>.from(res as Map);
        _month = _data!['month'] as String;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  void _shiftMonth(int by) {
    final m = (_month ?? '').split('-').map(int.parse).toList();
    final d = DateTime(m[0], m[1] + by);
    setState(() {
      _month = '${d.year}-${d.month.toString().padLeft(2, '0')}';
      _data = null;
    });
    _load();
  }

  Future<void> _send() async {
    final res = await runApiValue(
      context,
      () => api.post('/staff-attendance/send', {}),
    );
    if (res == null || !mounted) return;
    setState(() => _data = Map<String, dynamic>.from(res as Map));
    final queued = (res['queued'] as num?)?.toInt() ?? 0;
    showNotice(
      context,
      queued > 0
          ? 'Sending $queued teachers to the machine. In about a minute their '
                'names appear on it.\n\nThen enrol each teacher\'s finger on the '
                'machine under their Machine ID (shown here).'
          : 'All teachers are already on the machine.',
      title: 'Sending teachers',
    );
  }

  /// Uses another Machine ID, e.g. the number the teacher already has on the
  /// machine (their fingerprint then works at once).
  Future<void> _changeId(Map<String, dynamic> t) async {
    final ctrl = TextEditingController(text: '${t['machineId'] ?? ''}');
    final id = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Machine ID of ${t['name']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'If this teacher is already on the machine with a fingerprint, '
              'type that number. Otherwise keep the number Kaksha gave.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Machine ID'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('CANCEL'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
    if (id == null || id <= 0 || !mounted) return;
    final res = await runApiValue(
      context,
      () => api.patch('/staff-attendance/${t['id']}', {'machineId': id}),
    );
    if (res == null || !mounted) return;
    setState(() => _data = Map<String, dynamic>.from(res as Map));
    if (_month != res['month']) _load();
    showSuccess(context, 'Machine ID changed. Press SEND TEACHERS again.');
  }

  Future<void> _printReport() async {
    final data = _data;
    if (data == null) return;
    final staff = (data['staff'] as List).cast<Map<String, dynamic>>();
    final month = formatMonth(data['month'] as String);
    final doc = pw.Document(theme: await pdfTheme());
    const small = pw.TextStyle(fontSize: 10);
    final bold = pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold);
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.Text(
            '${appState.instituteName} · Teacher attendance · $month',
            style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
          ),
        ),
        build: (_) => [
          pw.TableHelper.fromTextArray(
            headers: ['Teacher', 'Machine ID', 'Days present', 'Total hours'],
            data: [
              for (final t in staff)
                [
                  t['name'],
                  '${t['machineId'] ?? '—'}',
                  '${t['daysPresent']}',
                  _hours((t['totalMinutes'] as num).toInt()),
                ],
            ],
            cellStyle: small,
            headerStyle: bold,
          ),
          for (final t in staff)
            if ((t['days'] as List).isNotEmpty) ...[
              pw.SizedBox(height: 14),
              pw.Text(
                '${t['name']} · ${t['daysPresent']} days · '
                '${_hours((t['totalMinutes'] as num).toInt())}',
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.TableHelper.fromTextArray(
                headers: ['Date', 'In', 'Out', 'Hours'],
                data: [
                  for (final d
                      in (t['days'] as List).cast<Map<String, dynamic>>())
                    [
                      _dayLabel(d['date'] as String),
                      formatHm(d['in'] as String?),
                      d['out'] == null ? '—' : formatHm(d['out'] as String),
                      d['out'] == null
                          ? '—'
                          : _hours((d['minutes'] as num).toInt()),
                    ],
                ],
                cellStyle: small,
                headerStyle: bold,
              ),
            ],
        ],
      ),
    );
    await Printing.layoutPdf(
      name: 'Teacher-attendance-${data['month']}.pdf',
      onLayout: (_) => doc.save(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Teacher attendance'),
        actions: [
          IconButton(
            tooltip: 'Monthly report PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: data == null ? null : _printReport,
          ),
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
    final staff = (data['staff'] as List).cast<Map<String, dynamic>>();
    final thisMonth = (data['today'] as String).substring(0, 7);
    final isThisMonth = data['month'] == thisMonth;
    return [
      _machineCard(data, staff),
      const SizedBox(height: 10),
      if (isThisMonth) ...[_todayCard(staff), const SizedBox(height: 10)],
      Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _shiftMonth(-1),
          ),
          Expanded(
            child: Text(
              formatMonth(data['month'] as String),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: isThisMonth ? null : () => _shiftMonth(1),
          ),
        ],
      ),
      for (final t in staff) _teacherCard(t),
      const SizedBox(height: 8),
      Text(
        'In = first punch of the day. Out = last punch, at least '
        '${data['minOutMinutes']} minutes later.',
        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
      ),
    ];
  }

  Widget _machineCard(
    Map<String, dynamic> data,
    List<Map<String, dynamic>> staff,
  ) {
    final machine = data['machine'] as Map<String, dynamic>?;
    if (machine == null || machine['ready'] != true) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.fingerprint),
          title: const Text('Link the fingerprint machine first'),
          subtitle: const Text('Profile → Fingerprint machine'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const FingerprintScreen()),
            );
            _load();
          },
        ),
      );
    }
    final waiting = (data['waiting'] as num?)?.toInt() ?? 0;
    final notSent = staff
        .where((t) => t['active'] == true && t['onMachine'] != true)
        .length;
    final noFinger = staff
        .where((t) => t['onMachine'] == true && t['hasFinger'] != true)
        .length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Teachers on the machine',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (notSent > 0) '$notSent not sent yet',
                if (waiting > 0) '$waiting waiting for the machine',
                if (noFinger > 0) '$noFinger without a finger enrolled',
                if (notSent == 0 && waiting == 0 && noFinger == 0)
                  'All teachers are on the machine with a finger',
              ].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _send,
                icon: const Icon(Icons.send),
                label: const Text('SEND TEACHERS TO MACHINE'),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Then enrol each teacher\'s finger on the machine under their '
              'Machine ID (below).',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _todayCard(List<Map<String, dynamic>> staff) {
    final came = staff.where((t) => t['today'] != null).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Today · $came of ${staff.length} came',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            for (final t in staff)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(child: Text(t['name'] as String)),
                    if (t['today'] case final Map d)
                      Text(
                        'In ${formatHm(d['in'] as String?)}'
                        '${d['out'] == null ? '' : ' · Out ${formatHm(d['out'] as String)}'}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.success,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      const Text(
                        'Not punched',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _teacherCard(Map<String, dynamic> t) {
    final days = (t['days'] as List).cast<Map<String, dynamic>>();
    final id = t['machineId'];
    final finger = t['onMachine'] != true
        ? 'not on machine'
        : t['hasFinger'] == true
        ? 'finger enrolled'
        : 'no finger yet';
    return Card(
      child: ExpansionTile(
        shape: const Border(),
        title: Text(
          '${t['name']}${t['role'] == 'owner' ? ' (Admin)' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${t['daysPresent']} days · ${_hours((t['totalMinutes'] as num).toInt())}\n'
          'Machine ID ${id ?? '—'} · $finger',
        ),
        children: [
          if (id != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _changeId(t),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Change Machine ID'),
              ),
            ),
          if (days.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Text(
                'No punches this month',
                style: TextStyle(color: AppColors.textMuted),
              ),
            ),
          for (final d in days)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 58,
                    child: Text(_dayLabel(d['date'] as String)),
                  ),
                  Expanded(
                    child: Text(
                      'In ${formatHm(d['in'] as String?)}'
                      ' · Out ${d['out'] == null ? '—' : formatHm(d['out'] as String)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    d['out'] == null
                        ? ''
                        : _hours((d['minutes'] as num).toInt()),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
