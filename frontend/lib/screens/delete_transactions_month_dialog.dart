import 'package:flutter/material.dart';

import '../services/api_service.dart';

class DeleteTransactionsMonthDialog extends StatefulWidget {
  const DeleteTransactionsMonthDialog({
    super.key,
    required this.api,
    required this.transactions,
    required this.onDeleted,
    this.onSessionExpired,
  });

  final ApiService api;
  final List<Map<String, dynamic>> transactions;
  final Future<void> Function() onDeleted;
  final VoidCallback? onSessionExpired;

  @override
  State<DeleteTransactionsMonthDialog> createState() =>
      _DeleteTransactionsMonthDialogState();
}

class _DeleteTransactionsMonthDialogState
    extends State<DeleteTransactionsMonthDialog> {
  static const _green = Color(0xFF19A77A);
  static const _navy = Color(0xFF14213D);

  late int _month = DateTime.now().month;
  late int _year = DateTime.now().year;
  bool _deleting = false;
  int? _deletedCount;
  String? _error;

  int get _matchingCount => widget.transactions.where((transaction) {
    final date = DateTime.tryParse('${transaction['date'] ?? ''}');
    return date != null && date.year == _year && date.month == _month;
  }).length;

  List<int> get _years {
    final values = <int>{DateTime.now().year - 10, DateTime.now().year + 1};
    for (final transaction in widget.transactions) {
      final date = DateTime.tryParse('${transaction['date'] ?? ''}');
      if (date != null) values.add(date.year);
    }
    final first = values.reduce((a, b) => a < b ? a : b);
    final last = values.reduce((a, b) => a > b ? a : b);
    return [for (var year = first; year <= last; year++) year];
  }

  Future<void> _confirmAndDelete() async {
    final count = _matchingCount;
    if (count == 0 || _deleting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm permanent deletion'),
        content: Text(
          'Delete $count transaction${count == 1 ? '' : 's'} from ${_monthName(_month)} $_year? '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('Delete permanently'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      final deleted = await widget.api.deleteTransactionsByMonth(
        month: _month,
        year: _year,
      );
      await widget.onDeleted();
      if (mounted) setState(() => _deletedCount = deleted);
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().toLowerCase();
      if (message.contains('session expired') ||
          message.contains('sign in') ||
          message.contains('authentication') ||
          message.contains('credentials')) {
        widget.onSessionExpired?.call();
      }
      setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final deleted = _deletedCount;
    if (deleted != null) {
      return AlertDialog(
        title: const Text('Deletion complete'),
        content: Text(
          '$deleted transaction${deleted == 1 ? '' : 's'} deleted.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(backgroundColor: _green),
            child: const Text('Done'),
          ),
        ],
      );
    }

    return AlertDialog(
      title: const Text('Delete transactions by month'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _month,
                    decoration: const InputDecoration(labelText: 'Month'),
                    items: [
                      for (var month = 1; month <= 12; month++)
                        DropdownMenuItem(
                          value: month,
                          child: Text(_monthName(month)),
                        ),
                    ],
                    onChanged: _deleting
                        ? null
                        : (value) {
                            if (value != null) setState(() => _month = value);
                          },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _year,
                    decoration: const InputDecoration(labelText: 'Year'),
                    items: [
                      for (final year in _years)
                        DropdownMenuItem(value: year, child: Text('$year')),
                    ],
                    onChanged: _deleting
                        ? null
                        : (value) {
                            if (value != null) setState(() => _year = value);
                          },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              '$_matchingCount transaction${_matchingCount == 1 ? '' : 's'} selected.',
              style: const TextStyle(color: _navy, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Warning: deleting these transactions cannot be undone.',
                style: TextStyle(color: Color(0xFFB34242), fontSize: 12),
              ),
            ),
            if (_matchingCount == 0) ...[
              const SizedBox(height: 10),
              const Text(
                'There are no transactions for this month.',
                style: TextStyle(color: Colors.black54, fontSize: 12),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            if (_deleting) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(color: _green),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _deleting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _deleting || _matchingCount == 0
              ? null
              : _confirmAndDelete,
          style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
          child: const Text('Continue to delete'),
        ),
      ],
    );
  }
}

String _monthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
