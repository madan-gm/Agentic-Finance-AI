import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'screens/analytics_dashboard.dart';
import 'screens/csv_transaction_import_dialog.dart';
import 'screens/delete_transactions_month_dialog.dart';
import 'screens/finance_tools_screens.dart';
import 'screens/auth_screen.dart';
import 'services/api_service.dart';

void main() {
  runApp(const AgenticFinanceApp());
}

// ============================================================
// APPLICATION
// ============================================================

class AgenticFinanceApp extends StatelessWidget {
  const AgenticFinanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF14213D);
    const green = Color(0xFF19A77A);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Agentic Finance AI',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        colorScheme: ColorScheme.fromSeed(seedColor: green, primary: navy),
        fontFamily: 'Arial',
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final ApiService _api = ApiService();
  Map<String, dynamic>? _user;
  bool _loading = true;
  String? _restoreError;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await _api.currentUser();
      if (mounted) setState(() => _user = user);
    } on StateError {
      // No saved access token is a normal first-launch state.
    } catch (_) {
      _restoreError =
          'Could not verify the saved session. Check your connection and sign in again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_user == null) {
      return AuthScreen(
        onAuthenticated: (user) => setState(() => _user = user),
        initialError: _restoreError,
      );
    }
    return FinanceHomePage(onLogout: () => setState(() => _user = null));
  }
}

// ============================================================
// NAVIGATION MODEL
// ============================================================

class _NavItem {
  final String label;
  final IconData icon;

  const _NavItem(this.label, this.icon);
}

// ============================================================
// MAIN FINANCE PAGE
// ============================================================

class FinanceHomePage extends StatefulWidget {
  const FinanceHomePage({super.key, required this.onLogout, this.api});

  final VoidCallback onLogout;
  final ApiService? api;

  @override
  State<FinanceHomePage> createState() => _FinanceHomePageState();
}

class _FinanceHomePageState extends State<FinanceHomePage> {
  late final ApiService _api = widget.api ?? ApiService();

  final TextEditingController _transactionSearchController =
      TextEditingController();

  int _selectedIndex = 0;
  bool _loading = true;
  String? _error;
  bool _overviewDataLoading = true;
  String? _overviewDataError;
  Map<String, dynamic> _overviewData = {};

  List<Map<String, dynamic>> _transactions = [];

  String _transactionTypeFilter = 'All';
  String _transactionCategoryFilter = 'All';

  static const Color navy = Color(0xFF14213D);
  static const Color green = Color(0xFF19A77A);
  static const Color textColor = Color(0xFF17243B);
  static const Color mutedColor = Color(0xFF8A94A7);
  static const List<Color> _categoryColors = [
    Color(0xFF19A77A),
    Color(0xFF5579E8),
    Color(0xFFE46D70),
    Color(0xFFE9A23B),
    Color(0xFF9B79D6),
    Color(0xFF5AA9BD),
  ];

  final List<_NavItem> _navItems = const [
    _NavItem('Overview', Icons.grid_view_rounded),
    _NavItem('Transactions', Icons.receipt_long_rounded),
    _NavItem('Analytics', Icons.bar_chart_rounded),
    _NavItem('Budgets', Icons.account_balance_wallet_rounded),
    _NavItem('Savings', Icons.savings_rounded),
    _NavItem('AI Assistant', Icons.auto_awesome_rounded),
  ];

