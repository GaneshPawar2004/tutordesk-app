import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import 'format.dart';

pw.ThemeData? _theme;

/// Noto Sans (bundled) supports the rupee symbol used by fee amounts.
/// Noto Sans theme shared by Kaksha PDFs.
Future<pw.ThemeData> pdfTheme() => _pdfTheme();

Future<pw.ThemeData> _pdfTheme() async => _theme ??= pw.ThemeData.withFont(
  base: pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')),
  bold: pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')),
);

String _money(num v) {
  final text = v == v.roundToDouble()
      ? v.toInt().toString()
      : v.toStringAsFixed(2);
  final pieces = text.split('.');
  var digits = pieces.first;
  final sign = digits.startsWith('-') ? '-' : '';
  if (sign.isNotEmpty) digits = digits.substring(1);
  if (digits.length > 3) {
    final lastThree = digits.substring(digits.length - 3);
    var lead = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (lead.length > 2) {
      groups.insert(0, lead.substring(lead.length - 2));
      lead = lead.substring(0, lead.length - 2);
    }
    if (lead.isNotEmpty) groups.insert(0, lead);
    digits = '${groups.join(',')},$lastThree';
  }
  return '₹$sign$digits${pieces.length == 1 ? '' : '.${pieces[1]}'}';
}

