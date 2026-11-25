import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/analytics_dashboard.dart';

void main() {
  testWidgets('analytics summarizes filtered transactions and trends', (
    tester,
  ) async {
    final transactions = _sampleTransactions();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: transactions,
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Financial analytics'), findsOneWidget);
    expect(find.text('₹5500.00'), findsOneWidget);
    expect(find.text('₹2500.00'), findsOneWidget);

    await _scrollTo(tester, find.text('Monthly income vs expenses'));
    expect(find.text('Monthly savings trend'), findsOneWidget);

    await _scrollTo(tester, find.text('Category analysis'));
    expect(find.text('Food'), findsWidgets);
    expect(find.text('₹1300.00'), findsOneWidget);

    await _scrollTo(tester, find.text('Highest spending month'));
    expect(find.text('Highest spending month'), findsOneWidget);
    expect(find.text('Lowest spending month'), findsOneWidget);
    expect(find.text('₹1250.00 per active month'), findsOneWidget);
    expect(find.textContaining('largest expense category'), findsOneWidget);

    await _scrollTo(tester, find.text('Month-wise financial summary'));
    expect(find.text('Month-wise financial summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('yearly and monthly filters recalculate financial summaries', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: _sampleTransactions(),
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('analytics-period-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('analytics-year-filter')), findsOneWidget);
    expect(find.text('₹5500.00'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('analytics-period-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Month').last);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('analytics-month-filter')),
      findsOneWidget,
    );
    expect(find.text('₹3000.00'), findsOneWidget);
    expect(find.text('₹1500.00'), findsWidgets);
  });

  testWidgets('date-range filter can be selected and applied', (tester) async {
    final now = DateTime.now();
    final transactions = _sampleTransactions();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: transactions,
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('analytics-period-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date range').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('analytics-date-range-picker')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('1').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${now.day}').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('–'), findsWidgets);
    expect(find.text('₹3000.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and invalid data show a safe empty state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: const [
              {
                'date': 'not-a-date',
                'type': 'expense',
                'amount': 'NaN',
                'category': 'Food',
              },
            ],
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await _scrollTo(
      tester,
      find.text('No transactions were recorded for this period.'),
    );
    expect(
      find.text('No transactions were recorded for this period.'),
      findsOneWidget,
    );
    await _scrollTo(tester, find.text('Category analysis'));
    expect(
      find.text('No expense transactions for this period.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('negative savings are shown with a clear sign', (tester) async {
    final today = _date(DateTime.now());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: [
              {
                'date': today,
                'type': 'income',
                'amount': '100.00',
                'category': 'Salary',
              },
              {
                'date': today,
                'type': 'expense',
                'amount': '250.00',
                'category': 'Food',
              },
            ],
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('-₹150.00'), findsOneWidget);
    expect(find.text('-150.0%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('analytics layout fits a mobile viewport', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsDashboard(
            transactions: _sampleTransactions(),
            isLoading: false,
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final section in [
      'Monthly analysis',
      'Category analysis',
      'Spending insights',
      'Month-wise financial summary',
    ]) {
      await _scrollTo(tester, find.text(section));
      expect(tester.takeException(), isNull, reason: section);
    }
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

List<Map<String, dynamic>> _sampleTransactions() {
  final now = DateTime.now();
  final thisMonth = DateTime(now.year, now.month, now.day);
  final previousMonth = DateTime(now.year, now.month - 1, 15);
  return [
    {
      'id': 'income-current',
      'date': _date(thisMonth),
      'description': 'Current salary',
      'amount': '3000.00',
      'type': 'income',
      'category': 'Salary',
    },
    {
      'id': 'food-current',
      'date': _date(thisMonth),
      'description': 'Current groceries',
      'amount': '500.00',
      'type': 'expense',
      'category': 'Food',
    },
    {
      'id': 'rent-current',
      'date': _date(thisMonth),
      'description': 'Rent',
      'amount': '1000.00',
      'type': 'expense',
      'category': 'Housing',
    },
    {
      'id': 'income-previous',
      'date': _date(previousMonth),
      'description': 'Previous salary',
      'amount': '2500.00',
      'type': 'income',
      'category': 'Salary',
    },
    {
      'id': 'food-previous',
      'date': _date(previousMonth),
      'description': 'Previous groceries',
      'amount': '800.00',
      'type': 'expense',
      'category': 'Food',
    },
    {
      'id': 'shopping-previous',
      'date': _date(previousMonth),
      'description': 'Shopping',
      'amount': '200.00',
      'type': 'expense',
      'category': 'Shopping',
    },
  ];
}

String _date(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
