import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart' as xlsx;

/// Sendable inputs for parsing a file on a background isolate.
/// All fields contain only typed bytes and primitive/list/map data.
class AdminImportParseRequest {
  const AdminImportParseRequest({
    required this.bytes,
    required this.filename,
    required this.kind,
    this.departments = const [],
    this.semesters = const [],
    this.subjects = const [],
  });

  final Uint8List bytes;
  final String filename;
  final String kind;
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> semesters;
  final List<Map<String, dynamic>> subjects;
}

/// Top-level entry point so Flutter can run the pure parser outside the UI
/// isolate. It deliberately calls the same parser to preserve output rules.
List<Map<String, dynamic>> parseAdminImportInBackground(AdminImportParseRequest request) =>
    AdminImportParser.parse(
      bytes: request.bytes,
      filename: request.filename,
      kind: request.kind,
      departments: request.departments,
      semesters: request.semesters,
      subjects: request.subjects,
    );

/// Parses supported spreadsheet files into the canonical rows accepted by the
/// protected /admin/imports preview endpoints. No data is uploaded by this class.
abstract final class AdminImportParser {
  static const maxRows = 250;

  static List<Map<String, dynamic>> parse({
    required Uint8List bytes,
    required String filename,
    required String kind,
    List<Map<String, dynamic>> departments = const [],
    List<Map<String, dynamic>> semesters = const [],
    List<Map<String, dynamic>> subjects = const [],
  }) {
    if (bytes.isEmpty) { throw const FormatException('الملف فارغ.'); }
    if (bytes.length > 8 * 1024 * 1024) {
      throw const FormatException('حجم الملف يتجاوز الحد المسموح به وهو 8 ميجابايت.');
    }
    final extension = filename.toLowerCase().split('.').last;
    final List<List<dynamic>> table;
    if (extension == 'csv') {
      final text = utf8.decode(bytes).replaceFirst('\uFEFF', '');
      // CSV exports commonly use LF on Unix and CRLF on Windows. The csv
      // package defaults to CRLF, so normalize line endings before parsing to
      // avoid treating an LF-only file as one single row.
      final normalizedText = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
      table = const CsvToListConverter(
        eol: '\n',
        shouldParseNumbers: false,
        allowInvalid: true,
      ).convert(normalizedText);
    } else if (extension == 'xlsx') {
      final workbook = xlsx.Excel.decodeBytes(bytes);
      if (workbook.tables.isEmpty) { throw const FormatException('لم يتم العثور على ورقة بيانات داخل الملف.'); }
      final sheet = workbook.tables.values.first;
      // excel 4.x exposes typed CellValue objects, not primitive values.
      // Keep those values until _cellText converts them deliberately.
      table = sheet.rows.map((row) => row.map((cell) => cell?.value).toList()).toList();
    } else {
      throw const FormatException('صيغة الملف غير مدعومة. استخدم CSV أو XLSX.');
    }
    if (table.length < 2) { throw const FormatException('يجب أن يحتوي الملف على صف عناوين وصف بيانات واحد على الأقل.'); }

    final headerIndex = _findHeaderRow(table);
    if (headerIndex < 0) { throw const FormatException('تعذر العثور على صف عناوين الأعمدة.'); }
    final headers = table[headerIndex].map((value) => _headerKey(_cellText(value))).toList();
    final mapping = _columnMapping(kind, headers);
    final required = kind == 'students'
        ? const ['student_number', 'full_name', 'department']
        : const ['semester', 'department', 'subject', 'day_of_week', 'start_time', 'end_time'];
    final missing = required.where((key) => !mapping.containsKey(key)).toList();
    if (missing.isNotEmpty) {
      throw FormatException('أعمدة مطلوبة غير موجودة: ${missing.map(_columnLabel).join('، ')}.');
    }

    final rows = <Map<String, dynamic>>[];
    for (var index = headerIndex + 1; index < table.length; index++) {
      final values = table[index];
      if (values.every((value) => _cellText(value).isEmpty)) { continue; }
      if (rows.length >= maxRows) {
        throw const FormatException('الملف يحتوي على أكثر من 250 صف بيانات. قسّمه إلى ملفات أصغر.');
      }
      String value(String key) {
        final column = mapping[key];
        if (column == null || column >= values.length) { return ''; }
        return _cellText(values[column]);
      }

      if (kind == 'students') {
        rows.add({
          'rowNumber': index + 1,
          'student_number': _asciiDigits(value('student_number')),
          'full_name': value('full_name'),
          'email': value('email').isEmpty ? null : value('email'),
          'department_id': _resolve(value('department'), departments),
          'current_semester_id': value('semester').isEmpty ? null : _resolve(value('semester'), semesters),
        });
      } else if (kind == 'schedules') {
        final day = _dayNumber(value('day_of_week'));
        rows.add({
          'rowNumber': index + 1,
          'semester_id': _resolve(value('semester'), semesters),
          'department_id': _resolve(value('department'), departments),
          'subject_id': _resolve(value('subject'), subjects),
          'day_of_week': day ?? value('day_of_week'),
          'start_time': _timeValue(value('start_time')),
          'end_time': _timeValue(value('end_time')),
          'room': value('room').isEmpty ? null : value('room'),
          'lecturer': value('lecturer').isEmpty ? null : value('lecturer'),
        });
      } else {
        throw const FormatException('نوع الاستيراد غير معروف.');
      }
    }
    if (rows.isEmpty) { throw const FormatException('لم يتم العثور على صفوف بيانات قابلة للاستيراد.'); }
    return rows;
  }