  // ----------------------------------------------------------
  // INITIALIZATION
  // ----------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _loadTransactions();
    _loadOverviewData();
  }

  @override
  void dispose() {
    _transactionSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadTransactions() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final data = await _api.fetchTransactions();

      if (!mounted) return;

      setState(() {
        _transactions = data;
      });
    } catch (e) {
      if (!mounted) return;
      if (_isSessionExpired(e)) {
        await _api.logout();
        if (mounted) widget.onLogout();
        return;
      }

      setState(() {
        _error =
            'Could not connect to the backend. '
            'Make sure FastAPI is running on port 8000.';
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadOverviewData() async {
    if (mounted) {
      setState(() {
        _overviewDataLoading = true;
        _overviewDataError = null;
      });
    }

    try {
      final result = await _api.askAssistant(
        'Show my current budget status and recent unusual expense alerts.',
      );
      if (!mounted) return;
      setState(() => _overviewData = result);
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) {
        await _api.logout();
        if (mounted) widget.onLogout();
        return;
      }
      setState(() {
        _overviewDataError =
            'Budget status and alerts are temporarily unavailable.';
      });
    } finally {
      if (mounted) {
        setState(() => _overviewDataLoading = false);
      }
    }
  }

  Future<void> _refreshDashboard() async {
    await Future.wait([_loadTransactions(), _loadOverviewData()]);
  }

  bool _isSessionExpired(Object error) {
    final message = error.toString().toLowerCase();
    return message.contains('session expired') ||
        message.contains('sign in') ||
        message.contains('authentication') ||
        message.contains('credentials');
  }

  // ----------------------------------------------------------
  // FINANCIAL CALCULATIONS
  // ----------------------------------------------------------

  double _amount(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0;
  }

  double get _income {
    return _transactions
        .where((t) => (t['type'] ?? '').toString().toLowerCase() == 'income')
        .fold(0.0, (sum, t) => sum + _amount(t['amount']));
  }

  double get _expenses {
    return _transactions
        .where((t) => (t['type'] ?? '').toString().toLowerCase() == 'expense')
        .fold(0.0, (sum, t) => sum + _amount(t['amount']));
  }

  double get _balance => _income - _expenses;

  double get _savingsRate {
    if (_income <= 0) return 0;
    return (_balance / _income) * 100;
  }

  double _monthlyTotal(String type, DateTime month) {
    return _transactions
        .where((transaction) {
          final date = DateTime.tryParse(
            (transaction['date'] ?? '').toString(),
          );
          return date != null &&
              date.year == month.year &&
              date.month == month.month &&
              (transaction['type'] ?? '').toString().toLowerCase() == type;
        })
        .fold(0.0, (sum, transaction) => sum + _amount(transaction['amount']));
  }

  double get _currentMonthSavings {
    final now = DateTime.now();
    return _monthlyTotal('income', now) - _monthlyTotal('expense', now);
  }

  bool get _hasCurrentMonthTransactions {
    final now = DateTime.now();
    return _transactions.any((transaction) {
      final date = DateTime.tryParse((transaction['date'] ?? '').toString());
      return date != null && date.year == now.year && date.month == now.month;
    });
  }

  List<MapEntry<String, double>> get _monthlyExpenseTrend {
    final now = DateTime.now();
    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];

    return List.generate(6, (index) {
      final month = DateTime(now.year, now.month - 5 + index, 1);
      return MapEntry(
        monthNames[month.month - 1],
        _monthlyTotal('expense', month),
      );
    });
  }

  Map<String, double> get _expenseCategories {
    final categories = <String, double>{};
    for (final transaction in _transactions.where(
      (transaction) =>
          (transaction['type'] ?? '').toString().toLowerCase() == 'expense',
    )) {
      final category = (transaction['category'] ?? 'Other').toString().trim();
      final name = category.isEmpty ? 'Other' : category;
      categories[name] =
          (categories[name] ?? 0) + _amount(transaction['amount']);
    }
    return categories;
  }

  String _rupees(double value) {
    return '₹${value.toStringAsFixed(2)}';
  }

  // ----------------------------------------------------------
  // MAIN RESPONSIVE LAYOUT
  // ----------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;

    const mobilePages = [0, 1, 2, 3, 4, 5];
    final mobileSelectedIndex = mobilePages.indexOf(_selectedIndex);

    return Scaffold(
      body: Row(
        children: [
          if (wide) _buildSidebar(),
          Expanded(
            child: Column(
              children: [
                _buildTopBar(wide),
                Expanded(child: _buildPage()),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: mobileSelectedIndex < 0 ? 0 : mobileSelectedIndex,
              onDestinationSelected: (index) {
                setState(() {
                  _selectedIndex = mobilePages[index];
                });
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.grid_view_rounded),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.receipt_long_rounded),
                  label: 'Activity',
                ),
                NavigationDestination(
                  icon: Icon(Icons.bar_chart_rounded),
                  label: 'Analytics',
                ),
                NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_rounded),
                  label: 'Budgets',
                ),
                NavigationDestination(
                  icon: Icon(Icons.savings_rounded),
                  label: 'Savings',
                ),
                NavigationDestination(
                  icon: Icon(Icons.auto_awesome_rounded),
                  label: 'AI',
                ),
              ],
            ),
    );
  }

  // ----------------------------------------------------------
  // SIDEBAR
  // ----------------------------------------------------------

  Widget _buildSidebar() {
    return Container(
      width: 248,
      color: navy,
      padding: const EdgeInsets.fromLTRB(20, 28, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: green,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.account_balance_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 11),
              const Expanded(
                child: Text(
                  'Agentic Finance\nAI',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 42),
          const Text(
            'WORKSPACE',
            style: TextStyle(
              color: Color(0xFF8E9BB4),
              fontSize: 10,
              letterSpacing: 1.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 14),
          ...List.generate(_navItems.length, (i) {
            final selected = _selectedIndex == i;

            return Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  setState(() => _selectedIndex = i);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 13,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFF263858)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _navItems[i].icon,
                        size: 19,
                        color: selected
                            ? const Color(0xFF55D6A8)
                            : const Color(0xFF9EABC2),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Text(
                          _navItems[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: selected
                                ? Colors.white
                                : const Color(0xFFB8C2D3),
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF203250),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, color: Color(0xFF55D6A8)),
                SizedBox(height: 9),
                Text(
                  'Your money, clearer.',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Understand spending and plan with confidence.',
                  style: TextStyle(
                    color: Color(0xFFB8C2D3),
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // TOP BAR
  // ----------------------------------------------------------

  Widget _buildTopBar(bool wide) {
    return Container(
      height: 78,
      padding: EdgeInsets.symmetric(horizontal: wide ? 34 : 18),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE9EDF3))),
      ),
      child: Row(
        children: [
          if (!wide) ...[
            const Icon(Icons.account_balance_rounded, color: green),
            const SizedBox(width: 9),
          ],
          Text(
            _navItems[_selectedIndex].label,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: _selectedIndex == 0
                ? _refreshDashboard
                : _loadTransactions,
            tooltip: 'Refresh data',
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFF65738A)),
          ),
          IconButton(
            onPressed: () async {
              await _api.logout();
              if (mounted) widget.onLogout();
            },
            tooltip: 'Log out',
            icon: const Icon(Icons.logout_rounded, color: Color(0xFF65738A)),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // PAGE ROUTING
  // ----------------------------------------------------------

  Widget _buildPage() {
    // AI Assistant
    if (_selectedIndex == 5) {
      return AssistantChatScreen(onSessionExpired: widget.onLogout);
    }

    // Budgets
    if (_selectedIndex == 3) {
      return BudgetManagementScreen(onSessionExpired: widget.onLogout);
    }

    // Savings and Alerts
    if (_selectedIndex == 4) {
      return SavingsAndAlertsScreen(onSessionExpired: widget.onLogout);
    }

    switch (_selectedIndex) {
      case 0:
        return _buildOverviewPage();

      case 1:
        return _buildTransactionsPage();

      case 2:
        return AnalyticsDashboard(
          transactions: _transactions,
          isLoading: _loading,
          error: _error,
          onRefresh: _loadTransactions,
        );

      default:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_navItems[_selectedIndex].icon, size: 46, color: green),
                const SizedBox(height: 14),
                Text(
                  _navItems[_selectedIndex].label,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This module will be implemented in the next development step.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: mutedColor),
                ),
              ],
            ),
          ),
        );
    }
  }

  // ==========================================================
  // OVERVIEW PAGE
  // ==========================================================

  Widget _buildOverviewPage() {
    return RefreshIndicator(
      onRefresh: _refreshDashboard,
      child: ListView(
        padding: const EdgeInsets.all(28),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your financial overview',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'A clear view of your recorded income, spending and plans.',
                    style: TextStyle(color: Color(0xFF78849A)),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: _showAddTransactionInfo,
                icon: const Icon(Icons.add),
                label: const Text('Add transaction'),
                style: FilledButton.styleFrom(backgroundColor: green),
              ),
            ],
          ),
          const SizedBox(height: 25),

          if (_loading && _transactions.isEmpty) ...[
            const LinearProgressIndicator(color: green),
            const SizedBox(height: 12),
            const Text(
              'Loading your transactions…',
              style: TextStyle(color: mutedColor),
            ),
            const SizedBox(height: 16),
          ],
          if (_error != null) _connectionBanner(),

          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1100
                  ? 4
                  : constraints.maxWidth >= 520
                  ? 2
                  : 1;
              final width =
                  (constraints.maxWidth - 16 * (columns - 1)) / columns;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  SizedBox(
                    width: width,
                    child: _summaryCard(
                      'Total income',
                      _income,
                      Icons.south_west_rounded,
                      green,
                      'Money received',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _summaryCard(
                      'Total expenses',
                      _expenses,
                      Icons.north_east_rounded,
                      const Color(0xFFE46D70),
                      'Money spent',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _summaryCard(
                      'Net balance',
                      _balance,
                      Icons.account_balance_wallet_outlined,
                      const Color(0xFF5579E8),
                      'Income minus expenses',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: _summaryCard(
                      'Savings rate',
                      _savingsRate,
                      Icons.savings_outlined,
                      const Color(0xFFE9A23B),
                      _income > 0
                          ? 'Share of income saved'
                          : 'No income recorded',
                      isPercent: true,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 28),

          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > 700;

              final categoryBreakdown = _panel(
                'Expense category breakdown',
                _expenseCategoryBreakdown(),
                minHeight: 270,
              );

              final comparison = _panel(
                'Income vs expenses',
                _incomeExpenseChart(),
                minHeight: 270,
              );

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: comparison),
                    const SizedBox(width: 18),
                    Expanded(flex: 6, child: categoryBreakdown),
                  ],
                );
              }

              return Column(
                children: [
                  comparison,
                  const SizedBox(height: 18),
                  categoryBreakdown,
                ],
              );
            },
          ),
          const SizedBox(height: 28),

          _panel(
            'Monthly spending trend',
            _monthlyExpenseTrendChart(),
            minHeight: 235,
          ),
          const SizedBox(height: 28),

          LayoutBuilder(
            builder: (context, constraints) {
              final insights = _panel(
                'Financial insights',
                _financialInsights(),
                minHeight: 260,
              );
              final quickActions = _panel('Quick actions', _quickActions());

              if (constraints.maxWidth > 700) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: insights),
                    const SizedBox(width: 18),
                    Expanded(flex: 3, child: quickActions),
                  ],
                );
              }

              return Column(
                children: [insights, const SizedBox(height: 18), quickActions],
              );
            },
          ),
          const SizedBox(height: 25),
          _panel('Recent transactions', _recentTransactions()),
          const SizedBox(height: 25),
          const Center(
            child: Text(
              'Financial decisions, made clearer with AI.',
              style: TextStyle(color: mutedColor),
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // SUMMARY CARD
  // ----------------------------------------------------------

  Widget _summaryCard(
    String title,
    double value,
    IconData icon,
    Color color,
    String subtitle, {
    bool isCount = false,
    bool isPercent = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(19),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFEDF0F5)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080E1B31),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFF748097),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: color, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 17),
          Text(
            isPercent
                ? '${value.toStringAsFixed(1)}%'
                : (isCount ? value.toInt().toString() : _rupees(value)),
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 11, color: Color(0xFF98A1B1)),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // GENERIC PANEL
  // ----------------------------------------------------------

  Widget _panel(String title, Widget child, {double? minHeight}) {
    return Container(
      constraints: BoxConstraints(minHeight: minHeight ?? 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFEDF0F5)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080E1B31),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // EXPENSE CATEGORY BREAKDOWN
  // ----------------------------------------------------------

  Widget _expenseCategoryBreakdown() {
    final entries = _expenseCategories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    if (entries.isEmpty) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: Text(
            'No expense transactions to break down.',
            style: TextStyle(color: mutedColor),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final chart = SizedBox(
          width: 150,
          height: 150,
          child: CustomPaint(
            painter: _DoughnutChartPainter(entries: entries),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Total',
                    style: TextStyle(fontSize: 10, color: mutedColor),
                  ),
                  Text(
                    _rupees(_expenses),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

        final legend = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: entries.take(6).toList().asMap().entries.map((entry) {
            final index = entry.key;
            final category = entry.value;
            final color = _categoryColors[index % _categoryColors.length];
            final percentage = _expenses == 0
                ? 0.0
                : (category.value / _expenses) * 100;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 9, height: 9, color: color),
                  const SizedBox(width: 7),
                  Text(
                    '${category.key}  ${percentage.toStringAsFixed(1)}%',
                    style: const TextStyle(fontSize: 11, color: textColor),
                  ),
                ],
              ),
            );
          }).toList(),
        );

        if (constraints.maxWidth < 390) {
          return Column(children: [chart, const SizedBox(height: 16), legend]);
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [chart, const SizedBox(width: 16), legend],
        );
      },
    );
  }

  // ----------------------------------------------------------
  // INCOME AND EXPENSE COMPARISON
  // ----------------------------------------------------------

  Widget _incomeExpenseChart() {
    final highest = max(_income, _expenses);
    if (highest <= 0) {
      return const SizedBox(
        height: 190,
        child: Center(
          child: Text(
            'Add income or expense transactions to see a comparison.',
            textAlign: TextAlign.center,
            style: TextStyle(color: mutedColor),
          ),
        ),
      );
    }

    Widget comparisonBar(String label, double value, Color color) {
      final fraction = (value / highest).clamp(0.0, 1.0).toDouble();
      return Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Color(0xFF64718A),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  _rupees(value),
                  style: const TextStyle(
                    color: textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 12,
                color: color,
                backgroundColor: const Color(0xFFF0F2F6),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Totals across your recorded transactions',
          style: TextStyle(fontSize: 11, color: mutedColor),
        ),
        const SizedBox(height: 25),
        comparisonBar('Income', _income, green),
        comparisonBar('Expenses', _expenses, const Color(0xFFE46D70)),
        const SizedBox(height: 2),
        _insightRow('Net balance', _rupees(_balance)),
      ],
    );
  }

  // ----------------------------------------------------------
  // MONTHLY EXPENSE TREND
  // ----------------------------------------------------------

  Widget _monthlyExpenseTrendChart() {
    final months = _monthlyExpenseTrend;
    final maximum = months.fold<double>(
      0,
      (current, month) => max(current, month.value),
    );

    if (maximum <= 0) {
      return const SizedBox(
        height: 150,
        child: Center(
          child: Text(
            'No expenses recorded in the last six calendar months.',
            style: TextStyle(color: mutedColor),
          ),
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 150,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: months.map((month) {
              final factor = maximum <= 0
                  ? 0.0
                  : (month.value / maximum).clamp(0.0, 1.0).toDouble();
              final barHeight = factor == 0 ? 0.0 : max(6.0, factor * 98);

              return Expanded(
                child: Tooltip(
                  message: '${month.key}: ${_rupees(month.value)}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [
                        Text(
                          _compactRupees(month.value),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 9,
                            color: Color(0xFF78849A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              width: 22,
                              height: barHeight,
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF19A77A,
                                ).withValues(alpha: factor == 0 ? 0.12 : 0.85),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(6),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          month.key,
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFF78849A),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Expenses by calendar month, including the current month to date.',
            style: TextStyle(fontSize: 11, color: mutedColor),
          ),
        ),
      ],
    );
  }

  String _compactRupees(double value) {
    final absolute = value.abs();
    if (absolute >= 1000000) {
      return '₹${(value / 1000000).toStringAsFixed(1)}m';
    }
    if (absolute >= 1000) {
      return '₹${(value / 1000).toStringAsFixed(1)}k';
    }
    return '₹${value.toStringAsFixed(0)}';
  }

  // ----------------------------------------------------------
  // FINANCIAL INSIGHTS
  // ----------------------------------------------------------

  Widget _financialInsights() {
    final categories = _expenseCategories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final highest = categories.isEmpty ? null : categories.first;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FAF6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.insights_outlined, color: Color(0xFF15966D)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Calculated from your transactions',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF176B52),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _insightRow(
            'Highest spending category',
            highest == null ? 'No expenses yet' : highest.key,
          ),
          const SizedBox(height: 10),
          _insightRow(
            'Highest category amount',
            highest == null ? _rupees(0) : _rupees(highest.value),
          ),
          const SizedBox(height: 10),
          _insightRow(
            'Current-month savings',
            _hasCurrentMonthTransactions
                ? _rupees(_currentMonthSavings)
                : 'No current-month transactions',
          ),
          const SizedBox(height: 10),
          _insightRow('Budget status', _budgetStatusSummary()),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 12),
          const Text(
            'Recent unusual expense alerts',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          const SizedBox(height: 8),
          _unusualExpenseAlertList(),
        ],
      ),
    );
  }

  String _budgetStatusSummary() {
    if (_overviewDataLoading) return 'Loading budget status…';
    if (_overviewDataError != null) return 'Unavailable';

    final budget = _asMap(_overviewData['budget']);
    if (budget.isEmpty) return 'No budget data available';

    final records = [
      ..._asMapList(budget['budgets']),
      ..._asMapList(budget['warnings']),
    ];
    final exceeded = <String>{};
    final approaching = <String>{};
    final atLimit = <String>{};
    final approved = <String>{};

    for (final record in records) {
      final category = (record['category'] ?? 'Category').toString();
      final status = (record['status'] ?? '').toString().toLowerCase();
      if (status == 'exceeded') {
        exceeded.add(category);
      } else if (status == 'approaching') {
        approaching.add(category);
      } else if (status == 'at_limit') {
        atLimit.add(category);
      } else if (status == 'under_limit' &&
          record['is_approved'] != false &&
          record['is_suggestion'] != true) {
        approved.add(category);
      }
    }

    if (exceeded.isNotEmpty) {
      return '${exceeded.length} ${exceeded.length == 1 ? 'category' : 'categories'} over limit';
    }
    if (atLimit.isNotEmpty) {
      return '${atLimit.length} ${atLimit.length == 1 ? 'category' : 'categories'} at limit';
    }
    if (approaching.isNotEmpty) {
      return '${approaching.length} ${approaching.length == 1 ? 'category' : 'categories'} approaching limit';
    }
    if (approved.isNotEmpty) {
      return '${approved.length} approved ${approved.length == 1 ? 'budget' : 'budgets'} on track';
    }
    return 'No approved budgets';
  }

  Widget _unusualExpenseAlertList() {
    final monitoring = _asMap(_overviewData['monitoring']);
    final alerts =
        _asMapList(
            monitoring['alerts'],
          ).where((alert) => alert['type'] == 'unusual_expense').toList()
          ..sort((a, b) {
            final aDate =
                DateTime.tryParse((a['date'] ?? '').toString()) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            final bDate =
                DateTime.tryParse((b['date'] ?? '').toString()) ??
                DateTime.fromMillisecondsSinceEpoch(0);
            return bDate.compareTo(aDate);
          });

    if (_overviewDataLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(color: green),
      );
    }
    if (_overviewDataError != null) {
      return Text(
        _overviewDataError!,
        style: const TextStyle(fontSize: 11, color: mutedColor),
      );
    }
    if (alerts.isEmpty) {
      final hasMonitoringData = monitoring['data_available'] == true;
      return Text(
        hasMonitoringData
            ? 'No unusual expenses have been flagged.'
            : 'Add transactions to enable expense monitoring.',
        style: const TextStyle(fontSize: 11, color: mutedColor),
      );
    }

    return Column(
      children: alerts.take(2).map((alert) {
        final category = (alert['category'] ?? 'Expense').toString();
        final description = (alert['description'] ?? category).toString();
        final reason = (alert['reason'] ?? '').toString();
        final date = (alert['date'] ?? '').toString();
        final amount = _amount(alert['amount']);

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 7),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF7E9),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: const Color(0xFFF3E0BD)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: Color(0xFFAD741D),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$category · $description',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                    if (reason.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        reason,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          color: Color(0xFF80591D),
                        ),
                      ),
                    ],
                    if (date.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          date,
                          style: const TextStyle(
                            fontSize: 9,
                            color: Color(0xFF8A7556),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _rupees(amount),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF80591D),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return {};
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return [];
    return value.map(_asMap).where((item) => item.isNotEmpty).toList();
  }

  Widget _insightRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: mutedColor),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _quickActions() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _showAddTransactionInfo,
            icon: const Icon(Icons.add),
            label: const Text('Add transaction'),
            style: FilledButton.styleFrom(
              backgroundColor: green,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _selectedIndex = 1),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('View all transactions'),
            style: OutlinedButton.styleFrom(
              foregroundColor: navy,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------
  // RECENT TRANSACTIONS
  // ----------------------------------------------------------

  Widget _recentTransactions() {
    if (_transactions.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text(
            'No transactions found yet.',
            style: TextStyle(color: mutedColor),
          ),
        ),
      );
    }

    final recent = _transactions.toList()
      ..sort((a, b) {
        final aDate =
            DateTime.tryParse((a['date'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final bDate =
            DateTime.tryParse((b['date'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate);
      });
    final latestFive = recent.take(5).toList();

    return Column(
      children: latestFive.map((transaction) {
        final expense =
            (transaction['type'] ?? '').toString().toLowerCase() == 'expense';

        final amount = _amount(transaction['amount']);

        return Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Color(0xFFF0F2F6))),
          ),
          child: Row(
            children: [
              Container(
                width: 39,
                height: 39,
                decoration: BoxDecoration(
                  color: expense
                      ? const Color(0xFFFFEEEE)
                      : const Color(0xFFE9F8F1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  expense
                      ? Icons.shopping_bag_outlined
                      : Icons.south_west_rounded,
                  color: expense ? const Color(0xFFE46D70) : green,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (transaction['description'] ?? 'Transaction').toString(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: Color(0xFF27344B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${transaction['category'] ?? 'Other'} • '
                      '${transaction['date'] ?? ''}',
                      style: const TextStyle(fontSize: 10, color: mutedColor),
                    ),
                  ],
                ),
              ),
              Text(
                '${expense ? '-' : '+'}${_rupees(amount)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  color: expense
                      ? const Color(0xFFE16C70)
                      : const Color(0xFF15966D),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ----------------------------------------------------------
  // CONNECTION BANNER
  // ----------------------------------------------------------

  Widget _connectionBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5E5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF5D9A8)),
      ),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, color: Color(0xFFAD741D)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error ?? 'Backend connection error.',
              style: const TextStyle(color: Color(0xFF80591D), fontSize: 12),
            ),
          ),
          TextButton(onPressed: _loadTransactions, child: const Text('Retry')),
        ],
      ),
    );
  }

  // ==========================================================
  // TRANSACTIONS PAGE
  // ==========================================================

  Widget _buildTransactionsPage() {
    final categorySet = _transactions
        .map((transaction) => (transaction['category'] ?? 'Other').toString())
        .toSet();
    final sortedCategories = categorySet.toList()..sort();
    final categories = ['All', ...sortedCategories];

    final search = _transactionSearchController.text.trim().toLowerCase();

    final filtered = _transactions.where((transaction) {
      final description = (transaction['description'] ?? '')
          .toString()
          .toLowerCase();

      final category = (transaction['category'] ?? 'Other').toString();

      final type = (transaction['type'] ?? '').toString().toLowerCase();

      final matchesSearch =
          description.contains(search) ||
          category.toLowerCase().contains(search);

      final matchesType =
          _transactionTypeFilter == 'All' ||
          type == _transactionTypeFilter.toLowerCase();

      final matchesCategory =
          _transactionCategoryFilter == 'All' ||
          category == _transactionCategoryFilter;

      return matchesSearch && matchesType && matchesCategory;
    }).toList();

    return RefreshIndicator(
      onRefresh: _loadTransactions,
      child: ListView(
        padding: const EdgeInsets.all(28),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'All transactions',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      color: textColor,
                    ),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'View and manage your income and expenses.',
                    style: TextStyle(color: Color(0xFF78849A)),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _showCsvImportDialog,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: const Text('Import CSV'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: navy,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _showDeleteTransactionsByMonth,
                    icon: const Icon(Icons.delete_sweep_outlined),
                    label: const Text('Delete by Month'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFB34242),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 13,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _showAddTransactionInfo,
                    icon: const Icon(Icons.add),
                    label: const Text('Add transaction'),
                    style: FilledButton.styleFrom(backgroundColor: green),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Search field
          TextField(
            controller: _transactionSearchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search description or category...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _transactionSearchController.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFEDF0F5)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFEDF0F5)),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Filters
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: _transactionTypeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Transaction type',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All types')),
                    DropdownMenuItem(value: 'Income', child: Text('Income')),
                    DropdownMenuItem(value: 'Expense', child: Text('Expense')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _transactionTypeFilter = value;
                      });
                    }
                  },
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: categories.contains(_transactionCategoryFilter)
                      ? _transactionCategoryFilter
                      : 'All',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                  items: categories.map((category) {
                    return DropdownMenuItem(
                      value: category,
                      child: Text(
                        category == 'All' ? 'All categories' : category,
                      ),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() {
                        _transactionCategoryFilter = value;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          Row(
            children: [
              const Text(
                'Transaction history',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: textColor,
                ),
              ),
              const Spacer(),
              Text(
                '${filtered.length} record(s)',
                style: const TextStyle(color: Color(0xFF78849A), fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (_loading && _transactions.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_error != null && _transactions.isEmpty)
            _connectionBanner()
          else if (filtered.isEmpty)
            Container(
              padding: const EdgeInsets.all(35),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Column(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 42,
                    color: Color(0xFF9AA5B5),
                  ),
                  SizedBox(height: 12),
                  Text(
                    'No matching transactions found.',
                    style: TextStyle(color: mutedColor),
                  ),
                ],
              ),
            )
          else
            ...filtered.map(_transactionListItem),
        ],
      ),
    );
  }

  Future<void> _showCsvImportDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => CsvTransactionImportDialog(
        api: _api,
        onSessionExpired: widget.onLogout,
        onImported: _refreshDashboard,
      ),
    );
  }

  Future<void> _showDeleteTransactionsByMonth() async {
    await showDialog<void>(
      context: context,
      builder: (_) => DeleteTransactionsMonthDialog(
        api: _api,
        transactions: _transactions,
        onDeleted: _refreshDashboard,
        onSessionExpired: widget.onLogout,
      ),
    );
  }

  // ----------------------------------------------------------
  // TRANSACTION LIST ITEM
  // ----------------------------------------------------------

  Widget _transactionListItem(Map<String, dynamic> transaction) {
    final isExpense =
        (transaction['type'] ?? '').toString().toLowerCase() == 'expense';

    final amount = _amount(transaction['amount']);
    final id = (transaction['id'] ?? '').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEDF0F5)),
      ),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: isExpense
                  ? const Color(0xFFFFEEEE)
                  : const Color(0xFFE9F8F1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isExpense
                  ? Icons.shopping_bag_outlined
                  : Icons.south_west_rounded,
              color: isExpense ? const Color(0xFFE46D70) : green,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (transaction['description'] ?? 'Transaction').toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF27344B),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '${transaction['category'] ?? 'Other'} • '
                  '${transaction['date'] ?? ''}',
                  style: const TextStyle(fontSize: 11, color: mutedColor),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${isExpense ? '-' : '+'}${_rupees(amount)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: isExpense
                      ? const Color(0xFFE16C70)
                      : const Color(0xFF15966D),
                ),
              ),
              TextButton(
                onPressed: id.isEmpty ? null : () => _deleteTransaction(id),
                child: const Text(
                  'Delete',
                  style: TextStyle(color: Color(0xFFE16C70)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------
  // DELETE TRANSACTION
  // ----------------------------------------------------------

  Future<void> _deleteTransaction(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete transaction?'),
          content: const Text(
            'Are you sure you want to delete this transaction?',
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext, false);
              },
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE16C70),
              ),
              onPressed: () {
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    try {
      await _api.deleteTransaction(id);

      if (!mounted) return;

      await _loadTransactions();
      unawaited(_loadOverviewData());

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaction deleted successfully.')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete transaction: $e')),
      );
    }
  }

  // ==========================================================
  // ADD TRANSACTION DIALOG
  // ==========================================================

  Future<void> _showAddTransactionInfo() async {
    final descriptionController = TextEditingController();
    final amountController = TextEditingController();

    String selectedType = 'expense';
    String selectedCategory = 'Food';
    DateTime selectedDate = DateTime.now();
    bool saving = false;

    String formatDate(DateTime date) {
      final month = date.month.toString().padLeft(2, '0');
      final day = date.day.toString().padLeft(2, '0');

      return '${date.year}-$month-$day';
    }

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                title: const Text('Add transaction'),
                content: SizedBox(
                  width: 420,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: descriptionController,
                          decoration: const InputDecoration(
                            labelText: 'Description',
                            hintText: 'e.g. Monthly grocery shopping',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.description_outlined),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: amountController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Amount (₹)',
                            hintText: 'Enter amount',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.currency_rupee),
                          ),
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: selectedType,
                          decoration: const InputDecoration(
                            labelText: 'Transaction type',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'income',
                              child: Text('Income'),
                            ),
                            DropdownMenuItem(
                              value: 'expense',
                              child: Text('Expense'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value == null) return;

                            setDialogState(() {
                              selectedType = value;
                              selectedCategory = value == 'income'
                                  ? 'Salary'
                                  : 'Food';
                            });
                          },
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          key: ValueKey(selectedType),
                          initialValue: selectedCategory,
                          decoration: const InputDecoration(
                            labelText: 'Category',
                            border: OutlineInputBorder(),
                          ),
                          items:
                              (selectedType == 'income'
                                      ? [
                                          'Salary',
                                          'Business',
                                          'Investment',
                                          'Other',
                                        ]
                                      : [
                                          'Food',
                                          'Transport',
                                          'Shopping',
                                          'Bills',
                                          'Health',
                                          'Education',
                                          'Entertainment',
                                          'Other',
                                        ])
                                  .map(
                                    (category) => DropdownMenuItem(
                                      value: category,
                                      child: Text(category),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() {
                                selectedCategory = value;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.calendar_today),
                          label: Text(formatDate(selectedDate)),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: selectedDate,
                              firstDate: DateTime(2000),
                              lastDate: DateTime.now(),
                            );

                            if (picked != null) {
                              setDialogState(() {
                                selectedDate = picked;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => Navigator.pop(dialogContext),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            final description = descriptionController.text
                                .trim();

                            final amount = double.tryParse(
                              amountController.text.trim(),
                            );

                            if (description.isEmpty ||
                                amount == null ||
                                !amount.isFinite ||
                                amount <= 0) {
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Enter a description and a valid amount greater than zero.',
                                  ),
                                ),
                              );
                              return;
                            }

                            setDialogState(() {
                              saving = true;
                            });

                            try {
                              await _api.createTransaction(
                                date: formatDate(selectedDate),
                                description: description,
                                amount: amount,
                                type: selectedType,
                                category: selectedCategory,
                              );

                              if (!mounted || !dialogContext.mounted) return;

                              Navigator.pop(dialogContext);

                              await _loadTransactions();
                              unawaited(_loadOverviewData());

                              if (!mounted) return;

                              ScaffoldMessenger.of(this.context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Transaction added successfully!',
                                  ),
                                  backgroundColor: green,
                                ),
                              );
                            } catch (e) {
                              if (!dialogContext.mounted) return;

                              setDialogState(() {
                                saving = false;
                              });

                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not save transaction: $e',
                                  ),
                                ),
                              );
                            }
                          },
                    style: FilledButton.styleFrom(backgroundColor: green),
                    child: saving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save transaction'),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      descriptionController.dispose();
      amountController.dispose();
    }
  }
}

class _DoughnutChartPainter extends CustomPainter {
  _DoughnutChartPainter({required this.entries});

  final List<MapEntry<String, double>> entries;

  @override
  void paint(Canvas canvas, Size size) {
    final total = entries.fold<double>(0, (sum, entry) => sum + entry.value);
    if (total <= 0) return;

    final rect = Offset.zero & size;
    final colors = const [
      Color(0xFF19A77A),
      Color(0xFF5579E8),
      Color(0xFFE46D70),
      Color(0xFFE9A23B),
      Color(0xFF9B79D6),
      Color(0xFF5AA9BD),
    ];
    var start = -pi / 2;

    for (var i = 0; i < entries.length; i++) {
      final sweep = entries[i].value / total * pi * 2;
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect.deflate(12), start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DoughnutChartPainter oldDelegate) {
    return oldDelegate.entries != entries;
  }
}