/// Builds a one-page A5 fee receipt for [payment] of [student].
Future<Uint8List> buildReceiptPdf(Student student, FeePayment payment) async {
  final theme = await _pdfTheme();
  final logo = await appState.logoBytes();
  final className = appState.classById(student.classId)?.name ?? '';
  final institute = appState.instituteName.trim();
  const navy = PdfColor.fromInt(0xFF123665);
  const blue = PdfColor.fromInt(0xFF2457A6);
  const ink = PdfColor.fromInt(0xFF101B32);
  const muted = PdfColor.fromInt(0xFF52627A);
  const line = PdfColor.fromInt(0xFFB7C8E2);
  const paleBlue = PdfColor.fromInt(0xFFEAF2FF);
  const green = PdfColor.fromInt(0xFF13834B);
  const paleGreen = PdfColor.fromInt(0xFFE1F8E9);

  pw.Widget sectionHeader(String title) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: pw.BoxDecoration(
      color: navy,
      borderRadius: const pw.BorderRadius.only(
        topLeft: pw.Radius.circular(5),
        topRight: pw.Radius.circular(5),
      ),
    ),
    child: pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 10,
        color: PdfColors.white,
        fontWeight: pw.FontWeight.bold,
      ),
    ),
  );

  pw.Widget studentField(String label, String value) => pw.Expanded(
    child: pw.RichText(
      text: pw.TextSpan(
        children: [
          pw.TextSpan(
            text: '$label   :   ',
            style: const pw.TextStyle(fontSize: 8.5, color: muted),
          ),
          pw.TextSpan(
            text: value.isEmpty ? '—' : value,
            style: pw.TextStyle(
              fontSize: 9.5,
              color: ink,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  );

  pw.TableRow amountRow(String label, String amount, {bool balance = false}) =>
      pw.TableRow(
        decoration: pw.BoxDecoration(
          color: balance ? paleBlue : PdfColors.white,
        ),
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: pw.Text(
              label,
              style: pw.TextStyle(
                fontSize: 9.5,
                color: ink,
                fontWeight: balance ? pw.FontWeight.bold : null,
              ),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: pw.Text(
              amount,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                fontSize: 9.5,
                color: balance ? blue : ink,
                fontWeight: balance ? pw.FontWeight.bold : null,
              ),
            ),
          ),
        ],
      );

  final receiptNumber =
      payment.receiptNo?.toString().padLeft(5, '0') ??
      payment.id.substring(0, 8).toUpperCase();
  final doc = pw.Document(
    theme: theme,
    title: 'Payment receipt $receiptNumber',
  );
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.fromLTRB(22, 20, 22, 18),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Institute masthead with a square logo and contact details.
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (logo != null) ...[
                pw.Container(
                  width: 54,
                  height: 54,
                  padding: const pw.EdgeInsets.all(2),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.white,
                    border: pw.Border.all(color: line, width: .6),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.Image(
                    pw.MemoryImage(Uint8List.fromList(logo)),
                    fit: pw.BoxFit.contain,
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Container(width: 1, height: 54, color: navy),
                pw.SizedBox(width: 9),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      institute.isEmpty ? 'Kaksha Institute' : institute,
                      maxLines: 2,
                      style: pw.TextStyle(
                        fontSize: 14,
                        color: navy,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (appState.instituteAddress.trim().isNotEmpty)
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(top: 3),
                        child: pw.Text(
                          appState.instituteAddress.trim(),
                          maxLines: 2,
                          style: const pw.TextStyle(
                            fontSize: 7.5,
                            color: muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (appState.institutePhone.trim().isNotEmpty) ...[
                pw.SizedBox(width: 8),
                pw.Container(width: 1, height: 48, color: line),
                pw.SizedBox(width: 8),
                pw.SizedBox(
                  width: 82,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'PHONE',
                        style: const pw.TextStyle(fontSize: 6, color: muted),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        appState.institutePhone.trim(),
                        maxLines: 2,
                        style: const pw.TextStyle(fontSize: 8, color: navy),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(height: 1.2, color: navy),
          pw.SizedBox(height: 9),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 7),
            decoration: pw.BoxDecoration(
              color: navy,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Center(
              child: pw.Text(
                'PAYMENT RECEIPT',
                style: pw.TextStyle(
                  fontSize: 16,
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  letterSpacing: .4,
                ),
              ),
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.RichText(
                      text: pw.TextSpan(
                        children: [
                          const pw.TextSpan(
                            text: 'Receipt No.     :   ',
                            style: pw.TextStyle(fontSize: 9, color: ink),
                          ),
                          pw.TextSpan(
                            text: '#$receiptNumber',
                            style: pw.TextStyle(
                              fontSize: 10,
                              color: ink,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Receipt Date     :   ${formatDate(payment.paidAt)}',
                      style: const pw.TextStyle(fontSize: 9, color: ink),
                    ),
                  ],
                ),
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: pw.BoxDecoration(
                  color: paleGreen,
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFF8BE5AA),
                    width: .7,
                  ),
                  borderRadius: pw.BorderRadius.circular(18),
                ),
                child: pw.Text(
                  'PAID',
                  style: pw.TextStyle(
                    fontSize: 10,
                    color: green,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 9),
            child: pw.Container(height: .7, color: line),
          ),
          // Student information panel.
          pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: line, width: .8),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                sectionHeader('STUDENT DETAILS'),
                pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(9, 9, 9, 10),
                  child: pw.Column(
                    children: [
                      pw.Row(
                        children: [
                          studentField('Student Name', student.name),
                          pw.SizedBox(width: 9),
                          studentField('Class', className),
                        ],
                      ),
                      pw.SizedBox(height: 8),
                      pw.Row(
                        children: [
                          studentField('Roll Number', student.rollNo),
                          pw.SizedBox(width: 9),
                          studentField('Parent / Guardian', student.fatherName),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 11),
          // Amount and balance table.
          pw.Container(
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: line, width: .8),
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                sectionHeader('PAYMENT DETAILS'),
                pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(9, 8, 9, 7),
                  child: pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Text(
                          'Amount Received',
                          style: pw.TextStyle(
                            fontSize: 12,
                            color: navy,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                      ),
                      pw.Text(
                        _money(payment.amount),
                        style: pw.TextStyle(
                          fontSize: 16,
                          color: navy,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(7, 0, 7, 8),
                  child: pw.Table(
                    border: pw.TableBorder.all(color: line, width: .55),
                    columnWidths: {
                      0: const pw.FlexColumnWidth(2.6),
                      1: const pw.FlexColumnWidth(1),
                    },
                    children: [
                      pw.TableRow(
                        decoration: const pw.BoxDecoration(color: navy),
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            child: pw.Text(
                              'Description',
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                color: PdfColors.white,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            child: pw.Text(
                              'Amount (₹)',
                              textAlign: pw.TextAlign.right,
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                color: PdfColors.white,
                                fontWeight: pw.FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (student.hasMonthlyFee)
                        amountRow(
                          'Monthly fees (${student.monthsBilled} month(s))',
                          _money(student.monthlyFee * student.monthsBilled),
                        ),
                      amountRow('Total Fees', _money(student.totalFees)),
                      amountRow('Paid to Date', _money(student.feesPaid)),
                      amountRow(
                        'Balance Due',
                        _money(student.feesDue),
                        balance: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (payment.note.trim().isNotEmpty ||
              payment.collectedBy.trim().isNotEmpty) ...[
            pw.SizedBox(height: 7),
            if (payment.note.trim().isNotEmpty)
              pw.Text(
                'Note: ${payment.note.trim()}',
                style: const pw.TextStyle(fontSize: 8.5, color: muted),
              ),
            if (payment.collectedBy.trim().isNotEmpty)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Text(
                  'Received by: ${payment.collectedBy}',
                  style: const pw.TextStyle(fontSize: 8.5, color: muted),
                ),
              ),
          ],
          pw.SizedBox(height: 10),
          pw.Container(height: .7, color: line),
          pw.SizedBox(height: 8),
          pw.Center(
            child: pw.Column(
              children: [
                pw.Text(
                  'Thank you!',
                  style: pw.TextStyle(
                    fontSize: 19,
                    color: navy,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Your payment has been successfully received.',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 8, color: muted),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      institute.isEmpty ? 'Kaksha' : institute,
                      maxLines: 2,
                      style: pw.TextStyle(
                        fontSize: 9,
                        color: navy,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Generated with Kaksha',
                      style: const pw.TextStyle(fontSize: 7, color: muted),
                    ),
                  ],
                ),
              ),
              pw.Column(
                children: [
                  pw.Container(width: 68, height: .6, color: navy),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    'Authorized Signatory',
                    style: const pw.TextStyle(fontSize: 6.5, color: muted),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(height: 4, color: navy),
        ],
      ),
    ),
  );
  return doc.save();
}

String _fileName(Student s, FeePayment p) =>
    'Receipt-${p.receiptNo ?? ''}-${s.name.replaceAll(RegExp(r'[^\w]+'), '_')}.pdf';

/// Opens the share sheet with the receipt PDF (WhatsApp, email, save…).
Future<void> shareReceiptPdf(Student s, FeePayment p) async =>
    Printing.sharePdf(
      bytes: await buildReceiptPdf(s, p),
      filename: _fileName(s, p),
    );

/// Opens the phone's print screen (printer or "Save as PDF").
Future<void> printReceiptPdf(Student s, FeePayment p) async =>
    Printing.layoutPdf(
      name: _fileName(s, p),
      format: PdfPageFormat.a5,
      onLayout: (_) => buildReceiptPdf(s, p),
    );
