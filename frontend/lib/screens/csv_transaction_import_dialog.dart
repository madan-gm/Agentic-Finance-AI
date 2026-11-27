import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/api_service.dart';

typedef CsvFilePicker = Future<CsvFileSelection?> Function();

class CsvFileSelection {
  const CsvFileSelection({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class CsvTransactionImportDialog extends StatefulWidget {
  const CsvTransactionImportDialog({
    super.key,
    required this.api,
    required this.onImported,
    this.onSessionExpired,
    this.pickFile,
  });

  final ApiService api;
  final Future<void> Function() onImported;
  final VoidCallback? onSessionExpired;
  final CsvFilePicker? pickFile;

  @override
  State<CsvTransactionImportDialog> createState() =>
      _CsvTransactionImportDialogState();
}

class _CsvTransactionImportDialogState
    extends State<CsvTransactionImportDialog> {
  static const _navy = Color(0xFF14213D);
  static const _green = Color(0xFF19A77A);
  static const _muted = Color(0xFF78849A);
  static const _maximumFileSize = 5 * 1024 * 1024;

  bool _loadingPreview = false;
  bool _importing = false;
  String? _error;
  String? _fileName;
  Map<String, dynamic>? _preview;
  Map<String, dynamic>? _importResult;

  List<Map<String, dynamic>> get _validRows =>
      _mapList(_preview?['valid_rows']);
  List<Map<String, dynamic>> get _invalidRows =>
      _mapList(_preview?['invalid_rows']);

  Future<void> _selectFile() async {
    setState(() {
      _loadingPreview = true;
      _error = null;
      _preview = null;
      _importResult = null;
    });

    try {
      final selected = await (widget.pickFile ?? _pickCsvFile)();
      if (selected == null) {
        if (mounted) setState(() => _loadingPreview = false);
        return;
      }
      if (!selected.name.toLowerCase().endsWith('.csv')) {
        throw const FormatException('Choose a CSV file.');
      }
      if (selected.bytes.length > _maximumFileSize) {
        throw const FormatException('CSV files must be 5 MB or smaller.');
      }

      final result = await widget.api.previewTransactionsCsv(
        fileName: selected.name,
        bytes: selected.bytes,
      );
      if (!mounted) return;
      setState(() {
        _fileName = selected.name;
        _preview = result;
      });
    } catch (error) {
      if (!mounted) return;
      _handleSessionError(error);
      setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingPreview = false);
    }
  }

  Future<CsvFileSelection?> _pickCsvFile() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;

    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      throw const FormatException('Could not read the selected CSV file.');
    }
    return CsvFileSelection(name: file.name, bytes: bytes);
  }

