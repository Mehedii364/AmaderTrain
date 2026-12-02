import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../l10n/app_strings.dart';
import '../models/train.dart';
import 'journey_share_helpers.dart';

/// Offline timetable PDF (v2.0.9 feature C) — an A4 document for one
/// train, generated entirely on-device from the bundled TT-54 data
/// with the pdf + printing packages.
///
/// Honesty rules, same as the screens:
/// - A stop without a verified time prints `stop_time_unverified`.
/// - Distances print only when the timetable has them.
/// - Every fare carries its source label (published chart vs
///   computed official rate vs unverified); a fare date prints only
///   when the dataset has one.
/// - The footer carries the Time Table 54 note and the credit
///   MD. MEHEDI HASAN (Mehedi364).
class TimetablePdfService {
  const TimetablePdfService();

  static const String _regularFontAsset =
      'assets/fonts/NotoSansBengali-Regular.ttf';
  static const String _boldFontAsset =
      'assets/fonts/NotoSansBengali-Bold.ttf';

  static const PdfColor _green = PdfColor.fromInt(0xFF1B4332);
  static const PdfColor _greenDark = PdfColor.fromInt(0xFF081C15);
  static const PdfColor _gold = PdfColor.fromInt(0xFFC9A227);
  static const PdfColor _ivory = PdfColor.fromInt(0xFFFAF6EF);
  static const PdfColor _border = PdfColor.fromInt(0xFFD8D2C4);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5A6B60);

  static pw.Font? _regularFont;
  static pw.Font? _boldFont;

  /// Loads the bundled Noto Sans Bengali fonts (registered in
  /// pubspec) so Bangla renders in the PDF. Falls back to Helvetica
  /// if the assets are missing — generation never crashes on fonts.
  static Future<void> _loadFonts() async {
    if (_regularFont != null && _boldFont != null) return;
    try {
      _regularFont = pw.Font.ttf(await rootBundle.load(_regularFontAsset));
      _boldFont = pw.Font.ttf(await rootBundle.load(_boldFontAsset));
    } catch (_) {
      _regularFont = pw.Font.helvetica();
      _boldFont = pw.Font.helveticaBold();
    }
  }

  static String fileNameFor(TrainDetail detail) =>
      'amader-train-${safeFileSlug(detail.train.trainNumber)}'
      '-timetable.pdf';

  /// Builds the PDF bytes for [detail] in [language].
  Future<Uint8List> buildTimetablePdf({
    required TrainDetail detail,
    required AppStrings strings,
    required String language,
    DateTime? generatedAt,
  }) async {
    await _loadFonts();
    final generated = generatedAt ?? DateTime.now();
    final train = detail.train;
    final stops = sortedStops(detail);
    final trainName = train.nameFor(language);
    // The app-name string carries a train emoji; PDF fonts have no
    // emoji glyph, so strip it for the document.
    final appName = strings.appName.replaceAll('🚆', '').trim();

    final document = pw.Document(
      title: '${strings.get('pdf_title')} — $trainName '
          '(${train.trainNumber})',
      author: 'MD. MEHEDI HASAN',
      creator: 'Amader Train',
      theme: pw.ThemeData.withFont(
        base: _regularFont!,
        bold: _boldFont!,
      ),
    );

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        header: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: _gold, width: 1.2),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                appName,
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: _green,
                ),
              ),
              pw.Text(
                '$trainName (${train.trainNumber})',
                style: const pw.TextStyle(fontSize: 9, color: _muted),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Divider(color: _border, thickness: 0.6),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  strings.get('pdf_tt54_note'),
                  style: const pw.TextStyle(fontSize: 8, color: _muted),
                ),
                pw.Text(
                  strings.get('pdf_page', {
                    'page': '${context.pageNumber}',
                    'total': '${context.pagesCount}',
                  }),
                  style: const pw.TextStyle(fontSize: 8, color: _muted),
                ),
              ],
            ),
            pw.SizedBox(height: 2),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  strings.get('pdf_credit_by'),
                  style: pw.TextStyle(
                    fontSize: 8,
                    fontWeight: pw.FontWeight.bold,
                    color: _green,
                  ),
                ),
                pw.Text(
                  strings.get('pdf_generated_on', {
                    'date': formatDateLong(generated, language),
                  }),
                  style: const pw.TextStyle(fontSize: 8, color: _muted),
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          _titleBlock(detail, stops, strings, language, trainName),
          pw.SizedBox(height: 14),
          if (stops.isEmpty) ...[
            pw.Text(
              strings.scheduleNotAvailable,
              style: pw.TextStyle(
                fontSize: 12,
                fontWeight: pw.FontWeight.bold,
                color: _greenDark,
              ),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              strings.get('schedule_not_available_detail'),
              style: const pw.TextStyle(fontSize: 9.5),
            ),
          ] else ...[
            _sectionTitle(strings.get('stops')),
            pw.SizedBox(height: 6),
            _stopsTable(stops, strings, language),
            pw.SizedBox(height: 16),
            _sectionTitle(strings.get('fares')),
            pw.SizedBox(height: 4),
            pw.Text(
              strings.get('fare_note'),
              style: const pw.TextStyle(fontSize: 8.5, color: _muted),
            ),
            pw.SizedBox(height: 8),
            ..._faresSection(detail, stops, strings, language),
          ],
          pw.SizedBox(height: 16),
          pw.Text(
            strings.disclaimer,
            style: const pw.TextStyle(fontSize: 8.5, color: _muted),
          ),
        ],
      ),
    );

    return document.save();
  }

  /// Generates the PDF and opens the platform share sheet
  /// (save / send). Returns the printing plugin's result; throws
  /// only when generation itself fails.
  Future<bool> shareTimetablePdf({
    required TrainDetail detail,
    required AppStrings strings,
    required String language,
  }) async {
    final bytes = await buildTimetablePdf(
      detail: detail,
      strings: strings,
      language: language,
    );
    return Printing.sharePdf(
      bytes: bytes,
      filename: fileNameFor(detail),
      subject: '${strings.get('pdf_title')} — '
          '${detail.train.nameFor(language)} '
          '(${detail.train.trainNumber})',
    );
  }

  /// Generates the PDF and opens the print/preview screen.
  Future<bool> printTimetablePdf({
    required TrainDetail detail,
    required AppStrings strings,
    required String language,
  }) {
    return Printing.layoutPdf(
      onLayout: (_) => buildTimetablePdf(
        detail: detail,
        strings: strings,
        language: language,
      ),
      name: fileNameFor(detail),
    );
  }

  pw.Widget _titleBlock(
    TrainDetail detail,
    List<TrainStop> stops,
    AppStrings strings,
    String language,
    String trainName,
  ) {
    final train = detail.train;
    final offDay = (train.offDay != null && train.offDay!.isNotEmpty)
        ? '${strings.get('off_day')}: ${strings.weekdayLabel(train.offDay)}'
        : strings.get('no_off_day');
    final sourceName = train.sourceName;
    final checkedDate = dateOnlyLabel(train.scheduleUpdatedAt);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          strings.get('pdf_title'),
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: pw.FontWeight.bold,
            color: _gold,
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          '$trainName (${train.trainNumber})',
          style: pw.TextStyle(
            fontSize: 20,
            fontWeight: pw.FontWeight.bold,
            color: _green,
          ),
        ),
        if (stops.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          pw.Text(
            '${strings.get('from_station')}: '
            '${stops.first.station.nameFor(language)} · '
            '${strings.get('to_station')}: '
            '${stops.last.station.nameFor(language)}',
            style: const pw.TextStyle(fontSize: 11),
          ),
        ],
        pw.SizedBox(height: 3),
        pw.Text(
          offDay,
          style: const pw.TextStyle(fontSize: 10, color: _muted),
        ),
        if (sourceName != null && sourceName.isNotEmpty) ...[
          pw.SizedBox(height: 3),
          pw.Text(
            checkedDate != null
                ? strings.get('timetable_last_checked', {
                    'date': checkedDate,
                    'name': sourceName,
                  })
                : strings.get('timetable_last_checked_no_date', {
                    'name': sourceName,
                  }),
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ],
      ],
    );
  }

  pw.Widget _sectionTitle(String text) {
    return pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 13,
        fontWeight: pw.FontWeight.bold,
        color: _green,
      ),
    );
  }

  pw.Widget _stopsTable(
    List<TrainStop> stops,
    AppStrings strings,
    String language,
  ) {
    final headerStyle = pw.TextStyle(
      fontSize: 9,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    );
    const cellStyle = pw.TextStyle(fontSize: 9);
    pw.Widget headerCell(String text) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 4,
          ),
          child: pw.Text(text, style: headerStyle),
        );
    pw.Widget cell(String text) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 3,
          ),
          child: pw.Text(text, style: cellStyle),
        );

    return pw.Table(
      columnWidths: const {
        0: pw.FixedColumnWidth(26),
        1: pw.FlexColumnWidth(3),
        2: pw.FlexColumnWidth(1.6),
        3: pw.FlexColumnWidth(1.6),
        4: pw.FlexColumnWidth(1.2),
        5: pw.FlexColumnWidth(0.8),
      },
      border: pw.TableBorder.all(color: _border, width: 0.5),
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _green),
          children: [
            headerCell('#'),
            headerCell(strings.get('stations')),
            headerCell(strings.get('arrival')),
            headerCell(strings.get('departure')),
            headerCell(strings.get('distance')),
            headerCell(strings.get('pdf_day')),
          ],
        ),
        for (var i = 0; i < stops.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _ivory : PdfColors.white,
            ),
            children: [
              cell('${stops[i].stopSequence}'),
              cell(stops[i].station.nameFor(language)),
              cell(
                stopTimeLabel(stops[i].arrivalTime) ??
                    strings.get('stop_time_unverified'),
              ),
              cell(
                stopTimeLabel(stops[i].departureTime) ??
                    strings.get('stop_time_unverified'),
              ),
              cell(formatDistanceKm(stops[i].distanceKm, strings)),
              cell(
                stops[i].dayOffset > 0 ? '+${stops[i].dayOffset}' : '—',
              ),
            ],
          ),
      ],
    );
  }

  List<pw.Widget> _faresSection(
    TrainDetail detail,
    List<TrainStop> stops,
    AppStrings strings,
    String language,
  ) {
    final legs = sortedFareLegs(detail);
    if (legs.isEmpty) {
      return [
        pw.Text(
          strings.get('pdf_no_fares'),
          style: const pw.TextStyle(fontSize: 9.5),
        ),
      ];
    }
    final widgets = <pw.Widget>[];
    for (final leg in legs) {
      final fromName = resolveFareStationName(leg.fromLabel, stops, language);
      final toName = resolveFareStationName(leg.toLabel, stops, language);
      widgets.add(
        pw.Text(
          '${strings.get('from_station')}: $fromName · '
          '${strings.get('to_station')}: $toName',
          style: pw.TextStyle(
            fontSize: 10.5,
            fontWeight: pw.FontWeight.bold,
            color: _greenDark,
          ),
        ),
      );
      widgets.add(pw.SizedBox(height: 4));
      widgets.add(_faresTable(leg.fares, strings));
      widgets.add(pw.SizedBox(height: 12));
    }
    return widgets;
  }

  pw.Widget _faresTable(List<Fare> fares, AppStrings strings) {
    final headerStyle = pw.TextStyle(
      fontSize: 9,
      fontWeight: pw.FontWeight.bold,
      color: PdfColors.white,
    );
    const cellStyle = pw.TextStyle(fontSize: 9);
    pw.Widget headerCell(String text) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 4,
          ),
          child: pw.Text(text, style: headerStyle),
        );
    pw.Widget cell(String text, {bool bold = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 3,
          ),
          child: pw.Text(
            text,
            style: bold
                ? pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  )
                : cellStyle,
          ),
        );

    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(2),
        1: pw.FlexColumnWidth(1.1),
        2: pw.FlexColumnWidth(2.6),
      },
      border: pw.TableBorder.all(color: _border, width: 0.5),
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: _green),
          children: [
            headerCell(strings.get('class')),
            headerCell(strings.get('fare')),
            headerCell(strings.get('pdf_source')),
          ],
        ),
        for (var i = 0; i < fares.length; i++)
          pw.TableRow(
            decoration: pw.BoxDecoration(
              color: i.isOdd ? _ivory : PdfColors.white,
            ),
            children: [
              cell(fareClassLabel(fares[i].travelClass, strings)),
              cell(
                '${strings.get('taka')}${formatFareBdt(fares[i].fareBdt)}',
                bold: true,
              ),
              cell(_fareSourceText(fares[i], strings)),
            ],
          ),
      ],
    );
  }

  String _fareSourceText(Fare fare, AppStrings strings) {
    final parts = <String>[strings.get(fareSourceKey(fare))];
    final fareDate = dateOnlyLabel(fare.fareUpdatedAt);
    if (fareDate != null) {
      parts.add(strings.get('fare_updated', {'date': fareDate}));
    }
    final distance = fare.fareDistanceKm;
    if (distance != null) {
      parts.add(
        strings.get('fare_distance', {
          'km': distance == distance.roundToDouble()
              ? distance.toInt().toString()
              : distance.toStringAsFixed(1),
        }),
      );
    }
    return parts.join(' · ');
  }
}
