import 'dart:math';

import 'package:flutter/material.dart';

const _navy = Color(0xFF14213D);
const _green = Color(0xFF19A77A);
const _muted = Color(0xFF78849A);
const _text = Color(0xFF17243B);
const _border = Color(0xFFE9EDF3);
const _expenseColor = Color(0xFFE46D70);
const _categoryColors = [
  _green,
  Color(0xFF5579E8),
  _expenseColor,
  Color(0xFFE9A23B),
  Color(0xFF9B79D6),
  Color(0xFF5AA9BD),
  Color(0xFF45A39B),
  Color(0xFFCC7A3F),
];

enum _AnalyticsPeriod { month, year, allTime, dateRange }

class AnalyticsDashboard extends StatefulWidget {
  const AnalyticsDashboard({
    super.key,
    required this.transactions,
    required this.isLoading,
    required this.onRefresh,
    this.error,
  });

  final List<Map<String, dynamic>> transactions;
  final bool isLoading;
  final String? error;
  final Future<void> Function() onRefresh;

  @override
  State<AnalyticsDashboard> createState() => _AnalyticsDashboardState();
}

class _AnalyticsDashboardState extends State<AnalyticsDashboard> {
  static const _months = [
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
  ];

  _AnalyticsPeriod _period = _AnalyticsPeriod.allTime;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  DateTimeRange? _dateRange;

  List<int> get _availableYears {
    final years = <int>{DateTime.now().year, _selectedYear};
    for (final transaction in widget.transactions) {
      final date = _transactionDate(transaction);
      if (date != null) years.add(date.year);
    }
    return years.toList()..sort((a, b) => b.compareTo(a));
  }

  List<Map<String, dynamic>> get _filteredTransactions {
    final range = _dateRange;
    return widget.transactions.where((transaction) {
      final date = _transactionDate(transaction);
      final amount = _transactionAmount(transaction['amount']);
      final type = (transaction['type'] ?? '').toString().toLowerCase();
      if (date == null ||
          amount <= 0 ||
          (type != 'income' && type != 'expense')) {
        return false;
      }

      switch (_period) {
        case _AnalyticsPeriod.month:
          return date.year == _selectedYear && date.month == _selectedMonth;
        case _AnalyticsPeriod.year:
          return date.year == _selectedYear;
        case _AnalyticsPeriod.allTime:
          return true;
        case _AnalyticsPeriod.dateRange:
          if (range == null) return false;
          final day = DateTime(date.year, date.month, date.day);
          final firstDay = DateTime(
            range.start.year,
            range.start.month,
            range.start.day,
          );
          final lastDay = DateTime(
            range.end.year,
            range.end.month,
            range.end.day,
          );
          return !day.isBefore(firstDay) && !day.isAfter(lastDay);
      }
    }).toList();
  }

  double _transactionAmount(dynamic value) {
    final amount = value is num ? value.toDouble() : double.tryParse('$value');
    if (amount == null || !amount.isFinite || amount <= 0) return 0;
    return amount;
  }

  DateTime? _transactionDate(Map<String, dynamic> transaction) =>
      DateTime.tryParse((transaction['date'] ?? '').toString());

