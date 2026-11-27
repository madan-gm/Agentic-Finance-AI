import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/screens/finance_tools_screens.dart';
import 'package:frontend/services/api_service.dart';

void main() {
  testWidgets('budget screen shows tracking and requires an update action', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BudgetManagementScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Monthly budgets'), findsOneWidget);
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('₹100.00'), findsOneWidget);
    expect(find.text('₹75.00'), findsOneWidget);
    expect(find.text('75.00%'), findsOneWidget);

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Update Food budget?'), findsOneWidget);
    await tester.tap(find.text('Confirm update'));
    await tester.pumpAndSettle();

    expect(api.updatedBudgetId, 'budget-123');
    expect(api.confirmedChange, isTrue);
  });

  testWidgets('budget screen creates a category budget', (tester) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BudgetManagementScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add budget'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Transport');
    await tester.enterText(fields.at(1), '125.50');
    await tester.tap(find.widgetWithText(FilledButton, 'Create budget'));
    await tester.pumpAndSettle();

    expect(api.createdCategory, 'Transport');
    expect(api.createdAmount, '125.50');
    expect(api.createdYear, DateTime.now().year);
    expect(api.createdMonth, DateTime.now().month);
  });

  testWidgets('Not set categories open a prefilled create flow and refresh', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BudgetManagementScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Shopping'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final shoppingCard = find.ancestor(
      of: find.text('Shopping'),
      matching: find.byType(Card),
    );
    await tester.tap(
      find.descendant(of: shoppingCard, matching: find.text('Create budget')),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .initialValue,
      'Shopping',
    );
    await tester.enterText(find.byType(TextFormField).last, '90.00');
    await tester.tap(find.widgetWithText(FilledButton, 'Create budget'));
    await tester.pumpAndSettle();

    expect(api.createdCategory, 'Shopping');
    expect(api.createdAmount, '90.00');
    expect(api.fetchBudgetCalls, 2);
    expect(api.budgetRows.any((row) => row['category'] == 'Shopping'), isTrue);
  });

  testWidgets('budget form rejects a non-positive amount', (tester) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BudgetManagementScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add budget'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Transport');
    await tester.enterText(find.byType(TextFormField).last, '0');
    await tester.tap(find.widgetWithText(FilledButton, 'Create budget'));
    await tester.pumpAndSettle();

    expect(find.text('Enter an amount greater than zero.'), findsOneWidget);
    expect(api.createdCategory, isNull);
  });

  testWidgets('assistant displays response and structured analysis', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AssistantChatScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Analyze my spending');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();

    expect(api.assistantRequests, ['Analyze my spending']);
    expect(find.text('Your expenses were ₹25.00.'), findsOneWidget);
    expect(find.text('Spending analysis'), findsOneWidget);
    expect(find.text('Highest category'), findsOneWidget);
  });

  testWidgets('savings and alerts tabs display backend results', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SavingsAndAlertsScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Savings recommendations'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Review Food'),
      300,
      scrollable: find.descendant(
        of: find.byType(ListView).first,
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('₹300.00'), findsOneWidget);
    expect(find.textContaining('Review Food'), findsOneWidget);

    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();
    expect(find.text('Food budget exceeded'), findsOneWidget);
    expect(
      find.textContaining('Spending passed the approved limit.'),
      findsOneWidget,
    );
  });
}

class _FakeApiService extends ApiService {
  String? createdCategory;
  String? createdAmount;
  int? createdYear;
  int? createdMonth;
  String? updatedBudgetId;
  bool? confirmedChange;
  int fetchBudgetCalls = 0;
  final List<Map<String, dynamic>> budgetRows = [
    {
      'category': 'Food',
      'budget_id': 'budget-123',
      'budget_amount': '100.00',
      'actual_spending': '75.00',
      'remaining': '25.00',
      'utilization_percent': '75.00',
      'status': 'under_limit',
      'is_approved': true,
      'is_suggestion': false,
    },
  ];
  final List<String> assistantRequests = [];

  @override
  Future<Map<String, dynamic>> fetchBudgets({
    required int year,
    required int month,
  }) async {
    fetchBudgetCalls++;
    return {
      'year': year,
      'month': month,
      'budgets': budgetRows,
      'warnings': [],
      'is_suggestion': false,
    };
  }

  @override
  Future<Map<String, dynamic>> createBudget({
    required int year,
    required int month,
    required String category,
    required String amount,
  }) async {
    createdCategory = category;
    createdAmount = amount;
    createdYear = year;
    createdMonth = month;
    budgetRows.add({
      'category': category,
      'budget_id': 'new-budget',
      'budget_amount': amount,
      'actual_spending': '0.00',
      'remaining': amount,
      'utilization_percent': '0.00',
      'status': 'under_limit',
      'is_approved': true,
      'is_suggestion': false,
    });
    return {'id': 'new-budget', 'category': category, 'amount': amount};
  }

  @override
  Future<Map<String, dynamic>> updateBudget({
    required String budgetId,
    required String amount,
    required bool confirmChange,
  }) async {
    updatedBudgetId = budgetId;
    confirmedChange = confirmChange;
    final row = budgetRows.firstWhere((item) => item['budget_id'] == budgetId);
    row['budget_amount'] = amount;
    return {'id': budgetId, 'amount': amount};
  }

  @override
  Future<Map<String, dynamic>> askAssistant(String message) async {
    assistantRequests.add(message);
    final analysis = {
      'transaction_count': 2,
      'income_total': 500.0,
      'expense_total': 25.0,
      'net_balance': 475.0,
      'savings_rate': 95.0,
      'monthly_savings': 475.0,
      'monthly_expenses': 25.0,
      'monthly_income': 500.0,
      'highest_spending_category': 'Food',
      'category_breakdown': {'Food': 25.0},
    };
    if (message.contains('reduce')) {
      return {
        'response': 'Review Food',
        'analysis': analysis,
        'savings': {
          'monthly_savings': '300.00',
          'monthly_expenses': '200.00',
          'monthly_income': '500.00',
          'savings_rate': '60.00',
          'recommendations': [
            {
              'category': 'Food',
              'recommendation': 'Review Food',
              'reason': 'Largest recorded expense category.',
            },
          ],
        },
      };
    }
    return {
      'response': 'Your expenses were ₹25.00.',
      'analysis': analysis,
      'budget': {
        'warnings': [
          {
            'category': 'Food',
            'status': 'exceeded',
            'message': 'Spending passed the approved limit.',
            'budget_amount': '100.00',
            'actual_spending': '120.00',
            'utilization_percent': '120.00',
          },
        ],
      },
      'monitoring': {
        'alerts': [
          {
            'type': 'budget_limit',
            'severity': 'critical',
            'category': 'Food',
            'status': 'exceeded',
            'reason': 'Spending passed the approved limit.',
            'budget_amount': '100.00',
            'actual_spending': '120.00',
            'utilization_percent': '120.00',
          },
        ],
      },
    };
  }
}