  static int _findHeaderRow(List<List<dynamic>> table) {
    for (var i = 0; i < table.length && i < 10; i++) {
      final values = table[i].map((value) => _headerKey(_cellText(value))).toList();
      if (values.any((value) => const {'studentnumber', 'studentid', 'الرقمالجامعي', 'رقمالطالب'}.contains(value)) ||
          values.any((value) => const {'subject', 'subjectid', 'المادة', 'اسمالمادة'}.contains(value))) { return i; }
    }
    return table.indexWhere((row) => row.any((cell) => _cellText(cell).isNotEmpty));
  }

  static Map<String, int> _columnMapping(String kind, List<String> headers) {
    final aliases = <String, List<String>>{
      'student_number': ['studentnumber', 'studentid', 'studentno', 'رقمالطالب', 'الرقمالجامعي', 'الرقمالجامعى', 'رقمالقيد'],
      'full_name': ['fullname', 'name', 'studentname', 'اسمالطالب', 'الاسمالكامل', 'الاسم'],
      'email': ['email', 'emailaddress', 'البريد', 'البريدالالكتروني', 'البريدي'],
      'department': ['department', 'departmentid', 'departmentname', 'departmentnamear', 'departmentcode', 'القسم', 'القسمالعلمي', 'القسمالاكاديمي', 'رمزالقسم'],
      'semester': ['semester', 'semesterid', 'semestername', 'currentsemester', 'الفصل', 'الفصلالدراسي', 'المستوى'],
      'subject': ['subject', 'subjectid', 'subjectname', 'subjectcode', 'المادة', 'اسمالمادة', 'رمزالمادة'],
      'day_of_week': ['day', 'dayofweek', 'weekday', 'اليوم', 'اليومالدراسي', 'ايام', 'يومالمحاضرة'],
      'start_time': ['starttime', 'start', 'from', 'وقتالبداية', 'من', 'منالساعة', 'بداية'],
      'end_time': ['endtime', 'end', 'to', 'وقتالنهاية', 'الى', 'إلى', 'الىالساعة', 'نهاية'],
      'room': ['room', 'classroom', 'hall', 'القاعة', 'رقمالقاعة'],
      'lecturer': ['lecturer', 'instructor', 'teacher', 'المحاضر', 'الدكتور', 'اسمالمحاضر'],
    };
    final wanted = kind == 'students'
        ? const ['student_number', 'full_name', 'email', 'department', 'semester']
        : const ['semester', 'department', 'subject', 'day_of_week', 'start_time', 'end_time', 'room', 'lecturer'];
    final result = <String, int>{};
    for (final field in wanted) {
      final choices = (aliases[field] ?? [field]).map(_headerKey).toSet();
      final index = headers.indexWhere((header) => choices.contains(header));
      if (index >= 0) { result[field] = index; }
    }
    return result;
  }

  static String _headerKey(String value) {
    var result = value.trim().replaceFirst('\uFEFF', '').toLowerCase();
    result = result.replaceAll(RegExp(r'[\u064B-\u065F\u0670ـ]'), '');
    result = result.replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا').replaceAll('ى', 'ي');
    return result.replaceAll(RegExp(r'[\s_\-./()]+'), '');
  }

  static String _cellText(dynamic value) {
    if (value == null) { return ''; }
    if (value is xlsx.TextCellValue) { return value.value.toString().trim(); }
    if (value is xlsx.IntCellValue) { return value.value.toString(); }
    if (value is xlsx.DoubleCellValue) {
      final number = value.value;
      return number.isFinite && number == number.truncateToDouble()
          ? number.toInt().toString()
          : number.toString();
    }
    if (value is xlsx.BoolCellValue) { return value.value ? 'true' : 'false'; }
    if (value is xlsx.TimeCellValue) {
      return '${_twoDigits(value.hour)}:${_twoDigits(value.minute)}';
    }
    if (value is xlsx.DateTimeCellValue) {
      return '${value.year.toString().padLeft(4, '0')}-${_twoDigits(value.month)}-${_twoDigits(value.day)} '
          '${_twoDigits(value.hour)}:${_twoDigits(value.minute)}';
    }
    if (value is xlsx.DateCellValue) {
      return '${value.year.toString().padLeft(4, '0')}-${_twoDigits(value.month)}-${_twoDigits(value.day)}';
    }
    if (value is xlsx.FormulaCellValue) {
      throw const FormatException(
        'لا تدعم ملفات الاستيراد الخلايا التي تحتوي على معادلات. حوّل نتائج المعادلات إلى قيم ثابتة ثم أعد المحاولة.',
      );
    }
    if (value is DateTime) {
      return '${_twoDigits(value.hour)}:${_twoDigits(value.minute)}';
    }
    return value.toString().trim();
  }

