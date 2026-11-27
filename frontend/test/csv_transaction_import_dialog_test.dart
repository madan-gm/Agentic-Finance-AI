import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/csv_transaction_import_dialog.dart';
import 'package:frontend/services/api_service.dart';

void main() {
  testWidgets('previews CSV rows and confirms valid transactions', (
    tester,
  ) async {
    final api = _CsvApi();
    var refreshed = 0;
    await _showDialog(
      tester,
      api,
      pickFile: _csvPicker,
      onImported: () async {
        refreshed++;
      },
    );

    expect(find.textContaining('Bank statement CSV'), findsOneWidget);
    await tester.tap(find.text('Choose CSV file'));
    await tester.pumpAndSettle();

    expect(api.previewedFileName, 'transactions.csv');
    expect(find.text('Valid: 2'), findsOneWidget);
    expect(find.text('Invalid: 1'), findsOneWidget);
    expect(find.text('Row 4'), findsOneWidget);
    expect(find.text('Import 2 valid rows'), findsOneWidget);

    await tester.tap(find.text('Import 2 valid rows'));
    await tester.pumpAndSettle();

    expect(api.importedRecords, hasLength(2));
    expect(refreshed, 1);
    expect(find.text('Import complete'), findsOneWidget);
    expect(find.text('Imported records'), findsOneWidget);
    expect(find.text('Skipped duplicates'), findsOneWidget);
    expect(find.text('Invalid records'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an understandable CSV preview error', (tester) async {
    final api = _CsvApi(failPreview: true);
    await _showDialog(tester, api, pickFile: _csvPicker);

    await tester.tap(find.text('Choose CSV file'));
    await tester.pumpAndSettle();

    expect(
      find.text('CSV header is missing required columns.'),
      findsOneWidget,
    );
    expect(find.text('Import 0 valid rows'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows import failure and allows retrying', (tester) async {
    final api = _CsvApi(failImport: true);
    await _showDialog(tester, api, pickFile: _csvPicker);

    await tester.tap(find.text('Choose CSV file'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import 2 valid rows'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not import transactions. Please retry.'),
      findsOneWidget,
    );
    expect(find.text('Import 2 valid rows'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects a selected file that is not a CSV', (tester) async {
    await _showDialog(
      tester,
      _CsvApi(),
      pickFile: () async => CsvFileSelection(
        name: 'transactions.xlsx',
        bytes: Uint8List.fromList([1, 2, 3]),
      ),
    );

    await tester.tap(find.text('Choose CSV file'));
    await tester.pumpAndSettle();

    expect(find.text('Choose a CSV file.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _showDialog(
  WidgetTester tester,
  _CsvApi api, {
  required CsvFilePicker pickFile,
  Future<void> Function()? onImported,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => CsvTransactionImportDialog(
                api: api,
                pickFile: pickFile,
                onImported: onImported ?? () async {},
              ),
            ),
            child: const Text('Open import'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open import'));
  await tester.pumpAndSettle();
}

Future<CsvFileSelection?> _csvPicker() async => CsvFileSelection(
  name: 'transactions.csv',
  bytes: Uint8List.fromList('date,description,amount,type'.codeUnits),
);

class _CsvApi extends ApiService {
  _CsvApi({this.failPreview = false, this.failImport = false});

  final bool failPreview;
  final bool failImport;
  String? previewedFileName;
  List<Map<String, dynamic>>? importedRecords;

  @override
  Future<Map<String, dynamic>> previewTransactionsCsv({
    required String fileName,
    required Uint8List bytes,
  }) async {
    previewedFileName = fileName;
    if (failPreview) {
      throw Exception('CSV header is missing required columns.');
    }
    return {
      'valid_rows': [
        {
          'row_number': 2,
          'date': '2026-01-02',
          'description': 'Groceries',
          'amount': '25.00',
          'type': 'expense',
          'category': 'Food',
        },
        {
          'row_number': 3,
          'date': '2026-01-03',
          'description': 'Salary',
          'amount': '500.00',
          'type': 'income',
          'category': 'Salary',
        },
      ],
      'invalid_rows': [
        {
          'row_number': 4,
          'errors': ['Amount must be greater than zero.'],
        },
      ],
      'summary': {'total_rows': 3, 'valid_rows': 2, 'invalid_rows': 1},
    };
  }

  @override
  Future<Map<String, dynamic>> importTransactionsCsv({
    required List<Map<String, dynamic>> records,
  }) async {
    if (failImport) {
      throw Exception('Could not import transactions. Please retry.');
    }
    importedRecords = records;
    return {
      'imported_records': 1,
      'skipped_duplicates': 1,
      'invalid_records': 0,
      'errors': [],
    };
  }
}