  @override
  Widget build(BuildContext context) {
    final transactions = _filteredTransactions;
    final income = _sumType(transactions, 'income');
    final expenses = _sumType(transactions, 'expense');
    final balance = income - expenses;
    final savingsRate = income <= 0 ? 0.0 : balance / income * 100;
    final months = _monthSummaries(transactions);
    final categories = _categorySummaries(transactions, expenses);
    final noDateRange =
        _period == _AnalyticsPeriod.dateRange && _dateRange == null;

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(28),
        children: [
          _pageHeader(),
          const SizedBox(height: 22),
          if (widget.isLoading && widget.transactions.isEmpty) ...[
            const LinearProgressIndicator(color: _green),
            const SizedBox(height: 10),
            const Text(
              'Loading your transactions…',
              style: TextStyle(color: _muted),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.error != null) _errorBanner(),
          _filterPanel(),
          const SizedBox(height: 22),
          _sectionTitle('Financial summary', subtitle: _periodLabel()),
          const SizedBox(height: 12),
          _summaryCards(
            income: income,
            expenses: expenses,
            balance: balance,
            savingsRate: savingsRate,
          ),
          if (noDateRange) ...[
            const SizedBox(height: 18),
            const _EmptyPanel(
              icon: Icons.date_range_outlined,
              message: 'Choose a start and end date to view this period.',
            ),
          ] else if (transactions.isEmpty && !widget.isLoading) ...[
            const SizedBox(height: 18),
            _EmptyPanel(
              icon: Icons.receipt_long_outlined,
              message: widget.error != null
                  ? 'Transaction data is unavailable. Try refreshing.'
                  : 'No transactions were recorded for this period.',
            ),
          ],
          const SizedBox(height: 24),
          _sectionTitle(
            'Monthly analysis',
            subtitle: 'Income, expenses and savings by month',
          ),
          const SizedBox(height: 12),
          _monthlyCharts(months),
          const SizedBox(height: 24),
          _sectionTitle(
            'Category analysis',
            subtitle: 'Expense distribution for the selected period',
          ),
          const SizedBox(height: 12),
          _categoryPanel(categories, expenses),
          const SizedBox(height: 24),
          _sectionTitle(
            'Spending insights',
            subtitle: 'Calculated from your recorded transactions',
          ),
          const SizedBox(height: 12),
          _spendingInsights(months, categories),
          const SizedBox(height: 24),
          _sectionTitle(
            'Month-wise financial summary',
            subtitle: 'Only months with recorded activity are listed',
          ),
          const SizedBox(height: 12),
          _monthSummaryTable(months),
          const SizedBox(height: 18),
        ],
      ),
    );
  }

  Widget _pageHeader() {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 12,
      children: [
        const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Financial analytics',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: _text,
              ),
            ),
            SizedBox(height: 5),
            Text(
              'Explore how your income and spending change over time.',
              style: TextStyle(color: _muted),
            ),
          ],
        ),
        OutlinedButton.icon(
          onPressed: widget.onRefresh,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh data'),
          style: OutlinedButton.styleFrom(foregroundColor: _navy),
        ),
      ],
    );
  }

  Widget _errorBanner() {
    return Container(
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
              widget.error!,
              style: const TextStyle(color: Color(0xFF80591D), fontSize: 12),
            ),
          ),
          TextButton(onPressed: widget.onRefresh, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _filterPanel() {
    final years = _availableYears;
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Filter analytics',
            style: TextStyle(
              color: _text,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<_AnalyticsPeriod>(
                  key: const ValueKey('analytics-period-filter'),
                  initialValue: _period,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Period',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: _AnalyticsPeriod.month,
                      child: Text('Month'),
                    ),
                    DropdownMenuItem(
                      value: _AnalyticsPeriod.year,
                      child: Text('Year'),
                    ),
                    DropdownMenuItem(
                      value: _AnalyticsPeriod.allTime,
                      child: Text('All time'),
                    ),
                    DropdownMenuItem(
                      value: _AnalyticsPeriod.dateRange,
                      child: Text('Date range'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _period = value);
                  },
                ),
              ),
              if (_period == _AnalyticsPeriod.month)
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<int>(
                    key: const ValueKey('analytics-month-filter'),
                    initialValue: _selectedMonth,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Month',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: List.generate(
                      _months.length,
                      (index) => DropdownMenuItem(
                        value: index + 1,
                        child: Text(_months[index]),
                      ),
                    ),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedMonth = value);
                      }
                    },
                  ),
                ),
              if (_period == _AnalyticsPeriod.year ||
                  _period == _AnalyticsPeriod.month)
                SizedBox(
                  width: 140,
                  child: DropdownButtonFormField<int>(
                    key: const ValueKey('analytics-year-filter'),
                    initialValue: _selectedYear,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Year',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: years
                        .map(
                          (year) => DropdownMenuItem(
                            value: year,
                            child: Text('$year'),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedYear = value);
                      }
                    },
                  ),
                ),
              if (_period == _AnalyticsPeriod.dateRange)
                OutlinedButton.icon(
                  key: const ValueKey('analytics-date-range-picker'),
                  onPressed: _selectDateRange,
                  icon: const Icon(Icons.date_range_outlined),
                  label: Text(
                    _dateRange == null
                        ? 'Choose date range'
                        : '${_formatDate(_dateRange!.start)} – ${_formatDate(_dateRange!.end)}',
                  ),
                ),
              if (_period == _AnalyticsPeriod.dateRange && _dateRange != null)
                TextButton(
                  onPressed: () => setState(() => _dateRange = null),
                  child: const Text('Clear range'),
                ),
            ],
          ),
          if (_period == _AnalyticsPeriod.dateRange && _dateRange == null) ...[
            const SizedBox(height: 8),
            const Text(
              'Select a date range to filter the loaded transaction history.',
              style: TextStyle(color: _muted, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _selectDateRange() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDateRange: _dateRange,
      helpText: 'Select analytics date range',
    );
    if (selected != null && mounted) {
      setState(() => _dateRange = selected);
    }
  }

  String _periodLabel() {
    switch (_period) {
      case _AnalyticsPeriod.month:
        return '${_months[_selectedMonth - 1]} $_selectedYear';
      case _AnalyticsPeriod.year:
        return '$_selectedYear';
      case _AnalyticsPeriod.allTime:
        return 'All recorded transactions';
      case _AnalyticsPeriod.dateRange:
        if (_dateRange == null) return 'Select a date range';
        return '${_formatDate(_dateRange!.start)} – ${_formatDate(_dateRange!.end)}';
    }
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Widget _summaryCards({
    required double income,
    required double expenses,
    required double balance,
    required double savingsRate,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1100
            ? 4
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        final cardWidth = (constraints.maxWidth - 14 * (columns - 1)) / columns;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            SizedBox(
              width: cardWidth,
              child: _metricCard(
                'Total income',
                income,
                Icons.south_west_rounded,
                _green,
                'Income in selected period',
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _metricCard(
                'Total expenses',
                expenses,
                Icons.north_east_rounded,
                _expenseColor,
                'Expenses in selected period',
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _metricCard(
                'Net balance',
                balance,
                Icons.account_balance_wallet_outlined,
                const Color(0xFF5579E8),
                'Income minus expenses',
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _metricCard(
                'Savings rate',
                savingsRate,
                Icons.savings_outlined,
                const Color(0xFFE9A23B),
                income > 0 ? 'Share of income remaining' : 'No income recorded',
                percent: true,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _metricCard(
    String title,
    double value,
    IconData icon,
    Color color,
    String subtitle, {
    bool percent = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080E1B31),
            blurRadius: 16,
            offset: Offset(0, 5),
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
                    color: _muted,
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
          const SizedBox(height: 15),
          Text(
            percent ? '${value.toStringAsFixed(1)}%' : _money(value),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              color: _text,
            ),
          ),
          const SizedBox(height: 5),
          Text(subtitle, style: const TextStyle(fontSize: 11, color: _muted)),
        ],
      ),
    );
  }

  Widget _monthlyCharts(List<_MonthStats> months) {
    final hasActivity = months.any((month) => month.transactionCount > 0);
    return Column(
      children: [
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Monthly income vs expenses',
                style: TextStyle(
                  color: _text,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Compare money received and spent in each month.',
                style: TextStyle(color: _muted, fontSize: 11),
              ),
              const SizedBox(height: 14),
              const Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  _Legend(color: _green, label: 'Income'),
                  _Legend(color: _expenseColor, label: 'Expenses'),
                ],
              ),
              const SizedBox(height: 8),
              if (hasActivity)
                _comparisonChart(months)
              else
                const _EmptyPanel(
                  icon: Icons.bar_chart_rounded,
                  message: 'No monthly transactions for this period.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Monthly savings trend',
                style: TextStyle(
                  color: _text,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Net savings are calculated as income minus expenses.',
                style: TextStyle(color: _muted, fontSize: 11),
              ),
              const SizedBox(height: 12),
              if (hasActivity)
                _savingsChart(months)
              else
                const _EmptyPanel(
                  icon: Icons.show_chart_rounded,
                  message: 'No monthly savings data for this period.',
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _comparisonChart(List<_MonthStats> months) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = max(
          constraints.maxWidth,
          months.length * 60.0,
        ).toDouble();
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: chartWidth,
            height: 190,
            child: CustomPaint(painter: _MonthlyComparisonPainter(months)),
          ),
        );
      },
    );
  }

  Widget _savingsChart(List<_MonthStats> months) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = max(
          constraints.maxWidth,
          months.length * 60.0,
        ).toDouble();
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: chartWidth,
            height: 165,
            child: CustomPaint(painter: _MonthlySavingsPainter(months)),
          ),
        );
      },
    );
  }

  Widget _categoryPanel(List<_CategoryStats> categories, double expenses) {
    if (categories.isEmpty) {
      return const _EmptyPanel(
        icon: Icons.pie_chart_outline_rounded,
        message: 'No expense transactions for this period.',
      );
    }

    return _panel(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final chart = SizedBox(
            width: 190,
            height: 190,
            child: CustomPaint(
              painter: _CategoryDonutPainter(categories),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(34),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Expenses',
                        style: TextStyle(fontSize: 10, color: _muted),
                      ),
                      Text(
                        _money(expenses),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: _text,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          final legend = Column(
            children: categories.asMap().entries.map((entry) {
              final category = entry.value;
              final color = _categoryColors[entry.key % _categoryColors.length];
              return Padding(
                padding: const EdgeInsets.only(bottom: 13),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            category.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${category.percentage.toStringAsFixed(1)}%',
                          style: const TextStyle(
                            color: _muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _money(category.amount),
                          style: const TextStyle(
                            color: _text,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (category.percentage / 100).clamp(0.0, 1.0),
                      minHeight: 5,
                      color: color,
                      backgroundColor: const Color(0xFFF0F2F6),
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ],
                ),
              );
            }).toList(),
          );

          if (constraints.maxWidth >= 620) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                chart,
                const SizedBox(width: 22),
                Expanded(child: legend),
              ],
            );
          }
          return Column(children: [chart, const SizedBox(height: 12), legend]);
        },
      ),
    );
  }

  Widget _spendingInsights(
    List<_MonthStats> months,
    List<_CategoryStats> categories,
  ) {
    final activeMonths = months
        .where((month) => month.transactionCount > 0)
        .toList();
    final spendingMonths = activeMonths
        .where((month) => month.expenses > 0)
        .toList();
    final averageExpenses = activeMonths.isEmpty
        ? null
        : activeMonths.fold<double>(0, (sum, month) => sum + month.expenses) /
              activeMonths.length;

    _MonthStats? highestMonth;
    _MonthStats? lowestMonth;
    for (final month in spendingMonths) {
      if (highestMonth == null || month.expenses > highestMonth.expenses) {
        highestMonth = month;
      }
      if (lowestMonth == null || month.expenses < lowestMonth.expenses) {
        lowestMonth = month;
      }
    }

    final observations = <String>[];
    if (categories.isNotEmpty) {
      final highestCategory = categories.first;
      observations.add(
        '${highestCategory.name} is the largest expense category at '
        '${highestCategory.percentage.toStringAsFixed(1)}% of recorded spending.',
      );
    }
    if (activeMonths.length >= 2) {
      final previous = activeMonths[activeMonths.length - 2];
      final latest = activeMonths.last;
      if (previous.expenses > 0) {
        final change =
            (latest.expenses - previous.expenses) / previous.expenses * 100;
        final direction = change > 0 ? 'increased' : 'decreased';
        observations.add(
          'Expenses $direction by ${change.abs().toStringAsFixed(1)}% in '
          '${latest.label} compared with ${previous.label}.',
        );
      } else if (latest.expenses > 0) {
        observations.add(
          'Expenses were recorded in ${latest.label}; '
          '${previous.label} had no recorded expenses.',
        );
      } else {
        observations.add(
          'No expenses were recorded in the two latest active months.',
        );
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = min(230.0, constraints.maxWidth).toDouble();
        final metrics = Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _insightTile(
              'Highest spending month',
              highestMonth?.label ?? 'No expense data',
              highestMonth == null ? '—' : _money(highestMonth.expenses),
              Icons.trending_up_rounded,
              _expenseColor,
              width: tileWidth,
            ),
            _insightTile(
              'Lowest spending month',
              lowestMonth?.label ?? 'No expense data',
              lowestMonth == null ? '—' : _money(lowestMonth.expenses),
              Icons.trending_down_rounded,
              _green,
              width: tileWidth,
            ),
            _insightTile(
              'Average monthly expenses',
              averageExpenses == null
                  ? 'No activity'
                  : '${_money(averageExpenses)} per active month',
              'Based on months with transactions',
              Icons.calculate_outlined,
              const Color(0xFF5579E8),
              width: tileWidth,
            ),
          ],
        );

        final observationsPanel = Container(
          width: double.infinity,
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FAF6),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Spending patterns',
                style: TextStyle(
                  color: Color(0xFF176B52),
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              if (observations.isEmpty)
                const Text(
                  'More recorded activity is needed to identify a spending pattern.',
                  style: TextStyle(color: _muted, fontSize: 11),
                )
              else
                ...observations.map(
                  (observation) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.circle, size: 6, color: _green),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            observation,
                            style: const TextStyle(
                              color: _text,
                              fontSize: 11,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        return Column(
          children: [metrics, const SizedBox(height: 14), observationsPanel],
        );
      },
    );
  }

  Widget _insightTile(
    String title,
    String value,
    String detail,
    IconData icon,
    Color color, {
    required double width,
  }) {
    return SizedBox(
      width: width,
      child: _panel(
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _text,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: _muted, fontSize: 9),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _monthSummaryTable(List<_MonthStats> months) {
    final activeMonths = months
        .where((month) => month.transactionCount > 0)
        .toList();
    if (activeMonths.isEmpty) {
      return const _EmptyPanel(
        icon: Icons.table_chart_outlined,
        message: 'No month-wise transaction summary is available.',
      );
    }

    return _panel(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tableWidth = max(480.0, constraints.maxWidth).toDouble();
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: tableWidth,
              child: Column(
                children: [
                  _monthTableRow(
                    month: 'Month',
                    income: 'Income',
                    expenses: 'Expenses',
                    savings: 'Net savings',
                    heading: true,
                  ),
                  const Divider(height: 1),
                  ...activeMonths.map(
                    (month) => _monthTableRow(
                      month: month.label,
                      income: _money(month.income),
                      expenses: _money(month.expenses),
                      savings: _money(month.savings),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _monthTableRow({
    required String month,
    required String income,
    required String expenses,
    required String savings,
    bool heading = false,
  }) {
    final style = TextStyle(
      color: heading ? _muted : _text,
      fontSize: heading ? 10 : 11,
      fontWeight: heading ? FontWeight.w700 : FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 94,
            child: Text(month, style: style, overflow: TextOverflow.ellipsis),
          ),
          Expanded(
            child: Text(
              income,
              textAlign: TextAlign.right,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              expenses,
              textAlign: TextAlign.right,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              savings,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: heading
                    ? _muted
                    : savings.startsWith('-')
                    ? _expenseColor
                    : _green,
                fontSize: heading ? 10 : 11,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  List<_MonthStats> _monthSummaries(List<Map<String, dynamic>> transactions) {
    final grouped = <String, _MonthStats>{};
    for (final transaction in transactions) {
      final date = _transactionDate(transaction);
      if (date == null) continue;
      final key = '${date.year}-${date.month}';
      final stats = grouped.putIfAbsent(
        key,
        () => _MonthStats(year: date.year, month: date.month),
      );
      final type = (transaction['type'] ?? '').toString().toLowerCase();
      final amount = _transactionAmount(transaction['amount']);
      stats.transactionCount++;
      if (type == 'income') {
        stats.income += amount;
      } else if (type == 'expense') {
        stats.expenses += amount;
      }
    }

    if (_period == _AnalyticsPeriod.month) {
      final key = '$_selectedYear-$_selectedMonth';
      return [
        grouped[key] ?? _MonthStats(year: _selectedYear, month: _selectedMonth),
      ];
    }
    if (_period == _AnalyticsPeriod.year) {
      return List.generate(12, (index) {
        final month = index + 1;
        final key = '$_selectedYear-$month';
        return grouped[key] ?? _MonthStats(year: _selectedYear, month: month);
      });
    }
    final result = grouped.values.toList()
      ..sort((a, b) {
        final yearComparison = a.year.compareTo(b.year);
        return yearComparison == 0
            ? a.month.compareTo(b.month)
            : yearComparison;
      });
    return result;
  }

  List<_CategoryStats> _categorySummaries(
    List<Map<String, dynamic>> transactions,
    double totalExpenses,
  ) {
    final amounts = <String, double>{};
    for (final transaction in transactions) {
      if ((transaction['type'] ?? '').toString().toLowerCase() != 'expense') {
        continue;
      }
      final rawCategory = (transaction['category'] ?? '').toString().trim();
      final category = rawCategory.isEmpty ? 'Other' : rawCategory;
      amounts[category] =
          (amounts[category] ?? 0) + _transactionAmount(transaction['amount']);
    }

    final categories =
        amounts.entries
            .map(
              (entry) => _CategoryStats(
                name: entry.key,
                amount: entry.value,
                percentage: totalExpenses <= 0
                    ? 0
                    : entry.value / totalExpenses * 100,
              ),
            )
            .toList()
          ..sort((a, b) => b.amount.compareTo(a.amount));
    return categories;
  }

  double _sumType(List<Map<String, dynamic>> transactions, String type) {
    return transactions
        .where(
          (transaction) =>
              (transaction['type'] ?? '').toString().toLowerCase() == type,
        )
        .fold<double>(
          0,
          (sum, transaction) => sum + _transactionAmount(transaction['amount']),
        );
  }

  Widget _sectionTitle(String title, {String? subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _text,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(color: _muted, fontSize: 11)),
        ],
      ],
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080E1B31),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  static String _money(double value) => value < 0
      ? '-₹${value.abs().toStringAsFixed(2)}'
      : '₹${value.toStringAsFixed(2)}';
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 28, color: const Color(0xFF9AA5B5)),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            color: _muted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _MonthStats {
  _MonthStats({required this.year, required this.month});

  final int year;
  final int month;
  double income = 0;
  double expenses = 0;
  int transactionCount = 0;
  double get savings => income - expenses;
  String get label => '${_monthName(month)} $year';
  String get chartLabel => _monthName(month).substring(0, 3);
  String get chartLabelWithYear => "$chartLabel '${year % 100}";

  static String _monthName(int month) => const [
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
}

class _CategoryStats {
  const _CategoryStats({
    required this.name,
    required this.amount,
    required this.percentage,
  });

  final String name;
  final double amount;
  final double percentage;
}

class _MonthlyComparisonPainter extends CustomPainter {
  _MonthlyComparisonPainter(this.months);

  final List<_MonthStats> months;

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;

    final showYears = months.map((month) => month.year).toSet().length > 1;
    const top = 12.0;
    const labelHeight = 24.0;
    final bottom = size.height - labelHeight;
    final plotHeight = bottom - top;
    final maxValue = months.fold<double>(
      0,
      (maximum, month) => max(maximum, max(month.income, month.expenses)),
    );
    final gridPaint = Paint()
      ..color = const Color(0xFFE9EDF3)
      ..strokeWidth = 1;
    for (var index = 0; index <= 3; index++) {
      final y = top + plotHeight * index / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final bucketWidth = size.width / months.length;
    final barWidth = min(14.0, bucketWidth * 0.23);
    final incomePaint = Paint()..color = _green;
    final expensePaint = Paint()..color = _expenseColor;

    for (var index = 0; index < months.length; index++) {
      final month = months[index];
      final center = bucketWidth * (index + 0.5);
      if (maxValue > 0) {
        final incomeHeight = month.income / maxValue * (plotHeight - 4);
        final expenseHeight = month.expenses / maxValue * (plotHeight - 4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              center - barWidth - 2,
              bottom - incomeHeight,
              barWidth,
              incomeHeight,
            ),
            const Radius.circular(4),
          ),
          incomePaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              center + 2,
              bottom - expenseHeight,
              barWidth,
              expenseHeight,
            ),
            const Radius.circular(4),
          ),
          expensePaint,
        );
      }
      _paintLabel(
        canvas,
        showYears ? month.chartLabelWithYear : month.chartLabel,
        Offset(center, bottom + 7),
        const TextStyle(color: _muted, fontSize: 9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyComparisonPainter oldDelegate) => true;
}

class _MonthlySavingsPainter extends CustomPainter {
  _MonthlySavingsPainter(this.months);

  final List<_MonthStats> months;

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty) return;

    final showYears = months.map((month) => month.year).toSet().length > 1;
    const top = 10.0;
    const labelHeight = 24.0;
    final bottom = size.height - labelHeight;
    final plotHeight = bottom - top;
    final baseline = top + plotHeight / 2;
    final maxAbsolute = months.fold<double>(
      0,
      (maximum, month) => max(maximum, month.savings.abs()),
    );
    final gridPaint = Paint()
      ..color = const Color(0xFFE9EDF3)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, baseline),
      Offset(size.width, baseline),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, top),
      Offset(size.width, top),
      gridPaint..color = const Color(0xFFF2F4F7),
    );
    canvas.drawLine(Offset(0, bottom), Offset(size.width, bottom), gridPaint);

    final bucketWidth = size.width / months.length;
    final barWidth = min(22.0, bucketWidth * 0.42);
    for (var index = 0; index < months.length; index++) {
      final month = months[index];
      final value = month.savings;
      final height = maxAbsolute <= 0
          ? 0.0
          : value.abs() / maxAbsolute * (plotHeight / 2 - 4);
      final center = bucketWidth * (index + 0.5);
      if (height > 0) {
        final positive = value >= 0;
        final paint = Paint()..color = positive ? _green : _expenseColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              center - barWidth / 2,
              positive ? baseline - height : baseline,
              barWidth,
              height,
            ),
            const Radius.circular(4),
          ),
          paint,
        );
      }
      _paintLabel(
        canvas,
        showYears ? month.chartLabelWithYear : month.chartLabel,
        Offset(center, bottom + 7),
        const TextStyle(color: _muted, fontSize: 9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlySavingsPainter oldDelegate) => true;
}

class _CategoryDonutPainter extends CustomPainter {
  _CategoryDonutPainter(this.categories);

  final List<_CategoryStats> categories;

  @override
  void paint(Canvas canvas, Size size) {
    final total = categories.fold<double>(
      0,
      (sum, category) => sum + category.amount,
    );
    if (total <= 0) return;

    final center = size.center(Offset.zero);
    final radius = min(size.width, size.height) / 2 - 12;
    var start = -pi / 2;
    for (var index = 0; index < categories.length; index++) {
      final category = categories[index];
      final sweep = category.amount / total * 2 * pi;
      final paint = Paint()
        ..color = _categoryColors[index % _categoryColors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 22;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        false,
        paint,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _CategoryDonutPainter oldDelegate) => true;
}

void _paintLabel(Canvas canvas, String text, Offset center, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, Offset(center.dx - painter.width / 2, center.dy));
}