  static String _asciiDigits(String value) {
    const digits = {
      '٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4',
      '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9',
      '۰': '0', '۱': '1', '۲': '2', '۳': '3', '۴': '4',
      '۵': '5', '۶': '6', '۷': '7', '۸': '8', '۹': '9',
    };
    for (final entry in digits.entries) {
      value = value.replaceAll(entry.key, entry.value);
    }
    return value;
  }

  static String _twoDigits(int value) => value.toString().padLeft(2, '0');

  static String _resolve(String raw, List<Map<String, dynamic>> records) {
    final query = _headerKey(raw);
    if (query.isEmpty) { return ''; }
    for (final row in records) {
      final candidates = [row['id'], row['code'], row['name_ar'], row['name_en']]
          .where((value) => value != null && value.toString().trim().isNotEmpty);
      for (final candidate in candidates) {
        if (_headerKey(candidate.toString()) == query) { return row['id']?.toString() ?? raw; }
      }
      final semesterLabel = '${row['academic_year'] ?? ''} ${row['name_ar'] ?? ''} ${row['number'] ?? ''}';
      if (semesterLabel.trim().isNotEmpty && _headerKey(semesterLabel) == query) { return row['id']?.toString() ?? raw; }
    }
    return raw;
  }

  static int? _dayNumber(String raw) {
    var value = _asciiDigits(raw.trim().toLowerCase());
    final numeric = int.tryParse(value);
    if (numeric != null && numeric >= 0 && numeric <= 6) { return numeric; }
    value = _headerKey(value);
    const days = <String, int>{
      'الاحد': 0, 'sunday': 0, 'sun': 0,
      'الاثنين': 1, 'monday': 1, 'mon': 1,
      'الثلاثاء': 2, 'tuesday': 2, 'tue': 2,
      'الاربعاء': 3, 'wednesday': 3, 'wed': 3,
      'الخميس': 4, 'thursday': 4, 'thu': 4,
      'الجمعة': 5, 'friday': 5, 'fri': 5,
      'السبت': 6, 'saturday': 6, 'sat': 6,
    };
    return days[value];
  }

  static String _timeValue(String raw) {
    var value = _asciiDigits(raw.trim());
    final combinedDateTime = RegExp(r'^\d{4}-\d{2}-\d{2}\s+(\d{1,2}):(\d{2})$').firstMatch(value);
    if (combinedDateTime != null) {
      value = '${combinedDateTime.group(1)}:${combinedDateTime.group(2)}';
    }
    final lowered = value.toLowerCase().replaceAll('صباحاً', 'صباحا').replaceAll('مساءً', 'مساء');
    final direct = RegExp(r'^(\d{1,2})[:.](\d{2})(?::\d{2})?\s*(صباحا|ص|مساء|م|am|pm)?$').firstMatch(lowered);
    if (direct != null) {
      var hour = int.tryParse(direct.group(1)!) ?? -1;
      final minute = int.tryParse(direct.group(2)!) ?? -1;
      final marker = direct.group(3) ?? '';
      if (marker == 'م' || marker == 'مساء' || marker == 'pm') {
        if (hour >= 1 && hour < 12) { hour += 12; }
      } else if (marker == 'ص' || marker == 'صباحا' || marker == 'am') {
        if (hour == 12) { hour = 0; }
      }
      if (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59) {
        return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
      }
    }
    final fraction = double.tryParse(value);
    if (fraction != null && fraction >= 0 && fraction < 1) {
      final totalMinutes = (fraction * 24 * 60).round() % (24 * 60);
      return '${(totalMinutes ~/ 60).toString().padLeft(2, '0')}:${(totalMinutes % 60).toString().padLeft(2, '0')}';
    }
    return value;
  }

  static String _columnLabel(String key) => switch (key) {
    'student_number' => 'الرقم الجامعي',
    'full_name' => 'الاسم الكامل',
    'department' => 'القسم',
    'semester' => 'الفصل الدراسي',
    'subject' => 'المادة',
    'day_of_week' => 'اليوم',
    'start_time' => 'وقت البداية',
    'end_time' => 'وقت النهاية',
    _ => key,
  };
}
