import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/delete_transactions_month_dialog.dart';
import 'package:frontend/services/api_service.dart';

void main() {
  testWidgets(
    'requires two confirmations then refreshes and reports deletion',
    (tester) async {
      final api = _DeleteApi();
      var refreshCount = 0;
      final now = DateTime.now();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => DeleteTransactionsMonthDialog(
                    api: api,
                    transactions: [
                      {'date': now.toIso8601String()},
                    ],
                    onDeleted: () async => refreshCount++,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('1 transaction selected.'), findsOneWidget);
      await tester.tap(find.text('Continue to delete'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm permanent deletion'), findsOneWidget);

      await tester.tap(find.text('Delete permanently'));
      await tester.pumpAndSettle();
      expect(api.deletedMonth, now.month);
      expect(api.deletedYear, now.year);
      expect(refreshCount, 1);
      expect(find.text('1 transaction deleted.'), findsOneWidget);
    },
  );

  testWidgets(
    'does not allow deletion when selected month has no transactions',
    (tester) async {
      final api = _DeleteApi();
      final now = DateTime.now();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeleteTransactionsMonthDialog(
              api: api,
              transactions: [
                {
                  'date': DateTime(
                    now.year - 1,
                    now.month,
                    1,
                  ).toIso8601String(),
                },
              ],
              onDeleted: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 transactions selected.'), findsOneWidget);
      expect(
        find.text('There are no transactions for this month.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Continue to delete'),
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(api.deletedMonth, isNull);
    },
  );

  testWidgets('shows deletion failures and handles an expired session', (
    tester,
  ) async {
    final api = _DeleteApi(
      failure: Exception('Session expired. Sign in again.'),
    );
    var sessionExpired = false;
    final now = DateTime.now();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DeleteTransactionsMonthDialog(
            api: api,
            transactions: [
              {'date': now.toIso8601String()},
            ],
            onDeleted: () async {},
            onSessionExpired: () => sessionExpired = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue to delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete permanently'));
    await tester.pumpAndSettle();

    expect(find.text('Session expired. Sign in again.'), findsOneWidget);
    expect(sessionExpired, isTrue);
    expect(find.text('Deletion complete'), findsNothing);
  });
}

class _DeleteApi extends ApiService {
  _DeleteApi({this.failure});

  final Object? failure;
  int? deletedMonth;
  int? deletedYear;

  @override
  Future<int> deleteTransactionsByMonth({
    required int month,
    required int year,
  }) async {
    if (failure != null) throw failure!;
    deletedMonth = month;
    deletedYear = year;
    return 1;
  }
}
