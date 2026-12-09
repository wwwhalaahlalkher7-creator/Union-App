import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart' as xlsx;
import 'package:trinex_admin/src/features/imports/admin_import_parser.dart';

void main() {
  group('AdminImportParser', () {
    test('parses Arabic student CSV headers and resolves department and semester names', () {
      const csv = 'الرقم الجامعي,الاسم الكامل,البريد الإلكتروني,القسم,الفصل الدراسي\n'
          '2026001,طالب تجريبي,test@example.com,الهندسة المدنية,الفصل الأول';
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        filename: 'students.csv',
        kind: 'students',
        departments: const [
          {'id': 'dep-civil', 'name_ar': 'الهندسة المدنية', 'code': 'CIV'},
        ],
        semesters: const [
          {'id': 'sem-1', 'name_ar': 'الفصل الأول', 'academic_year': '2026', 'number': 1},
        ],
      );
      expect(rows, hasLength(1));
      expect(rows.single['student_number'], '2026001');
      expect(rows.single['full_name'], 'طالب تجريبي');
      expect(rows.single['department_id'], 'dep-civil');
      expect(rows.single['current_semester_id'], 'sem-1');
      expect(rows.single['rowNumber'], 2);
    });

    test('background isolate parser matches the canonical parser output', () async {
      const csv = 'student_number,full_name,department\n2026010,Isolate Student,CIV';
      final request = AdminImportParseRequest(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        filename: 'students.csv',
        kind: 'students',
        departments: const [
          {'id': 'dep-civil', 'code': 'CIV'},
        ],
      );
      final backgroundRows = await compute<AdminImportParseRequest, List<Map<String, dynamic>>>(
        parseAdminImportInBackground,
        request,
        debugLabel: 'admin-import-test-parse',
      );
      final directRows = AdminImportParser.parse(
        bytes: request.bytes,
        filename: request.filename,
        kind: request.kind,
        departments: request.departments,
        semesters: request.semesters,
        subjects: request.subjects,
      );
      expect(backgroundRows, equals(directRows));
    });

    test('auto-detects semicolon CSV, preserves leading zeros, and retains source row numbers', () {
      const csv = '\uFEFFstudent_number;full_name;department\n\n0000123;Leading Zero Student;CIV';
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        filename: 'students.csv',
        kind: 'students',
      );
      expect(rows, hasLength(1));
      expect(rows.single['student_number'], '0000123');
      expect(rows.single['rowNumber'], 3);
    });

    test('parses CSV files with Windows CRLF line endings', () {
      const csv = 'student_number,full_name,department\r\n'
          '2026005,CRLF Student,CIV\r\n';
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        filename: 'students.csv',
        kind: 'students',
      );
      expect(rows, hasLength(1));
      expect(rows.single['student_number'], '2026005');
      expect(rows.single['full_name'], 'CRLF Student');
    });

    test('parses schedule aliases, Arabic weekdays and Excel fractional times', () {
      const csv = 'الفصل,القسم,المادة,اليوم,من,إلى,القاعة,المحاضر\n'
          'الفصل الأول,الهندسة المدنية,MTH101,الأحد,0.375,0.4166667,A1,د. أحمد';
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        filename: 'schedule.csv',
        kind: 'schedules',
        departments: const [
          {'id': 'dep-civil', 'name_ar': 'الهندسة المدنية', 'code': 'CIV'},
        ],
        semesters: const [
          {'id': 'sem-1', 'name_ar': 'الفصل الأول'},
        ],
        subjects: const [
          {'id': 'sub-1', 'name_ar': 'رياضيات', 'code': 'MTH101'},
        ],
      );
      expect(rows, hasLength(1));
      expect(rows.single['semester_id'], 'sem-1');
      expect(rows.single['department_id'], 'dep-civil');
      expect(rows.single['subject_id'], 'sub-1');
      expect(rows.single['day_of_week'], 0);
      expect(rows.single['start_time'], '09:00');
      expect(rows.single['end_time'], '10:00');
      expect(rows.single['room'], 'A1');
    });

    test('reads typed XLSX cells instead of their debug representation', () {
      final workbook = xlsx.Excel.createExcel();
      workbook.appendRow('Sheet1', [
        xlsx.TextCellValue('student_number'),
        xlsx.TextCellValue('full_name'),
        xlsx.TextCellValue('department'),
      ]);
      workbook.appendRow('Sheet1', [
        const xlsx.IntCellValue(2026002),
        xlsx.TextCellValue('طالب من إكسل'),
        xlsx.TextCellValue('CIV'),
      ]);
      final bytes = workbook.encode();
      expect(bytes, isNotNull);
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(bytes!),
        filename: 'students.xlsx',
        kind: 'students',
        departments: const [
          {'id': 'dep-civil', 'code': 'CIV', 'name_ar': 'الهندسة المدنية'},
        ],
      );
      expect(rows, hasLength(1));
      expect(rows.single['student_number'], '2026002');
      expect(rows.single['full_name'], 'طالب من إكسل');
      expect(rows.single['department_id'], 'dep-civil');
    });

    test('normalizes whole-number XLSX doubles for student numbers', () {
      final workbook = xlsx.Excel.createExcel();
      workbook.appendRow('Sheet1', [
        xlsx.TextCellValue('student_number'),
        xlsx.TextCellValue('full_name'),
        xlsx.TextCellValue('department'),
      ]);
      workbook.appendRow('Sheet1', [
        const xlsx.DoubleCellValue(2026004.0),
        xlsx.TextCellValue('طالب رقم إكسل عشري'),
        xlsx.TextCellValue('CIV'),
      ]);
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(workbook.encode()!),
        filename: 'students.xlsx',
        kind: 'students',
        departments: const [
          {'id': 'dep-civil', 'code': 'CIV'},
        ],
      );
      expect(rows.single['student_number'], '2026004');
    });

    test('converts typed XLSX time cells to HH:MM', () {
      final workbook = xlsx.Excel.createExcel();
      workbook.appendRow('Sheet1', [
        xlsx.TextCellValue('semester'),
        xlsx.TextCellValue('department'),
        xlsx.TextCellValue('subject'),
        xlsx.TextCellValue('day_of_week'),
        xlsx.TextCellValue('start_time'),
        xlsx.TextCellValue('end_time'),
      ]);
      workbook.appendRow('Sheet1', [
        xlsx.TextCellValue('sem-1'),
        xlsx.TextCellValue('dep-1'),
        xlsx.TextCellValue('sub-1'),
        const xlsx.IntCellValue(0),
        const xlsx.TimeCellValue(hour: 9, minute: 30),
        const xlsx.DateTimeCellValue(year: 2026, month: 12, day: 8, hour: 10, minute: 45),
      ]);
      final rows = AdminImportParser.parse(
        bytes: Uint8List.fromList(workbook.encode()!),
        filename: 'schedules.xlsx',
        kind: 'schedules',
      );
      expect(rows.single['start_time'], '09:30');
      expect(rows.single['end_time'], '10:45');
    });

    test('rejects formula cells rather than importing formula text', () {
      final workbook = xlsx.Excel.createExcel();
      workbook.appendRow('Sheet1', [
        xlsx.TextCellValue('student_number'),
        xlsx.TextCellValue('full_name'),
        xlsx.TextCellValue('department'),
      ]);
      workbook.appendRow('Sheet1', [
        const xlsx.IntCellValue(2026003),
        const xlsx.FormulaCellValue('CONCAT("طالب", " تجريبي")'),
        xlsx.TextCellValue('CIV'),
      ]);
      expect(
        () => AdminImportParser.parse(
          bytes: Uint8List.fromList(workbook.encode()!),
          filename: 'students.xlsx',
          kind: 'students',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects legacy XLS extension clearly', () {
      expect(
        () => AdminImportParser.parse(
          bytes: Uint8List.fromList(utf8.encode('a,b\n1,2')),
          filename: 'students.xls',
          kind: 'students',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects missing required columns before contacting the API', () {
      expect(
        () => AdminImportParser.parse(
          bytes: Uint8List.fromList(utf8.encode('الاسم,القسم\nطالب,الهندسة')),
          filename: 'students.csv',
          kind: 'students',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects files that exceed the per-request row limit', () {
      final csv = StringBuffer('student_number,full_name,department_id\n');
      for (var i = 0; i < 251; i++) {
        csv.writeln('$i,Student $i,dep-1');
      }
      expect(
        () => AdminImportParser.parse(
          bytes: Uint8List.fromList(utf8.encode(csv.toString())),
          filename: 'students.csv',
          kind: 'students',
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
