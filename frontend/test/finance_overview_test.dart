import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/main.dart';
import 'package:frontend/services/api_service.dart';

void main() {
  testWidgets(
    'overview shows transaction-driven charts and insights on mobile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final today = DateTime.now();
      final date = _dateString(today);
      final api = _DashboardApi(
        transactions: [
          {
            'id': 'income-1',
            'date': date,
            'description': 'Salary',
            'amount': '3000.00',
            'type': 'income',
            'category': 'Salary',
          },
          {
            'id': 'expense-1',
            'date': date,
            'description': 'Pharmacy',
            'amount': '900.00',
            'type': 'expense',
            'category': 'Health',
          },
          {
            'id': 'expense-2',
            'date': date,
            'description': 'Groceries',
            'amount': '500.00',
            'type': 'expense',
            'category': 'Food',
          },
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FinanceHomePage(onLogout: () {}, api: api),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Your financial overview'), findsOneWidget);
      expect(find.text('Total income'), findsOneWidget);
      expect(find.text('₹3000.00'), findsOneWidget);
      expect(find.text('Total expenses'), findsOneWidget);
      expect(find.text('₹1400.00'), findsOneWidget);

      await _scrollTo(tester, find.text('Income vs expenses'));
      expect(find.text('Income vs expenses'), findsOneWidget);
      expect(find.text('Expense category breakdown'), findsOneWidget);

      await _scrollTo(tester, find.text('Monthly spending trend'));
      expect(find.text('Monthly spending trend'), findsOneWidget);

      await _scrollTo(tester, find.text('Financial insights'));
      expect(find.text('Current-month savings'), findsOneWidget);
      expect(find.text('₹1600.00'), findsWidgets);
      expect(find.text('1 category approaching limit'), findsOneWidget);
      expect(find.text('Recent unusual expense alerts'), findsOneWidget);
      expect(find.textContaining('Unusually high'), findsOneWidget);

      await _scrollTo(tester, find.text('Recent transactions'));
      expect(find.text('Recent transactions'), findsOneWidget);
      expect(find.text('Pharmacy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty transactions and insights failures show clear states', (
    tester,
  ) async {
    final api = _DashboardApi(transactions: const [], failAssistant: true);

    await tester.pumpWidget(
      MaterialApp(
        home: FinanceHomePage(onLogout: () {}, api: api),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollTo(tester, find.text('Monthly spending trend'));
    expect(
      find.text('No expenses recorded in the last six calendar months.'),
      findsOneWidget,
    );

    await _scrollTo(tester, find.text('Financial insights'));
    expect(find.text('Unavailable'), findsOneWidget);
    expect(
      find.text('Budget status and alerts are temporarily unavailable.'),
      findsOneWidget,
    );

    await _scrollTo(tester, find.text('Recent transactions'));
    expect(find.text('No transactions found yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop overview keeps navigation and dashboard visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: FinanceHomePage(
          onLogout: () {},
          api: _DashboardApi(transactions: const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('WORKSPACE'), findsOneWidget);
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Your financial overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tablet overview remains free of layout overflows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: FinanceHomePage(
          onLogout: () {},
          api: _DashboardApi(transactions: const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final section in [
      'Income vs expenses',
      'Monthly spending trend',
      'Financial insights',
      'Quick actions',
      'Recent transactions',
    ]) {
      await _scrollTo(tester, find.text(section));
      expect(tester.takeException(), isNull, reason: section);
    }
  });

  testWidgets('transaction loading errors preserve the dashboard', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FinanceHomePage(
          onLogout: () {},
          api: _DashboardApi(transactions: const [], failTransactions: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not connect to the backend.'),
      findsOneWidget,
    );
    expect(find.text('Your financial overview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Transactions navigation opens the CSV import preview flow', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FinanceHomePage(
          onLogout: () {},
          api: _DashboardApi(transactions: const []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(NavigationDestination).at(1));
    await tester.pumpAndSettle();
    expect(find.text('Import CSV'), findsOneWidget);

    await tester.tap(find.text('Import CSV'));
    await tester.pumpAndSettle();
    expect(find.text('Import transactions from CSV'), findsOneWidget);
    expect(find.text('Choose CSV file'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

Future<void> _scrollTo(WidgetTester tester, Finder target) async {
  final list = find.byType(ListView).first;
  final scrollable = find.descendant(
    of: list,
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(target, 300, scrollable: scrollable.first);
}

String _dateString(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

class _DashboardApi extends ApiService {
  _DashboardApi({
    required this.transactions,
    this.failAssistant = false,
    this.failTransactions = false,
  });

  final List<Map<String, dynamic>> transactions;
  final bool failAssistant;
  final bool failTransactions;

  @override
  Future<List<Map<String, dynamic>>> fetchTransactions() async {
    if (failTransactions) throw Exception('Backend unavailable.');
    return transactions;
  }

  @override
  Future<Map<String, dynamic>> askAssistant(String message) async {
    if (failAssistant) throw Exception('Assistant service unavailable.');
    return {
      'response': 'Budget and alert overview.',
      'budget': {
        'budgets': [
          {
            'category': 'Food',
            'status': 'approaching',
            'is_approved': true,
            'is_suggestion': false,
          },
          {
            'category': 'Housing',
            'status': 'under_limit',
            'is_approved': true,
            'is_suggestion': false,
          },
        ],
        'warnings': [
          {'category': 'Food', 'status': 'approaching'},
        ],
      },
      'monitoring': {
        'data_available': true,
        'alerts': [
          {
            'type': 'unusual_expense',
            'severity': 'warning',
            'category': 'Health',
            'description': 'Pharmacy',
            'amount': '900.00',
            'date': _dateString(DateTime.now()),
            'reason': 'Unusually high compared with recent expenses.',
          },
        ],
      },
    };
  }

  @override
  Future<void> logout() async {}
}