  Future<void> _confirmImport() async {
    if (_validRows.isEmpty || _importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      final result = await widget.api.importTransactionsCsv(
        records: _validRows,
      );
      await widget.onImported();
      if (!mounted) return;
      setState(() => _importResult = result);
    } catch (error) {
      if (!mounted) return;
      _handleSessionError(error);
      setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _handleSessionError(Object error) {
    final message = error.toString().toLowerCase();
    if (message.contains('session expired') ||
        message.contains('sign in') ||
        message.contains('authentication') ||
        message.contains('credentials')) {
      widget.onSessionExpired?.call();
    }
  }

  String _errorMessage(Object error) {
    final message = error is FormatException
        ? error.message.toString()
        : error.toString().replaceFirst('Exception: ', '').trim();
    return message.isEmpty
        ? 'Could not process this CSV file. Please try again.'
        : message;
  }

  @override
  Widget build(BuildContext context) {
    final summary = _map(_preview?['summary']);
    final previewTotal = _integer(summary['total_rows']);
    final previewInvalid = _integer(summary['invalid_rows']);
    final result = _importResult;
    final imported = _integer(result?['imported_records']);
    final duplicates = _integer(result?['skipped_duplicates']);
    final invalid = previewInvalid + _integer(result?['invalid_records']);

    return AlertDialog(
      title: Text(
        result == null ? 'Import transactions from CSV' : 'Import complete',
      ),
      content: SizedBox(
        width: 560,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 560),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (result == null) ...[
                  const Text(
                    'Standard CSV: date, description, amount, type. '
                    'Bank statement CSV: transaction_date, description, debit, credit '
                    '(optional value_date, reference_id and balance are ignored). '
                    'Column names are case-insensitive. Preview does not save transactions.',
                    style: TextStyle(color: _muted, fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _loadingPreview || _importing
                        ? null
                        : _selectFile,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: Text(_fileName ?? 'Choose CSV file'),
                  ),
                  if (_loadingPreview) ...[
                    const SizedBox(height: 14),
                    const LinearProgressIndicator(color: _green),
                    const SizedBox(height: 8),
                    const Text(
                      'Reading and validating CSV…',
                      style: TextStyle(color: _muted, fontSize: 11),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    _messageBanner(_error!, isError: true),
                  ],
                  if (_preview != null) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _countChip('Rows', previewTotal, _navy),
                        _countChip('Valid', _validRows.length, _green),
                        _countChip(
                          'Invalid',
                          previewInvalid,
                          previewInvalid == 0
                              ? const Color(0xFF78849A)
                              : const Color(0xFFE46D70),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_invalidRows.isNotEmpty) ...[
                      const Text(
                        'Rows needing attention',
                        style: TextStyle(
                          color: _navy,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ..._invalidRows.map(_invalidRowTile),
                    ],
                    if (_validRows.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Valid transactions (${_validRows.length})',
                        style: const TextStyle(
                          color: _navy,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ..._validRows.take(8).map(_validRowTile),
                      if (_validRows.length > 8)
                        Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            'And ${_validRows.length - 8} more valid rows.',
                            style: const TextStyle(color: _muted, fontSize: 11),
                          ),
                        ),
                    ],
                    if (_validRows.isEmpty)
                      _messageBanner(
                        'There are no valid rows to import.',
                        isError: false,
                      ),
                    if (_importing) ...[
                      const SizedBox(height: 12),
                      const LinearProgressIndicator(color: _green),
                      const SizedBox(height: 8),
                      const Text(
                        'Importing valid transactions…',
                        style: TextStyle(color: _muted, fontSize: 11),
                      ),
                    ],
                  ],
                ] else ...[
                  _messageBanner(
                    'Import summary for $_fileName',
                    isError: false,
                  ),
                  const SizedBox(height: 14),
                  _summaryRow('Imported records', imported, _green),
                  _summaryRow('Skipped duplicates', duplicates, _navy),
                  _summaryRow(
                    'Invalid records',
                    invalid,
                    invalid == 0 ? _green : const Color(0xFFE46D70),
                  ),
                  if (invalid > 0) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Invalid rows',
                      style: TextStyle(
                        color: _navy,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    ..._invalidRows.map(_invalidRowTile),
                    ..._mapList(result['errors']).map(_invalidRowTile),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
      actions: result == null
          ? [
              TextButton(
                onPressed: _importing ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: _validRows.isEmpty || _importing || _loadingPreview
                    ? null
                    : _confirmImport,
                icon: _importing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text('Import ${_validRows.length} valid rows'),
                style: FilledButton.styleFrom(backgroundColor: _green),
              ),
            ]
          : [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                style: FilledButton.styleFrom(backgroundColor: _green),
                child: const Text('Done'),
              ),
            ],
    );
  }

  Widget _invalidRowTile(Map<String, dynamic> row) {
    final number = row['row_number'] ?? '?';
    final rawErrors = row['errors'];
    final reasons = rawErrors is List
        ? rawErrors.map((error) => error.toString()).toList()
        : <String>[];
    final description = (row['description'] ?? '').toString();
    final amount = (row['amount'] ?? '').toString();
    final title = description.isEmpty
        ? 'Row $number'
        : 'Row $number · $description';
    final detail = [
      if (amount.isNotEmpty) 'Amount: $amount',
      ...reasons,
    ].join(' · ');
    return _rowTile(
      title,
      detail.isEmpty ? 'This row could not be imported.' : detail,
      const Color(0xFFFFF1F1),
      const Color(0xFFE46D70),
    );
  }

  Widget _validRowTile(Map<String, dynamic> row) {
    final title =
        'Row ${row['row_number'] ?? '?'} · ${row['description'] ?? 'Transaction'}';
    final detail = [
      '${row['date'] ?? ''}',
      '${row['category'] ?? 'Uncategorized'}',
      '₹${row['amount'] ?? '0.00'}',
      '${row['type'] ?? ''}',
    ].where((part) => part.isNotEmpty).join(' · ');
    return _rowTile(title, detail, const Color(0xFFF1FAF6), _green);
  }

  Widget _rowTile(String title, String detail, Color background, Color accent) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            detail,
            style: const TextStyle(color: _muted, fontSize: 10, height: 1.3),
          ),
        ],
      ),
    );
  }

  Widget _countChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _summaryRow(String label, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: _muted, fontSize: 12),
            ),
          ),
          Text(
            '$count',
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageBanner(String text, {required bool isError}) {
    final color = isError ? const Color(0xFFB34242) : _navy;
    final background = isError
        ? const Color(0xFFFFF1F1)
        : const Color(0xFFF1F5FA);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11)),
    );
  }

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return {};
  }

  List<Map<String, dynamic>> _mapList(dynamic value) {
    if (value is! List) return [];
    return value.map(_map).toList();
  }

  int _integer(dynamic value) => value is num ? value.toInt() : 0;
}
