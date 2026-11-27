import 'package:flutter/material.dart';

import '../services/api_service.dart';

const _navy = Color(0xFF14213D);
const _green = Color(0xFF19A77A);
const _muted = Color(0xFF78849A);
const _surface = Color(0xFFFFFFFF);
const _border = Color(0xFFE9EDF3);
const _expenseCategories = [
  'Bills',
  'Education',
  'Entertainment',
  'Food',
  'Healthcare',
  'Housing',
  'Other',
  'Shopping',
  'Transport',
  'Uncategorized',
];

class BudgetManagementScreen extends StatefulWidget {
  const BudgetManagementScreen({super.key, this.api, this.onSessionExpired});

  final ApiService? api;
  final VoidCallback? onSessionExpired;

  @override
  State<BudgetManagementScreen> createState() => _BudgetManagementScreenState();
}

class _BudgetManagementScreenState extends State<BudgetManagementScreen> {
  late final ApiService _api = widget.api ?? ApiService();
  final _now = DateTime.now();
  late int _year = _now.year;
  late int _month = _now.month;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  List<Map<String, dynamic>> _budgets = [];
  List<Map<String, dynamic>> _warnings = [];

  @override
  void initState() {
    super.initState();
    _loadBudgets();
  }

  Future<void> _loadBudgets() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _api.fetchBudgets(year: _year, month: _month);
      if (!mounted) return;
      setState(() {
        final budgets = _mapList(result['budgets']);
        final availableCategories = budgets
            .map((budget) => '${budget['category']}'.toLowerCase())
            .toSet();
        final missingCategories =
            _expenseCategories
                .where(
                  (category) =>
                      !availableCategories.contains(category.toLowerCase()),
                )
                .toList()
              ..sort();
        _budgets = [
          ...budgets,
          for (final category in missingCategories)
            {
              'category': category,
              'budget_amount': null,
              'actual_spending': '0.00',
              'remaining': null,
              'utilization_percent': null,
              'status': 'unbudgeted',
            },
        ];
        _warnings = _mapList(result['warnings']);
      });
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createBudget({String? category}) async {
    final formKey = GlobalKey<FormState>();
    var categoryValue = category ?? '';
    var amountValue = '';
    final create = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create monthly budget'),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: category,
                  maxLength: 100,
                  autofocus: true,
                  readOnly: category != null,
                  decoration: const InputDecoration(labelText: 'Category'),
                  onChanged: (value) => categoryValue = value,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a category.'
                      : null,
                ),
                TextFormField(
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Monthly limit',
                    prefixText: '₹ ',
                  ),
                  onChanged: (value) => amountValue = value,
                  validator: _validateAmount,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Period: ${_monthName(_month)} $_year',
                    style: const TextStyle(color: _muted),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Creating this budget approves the monthly limit.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Create budget'),
          ),
        ],
      ),
    );

    if (create != true || !mounted) {
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _api.createBudget(
        year: _year,
        month: _month,
        category: categoryValue.trim(),
        amount: amountValue.trim(),
      );
      await _loadBudgets();
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editBudget(Map<String, dynamic> budget) async {
    var amountValue = _displayAmount(budget['budget_amount']);
    final formKey = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Update ${budget['category']} budget?'),
        content: Form(
          key: formKey,
          child: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: amountValue,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'New monthly limit',
                    prefixText: '₹ ',
                  ),
                  onChanged: (value) => amountValue = value,
                  validator: _validateAmount,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your existing approved budget changes only after you confirm.',
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep current budget'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Confirm update'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _api.updateBudget(
        budgetId: '${budget['budget_id']}',
        amount: amountValue.trim(),
        confirmChange: true,
      );
      await _loadBudgets();
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      setState(() => _error = _errorText(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return RefreshIndicator(
      onRefresh: _loadBudgets,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(width < 600 ? 16 : 28),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly budgets',
                      style: TextStyle(
                        color: _navy,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Track approved limits against your actual spending.',
                      style: TextStyle(color: _muted),
                    ),
                  ],
                ),
              ),
              if (width >= 520)
                FilledButton.icon(
                  onPressed: _loading || _saving ? null : _createBudget,
                  icon: const Icon(Icons.add),
                  label: const Text('Add budget'),
                  style: FilledButton.styleFrom(backgroundColor: _green),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _periodPicker(),
              if (width < 520)
                FilledButton.icon(
                  onPressed: _loading || _saving ? null : _createBudget,
                  icon: const Icon(Icons.add),
                  label: const Text('Add budget'),
                  style: FilledButton.styleFrom(backgroundColor: _green),
                ),
              if (_saving)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            _ErrorPanel(message: _error!, onRetry: _loadBudgets),
          ],
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_warnings.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'Budget warnings',
                style: TextStyle(
                  color: _navy,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              ..._warnings.map(_warningCard),
            ],
            const SizedBox(height: 18),
            if (_budgets.isEmpty)
              _EmptyPanel(
                icon: Icons.account_balance_wallet_outlined,
                title: 'No budget or spending data for this month',
                description:
                    'Create a category budget to start tracking your monthly limit.',
              )
            else
              ..._budgets.map(_budgetCard),
          ],
        ],
      ),
    );
  }

  Widget _periodPicker() {
    final years = [
      for (var year = _now.year - 5; year <= _now.year + 2; year++) year,
    ];
    return Wrap(
      spacing: 8,
      children: [
        SizedBox(
          width: 150,
          child: DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _month,
            decoration: const InputDecoration(
              labelText: 'Month',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            items: [
              for (var month = 1; month <= 12; month++)
                DropdownMenuItem(
                  value: month,
                  child: Text(
                    _monthName(month),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _loading
                ? null
                : (month) {
                    if (month == null) return;
                    setState(() => _month = month);
                    _loadBudgets();
                  },
          ),
        ),
        SizedBox(
          width: 110,
          child: DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _year,
            decoration: const InputDecoration(
              labelText: 'Year',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            items: [
              for (final year in years)
                DropdownMenuItem(value: year, child: Text('$year')),
            ],
            onChanged: _loading
                ? null
                : (year) {
                    if (year == null) return;
                    setState(() => _year = year);
                    _loadBudgets();
                  },
          ),
        ),
      ],
    );
  }

  Widget _warningCard(Map<String, dynamic> warning) {
    final exceeded = warning['status'] == 'exceeded';
    final color = exceeded ? const Color(0xFFC53D4B) : const Color(0xFFB97412);
    return Card(
      color: exceeded ? const Color(0xFFFFF1F1) : const Color(0xFFFFF8E8),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          exceeded ? Icons.error_outline_rounded : Icons.warning_amber_rounded,
          color: color,
        ),
        title: Text(
          '${warning['category'] ?? 'Category'} · ${warning['status'] ?? 'warning'}',
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
        subtitle: Text('${warning['message'] ?? 'Spending limit warning.'}'),
      ),
    );
  }

  Widget _budgetCard(Map<String, dynamic> budget) {
    final status = '${budget['status'] ?? 'unbudgeted'}';
    final exceeded = status == 'exceeded';
    final approaching = status == 'approaching' || status == 'at_limit';
    final color = exceeded
        ? const Color(0xFFC53D4B)
        : approaching
        ? const Color(0xFFB97412)
        : _green;
    final utilization = _number(budget['utilization_percent']);
    return Card(
      color: _surface,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${budget['category'] ?? 'Uncategorized'}',
                    style: const TextStyle(
                      color: _navy,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _saving
                      ? null
                      : budget['budget_amount'] == null
                      ? () => _createBudget(
                          category: '${budget['category'] ?? 'Other'}',
                        )
                      : () => _editBudget(budget),
                  icon: Icon(
                    budget['budget_amount'] == null
                        ? Icons.add
                        : Icons.edit_outlined,
                    size: 17,
                  ),
                  label: Text(
                    budget['budget_amount'] == null
                        ? 'Create budget'
                        : 'Update',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                _Metric(
                  label: 'Budget',
                  value: budget['budget_amount'] == null
                      ? 'Not set'
                      : _money(budget['budget_amount']),
                ),
                _Metric(
                  label: 'Spent',
                  value: _money(budget['actual_spending']),
                ),
                _Metric(
                  label: 'Remaining',
                  value: budget['remaining'] == null
                      ? '—'
                      : _money(budget['remaining']),
                ),
                _Metric(
                  label: 'Utilization',
                  value: utilization == null
                      ? '—'
                      : '${utilization.toStringAsFixed(2)}%',
                ),
              ],
            ),
            if (utilization != null) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: (utilization / 100).clamp(0, 1),
                  minHeight: 8,
                  color: color,
                  backgroundColor: const Color(0xFFE9EDF3),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              status.replaceAll('_', ' '),
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AssistantChatScreen extends StatefulWidget {
  const AssistantChatScreen({super.key, this.api, this.onSessionExpired});

  final ApiService? api;
  final VoidCallback? onSessionExpired;

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  late final ApiService _api = widget.api ?? ApiService();
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatEntry> _messages = [
    const _ChatEntry(
      isUser: false,
      text:
          'Ask about your spending, budgets, savings, or alerts. I’ll answer using your recorded financial data.',
    ),
  ];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final question = _controller.text.trim();
    if (question.isEmpty || _busy) return;
    _controller.clear();
    setState(() {
      _error = null;
      _busy = true;
      _messages.add(_ChatEntry(isUser: true, text: question));
    });
    try {
      final result = await _api.askAssistant(question);
      final response = result['response'];
      final text = response is String && response.trim().isNotEmpty
          ? response.trim()
          : 'The assistant returned an empty response.';
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatEntry(isUser: false, text: text, result: result));
      });
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      final message = _errorText(error);
      setState(() {
        _error = message;
        _messages.add(
          _ChatEntry(
            isUser: false,
            text: 'I could not get a response. $message',
            failed: true,
          ),
        );
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToLatest();
      }
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Column(
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: _ErrorPanel(message: _error!, onRetry: null),
          ),
        Expanded(
          child: ListView.builder(
            controller: _scrollController,
            reverse: true,
            padding: EdgeInsets.symmetric(
              horizontal: width < 600 ? 14 : 32,
              vertical: 18,
            ),
            itemCount: _messages.length + (_busy ? 1 : 0),
            itemBuilder: (context, index) {
              if (_busy && index == 0) {
                return const _TypingIndicator();
              }
              final messageIndex =
                  _messages.length - 1 - index + (_busy ? 1 : 0);
              if (messageIndex < 0 || messageIndex >= _messages.length) {
                return const SizedBox.shrink();
              }
              return _messageBubble(_messages[messageIndex], width);
            },
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: _border)),
          ),
          padding: EdgeInsets.fromLTRB(
            width < 600 ? 12 : 28,
            12,
            width < 600 ? 12 : 28,
            16,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 1000,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'Ask about your finances…',
                    counterText: '',
                    filled: true,
                    fillColor: const Color(0xFFF5F7FB),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                onPressed: _busy ? null : _send,
                tooltip: 'Send message',
                style: IconButton.styleFrom(
                  backgroundColor: _green,
                  foregroundColor: Colors.white,
                  fixedSize: const Size(50, 50),
                ),
                icon: const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _messageBubble(_ChatEntry entry, double screenWidth) {
    final alignment = entry.isUser
        ? Alignment.centerRight
        : Alignment.centerLeft;
    final background = entry.isUser ? _navy : Colors.white;
    final foreground = entry.isUser
        ? Colors.white
        : entry.failed
        ? const Color(0xFFB3261E)
        : _navy;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: screenWidth < 600 ? screenWidth * 0.9 : 760,
        ),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(16),
            border: entry.isUser ? null : Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.text,
                style: TextStyle(color: foreground, height: 1.45),
              ),
              if (!entry.isUser && entry.result != null)
                _StructuredResult(result: entry.result!),
            ],
          ),
        ),
      ),
    );
  }
}

class SavingsAndAlertsScreen extends StatefulWidget {
  const SavingsAndAlertsScreen({super.key, this.api, this.onSessionExpired});

  final ApiService? api;
  final VoidCallback? onSessionExpired;

  @override
  State<SavingsAndAlertsScreen> createState() => _SavingsAndAlertsScreenState();
}

class _SavingsAndAlertsScreenState extends State<SavingsAndAlertsScreen>
    with SingleTickerProviderStateMixin {
  late final ApiService _api = widget.api ?? ApiService();
  late final TabController _tabs = TabController(length: 2, vsync: this);
  Map<String, dynamic>? _savings;
  Map<String, dynamic>? _alertResults;
  bool _savingsLoading = true;
  bool _alertsLoading = true;
  String? _savingsError;
  String? _alertsError;

  @override
  void initState() {
    super.initState();
    _loadSavings();
    _loadAlerts();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _loadSavings() async {
    setState(() {
      _savingsLoading = true;
      _savingsError = null;
    });
    try {
      final result = await _api.askAssistant('How can I reduce my expenses?');
      if (mounted) setState(() => _savings = result);
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      setState(() => _savingsError = _errorText(error));
    } finally {
      if (mounted) setState(() => _savingsLoading = false);
    }
  }

  Future<void> _loadAlerts() async {
    setState(() {
      _alertsLoading = true;
      _alertsError = null;
    });
    try {
      final result = await _api.askAssistant(
        'Show unusual expense and budget alerts.',
      );
      if (mounted) setState(() => _alertResults = result);
    } catch (error) {
      if (!mounted) return;
      if (_isSessionExpired(error)) widget.onSessionExpired?.call();
      setState(() => _alertsError = _errorText(error));
    } finally {
      if (mounted) setState(() => _alertsLoading = false);
    }
  }

  Future<void> _refresh() async {
    await Future.wait([_loadSavings(), _loadAlerts()]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: Colors.white,
          child: TabBar(
            controller: _tabs,
            labelColor: _green,
            unselectedLabelColor: _muted,
            indicatorColor: _green,
            tabs: const [
              Tab(icon: Icon(Icons.savings_outlined), text: 'Savings'),
              Tab(
                icon: Icon(Icons.notifications_active_outlined),
                text: 'Alerts',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [_savingsTab(), _alertsTab()],
          ),
        ),
      ],
    );
  }

  Widget _savingsTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Savings recommendations',
          style: TextStyle(
            color: _navy,
            fontSize: 23,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Based on the financial data returned for your account.',
          style: TextStyle(color: _muted),
        ),
        if (_savingsError != null) ...[
          const SizedBox(height: 16),
          _ErrorPanel(message: _savingsError!, onRetry: _loadSavings),
        ],
        if (_savingsLoading)
          const Padding(
            padding: EdgeInsets.all(42),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          _savingsContent(_savings ?? const {}),
      ],
    ),
  );

  Widget _savingsContent(Map<String, dynamic> result) {
    final analysis = _mapOrEmpty(result['analysis']);
    final savings = _mapOrEmpty(result['savings']);
    if (analysis.isEmpty || savings.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 28),
        child: _EmptyPanel(
          icon: Icons.savings_outlined,
          title: 'Savings analysis unavailable',
          description:
              'The assistant did not return savings data for this request.',
        ),
      );
    }
    if ((analysis['transaction_count'] as num? ?? 0) == 0) {
      return const Padding(
        padding: EdgeInsets.only(top: 28),
        child: _EmptyPanel(
          icon: Icons.receipt_long_outlined,
          title: 'No recorded transactions yet',
          description:
              'Add transactions to receive savings recommendations based on your activity.',
        ),
      );
    }

    final recommendations = _mapList(savings['recommendations']);
    return Column(
      children: [
        const SizedBox(height: 18),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _SummaryTile(
              label: 'Monthly savings',
              value: _money(savings['monthly_savings']),
              icon: Icons.savings_outlined,
            ),
            _SummaryTile(
              label: 'Savings rate',
              value: savings['savings_rate'] == null
                  ? 'Unavailable'
                  : '${_number(savings['savings_rate'])?.toStringAsFixed(2) ?? '0.00'}%',
              icon: Icons.percent_rounded,
            ),
            _SummaryTile(
              label: 'Monthly expenses',
              value: _money(savings['monthly_expenses']),
              icon: Icons.payments_outlined,
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (recommendations.isEmpty)
          const _EmptyPanel(
            icon: Icons.lightbulb_outline_rounded,
            title: 'No category recommendations',
            description:
                'There is not enough categorized spending data to suggest areas to review.',
          )
        else ...[
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Categories to review',
              style: TextStyle(
                color: _navy,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          ...recommendations.map(
            (recommendation) => Card(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: _border),
                borderRadius: BorderRadius.circular(13),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE7F7F1),
                  child: Icon(Icons.lightbulb_outline, color: _green),
                ),
                title: Text(
                  '${recommendation['category'] ?? 'Category'}',
                  style: const TextStyle(
                    color: _navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  '${recommendation['recommendation'] ?? 'Review spending in this category.'}\n'
                  '${recommendation['reason'] ?? ''}',
                ),
                isThreeLine: true,
              ),
            ),
          ),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Suggestions are informational and do not guarantee savings.',
            style: TextStyle(color: _muted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _alertsTab() => RefreshIndicator(
    onRefresh: _loadAlerts,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Financial alerts',
          style: TextStyle(
            color: _navy,
            fontSize: 23,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Unusual transactions and category budget warnings.',
          style: TextStyle(color: _muted),
        ),
        if (_alertsError != null) ...[
          const SizedBox(height: 16),
          _ErrorPanel(message: _alertsError!, onRetry: _loadAlerts),
        ],
        if (_alertsLoading)
          const Padding(
            padding: EdgeInsets.all(42),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          _alertsContent(_alertResults ?? const {}),
      ],
    ),
  );

  Widget _alertsContent(Map<String, dynamic> result) {
    final analysis = _mapOrEmpty(result['analysis']);
    final budget = _mapOrEmpty(result['budget']);
    final monitoring = _mapOrEmpty(result['monitoring']);
    if (analysis.isEmpty || monitoring.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 28),
        child: _EmptyPanel(
          icon: Icons.notifications_none_rounded,
          title: 'Alerts unavailable',
          description:
              'The assistant did not return alert data for this request.',
        ),
      );
    }
    if ((analysis['transaction_count'] as num? ?? 0) == 0) {
      return const Padding(
        padding: EdgeInsets.only(top: 28),
        child: _EmptyPanel(
          icon: Icons.receipt_long_outlined,
          title: 'No transactions to monitor',
          description:
              'Alerts will appear when there is transaction history to review.',
        ),
      );
    }

    final entries = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final alert in _mapList(monitoring['alerts'])) {
      final key = _alertKey(alert);
      if (seen.add(key)) entries.add(alert);
    }
    for (final warning in _mapList(budget['warnings'])) {
      final alert = {
        'type': 'budget_limit',
        'status': warning['status'],
        'category': warning['category'],
        'reason': warning['message'],
        'actual_spending': warning['actual_spending'],
        'budget_amount': warning['budget_amount'],
        'utilization_percent': warning['utilization_percent'],
      };
      final key = _alertKey(alert);
      if (seen.add(key)) entries.add(alert);
    }

    if (entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 28),
        child: _EmptyPanel(
          icon: Icons.verified_outlined,
          title: 'No financial alerts',
          description:
              'No unusual expenses, repeated spending patterns, or budget warnings were returned.',
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(children: entries.map(_alertCard).toList()),
    );
  }

  Widget _alertCard(Map<String, dynamic> alert) {
    final status = '${alert['status'] ?? alert['severity'] ?? ''}';
    final type = '${alert['type'] ?? ''}';
    final isCritical = status == 'exceeded' || alert['severity'] == 'critical';
    final color = isCritical
        ? const Color(0xFFC53D4B)
        : status == 'approaching' || status == 'at_limit'
        ? const Color(0xFFB97412)
        : const Color(0xFF5579E8);
    final title = type == 'budget_limit'
        ? '${alert['category'] ?? 'Category'} budget $status'
        : type == 'unusual_expense'
        ? 'Unusual expense · ${alert['category'] ?? 'Transaction'}'
        : type == 'repeated_spending'
        ? 'Repeated spending'
        : type == 'repeated_category_spending'
        ? 'Frequent category spending · ${alert['category'] ?? ''}'
        : 'Financial alert';
    final amountText = alert['amount'] != null
        ? _money(alert['amount'])
        : alert['actual_spending'] != null
        ? '${_money(alert['actual_spending'])} spent of ${_money(alert['budget_amount'])}'
        : null;
    final details = <String>['${alert['reason'] ?? ''}'];
    if (amountText != null) details.add(amountText);
    final utilization = _number(alert['utilization_percent']);
    if (utilization != null) {
      details.add('Utilization: ${utilization.toStringAsFixed(2)}%');
    }
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        side: BorderSide(color: color.withValues(alpha: 0.25)),
        borderRadius: BorderRadius.circular(13),
      ),
      child: ListTile(
        leading: Icon(
          isCritical
              ? Icons.error_outline_rounded
              : Icons.warning_amber_rounded,
          color: color,
        ),
        title: Text(
          title,
          style: TextStyle(color: color, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(details.join('\n')),
        isThreeLine: true,
      ),
    );
  }
}

class _StructuredResult extends StatelessWidget {
  const _StructuredResult({required this.result});

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final analysis = _mapOrEmpty(result['analysis']);
    final budget = _mapOrEmpty(result['budget']);
    final savings = _mapOrEmpty(result['savings']);
    final monitoring = _mapOrEmpty(result['monitoring']);
    if (analysis.isEmpty &&
        budget.isEmpty &&
        savings.isEmpty &&
        monitoring.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (analysis.isNotEmpty) _analysisCard(analysis),
          if (savings.isNotEmpty) _savingsCard(savings),
          if (budget.isNotEmpty) _budgetCard(budget),
          if (monitoring.isNotEmpty) _alertsCard(monitoring),
          if (result['agent_errors'] is List &&
              (result['agent_errors'] as List).isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Some analysis is temporarily unavailable.',
                style: TextStyle(color: Color(0xFFB97412), fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _analysisCard(Map<String, dynamic> analysis) {
    final categories = _mapOrEmpty(analysis['category_breakdown']);
    return _resultSection('Spending analysis', [
      _resultRow('Income', _money(analysis['income_total'])),
      _resultRow('Expenses', _money(analysis['expense_total'])),
      _resultRow('Net balance', _money(analysis['net_balance'])),
      _resultRow(
        'Savings rate',
        '${_number(analysis['savings_rate'])?.toStringAsFixed(2) ?? '0.00'}%',
      ),
      if (analysis['highest_spending_category'] is String)
        _resultRow(
          'Highest category',
          '${analysis['highest_spending_category']} · '
              '${_money(categories[analysis['highest_spending_category']])}',
        ),
      _resultRow('Current month savings', _money(analysis['monthly_savings'])),
    ]);
  }

  Widget _savingsCard(Map<String, dynamic> savings) {
    final recommendations = _mapList(savings['recommendations']);
    return _resultSection('Savings', [
      _resultRow('Monthly savings', _money(savings['monthly_savings'])),
      _resultRow(
        'Savings rate',
        savings['savings_rate'] == null
            ? 'Unavailable'
            : '${_number(savings['savings_rate'])?.toStringAsFixed(2)}%',
      ),
      for (final recommendation in recommendations.take(3))
        _resultRow(
          '${recommendation['category'] ?? 'Category'}',
          '${recommendation['recommendation'] ?? ''}',
        ),
    ]);
  }

  Widget _budgetCard(Map<String, dynamic> budget) {
    final warnings = _mapList(budget['warnings']);
    final recommendations = _mapList(budget['recommendations']);
    return _resultSection('Budget', [
      if (warnings.isEmpty) const Text('No budget warnings returned.'),
      for (final warning in warnings.take(4))
        _resultRow(
          '${warning['category'] ?? 'Category'} · ${warning['status'] ?? ''}',
          '${warning['message'] ?? ''}',
        ),
      for (final recommendation in recommendations.take(3))
        _resultRow(
          '${recommendation['category'] ?? 'Category'} suggestion',
          _money(recommendation['suggested_monthly_limit']),
        ),
    ]);
  }

  Widget _alertsCard(Map<String, dynamic> monitoring) {
    final alerts = _mapList(monitoring['alerts']);
    return _resultSection('Alerts', [
      if (alerts.isEmpty) const Text('No alerts returned.'),
      for (final alert in alerts.take(4))
        _resultRow(
          '${alert['category'] ?? alert['type'] ?? 'Alert'}',
          '${alert['reason'] ?? ''}',
        ),
    ]);
  }
}

class _ChatEntry {
  const _ChatEntry({
    required this.isUser,
    required this.text,
    this.result,
    this.failed = false,
  });

  final bool isUser;
  final String text;
  final Map<String, dynamic>? result;
  final bool failed;
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 10),
          Text('Analyzing your data…', style: TextStyle(color: _muted)),
        ],
      ),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 130,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(
            color: _navy,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 210,
    child: Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _border),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: _green),
            const SizedBox(height: 12),
            Text(label, style: const TextStyle(color: _muted)),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                color: _navy,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(26),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: _border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      children: [
        Icon(icon, size: 34, color: _green),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _navy, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          description,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _muted),
        ),
      ],
    ),
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFFFFF1F1),
    elevation: 0,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFC53D4B)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFF9F2D37)),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

Widget _resultSection(String title, List<Widget> children) => Container(
  width: double.infinity,
  margin: const EdgeInsets.only(top: 8),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: const Color(0xFFF7F9FC),
    borderRadius: BorderRadius.circular(12),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(color: _navy, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      ...children,
    ],
  ),
);

Widget _resultRow(String label, String value) => Padding(
  padding: const EdgeInsets.only(bottom: 5),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 138,
        child: Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
      ),
      Expanded(
        child: Text(value, style: const TextStyle(color: _navy, fontSize: 12)),
      ),
    ],
  ),
);

List<Map<String, dynamic>> _mapList(dynamic value) {
  if (value is! List) return [];
  return value.whereType<Map>().map((item) {
    return item.map((key, value) => MapEntry('$key', value));
  }).toList();
}

Map<String, dynamic> _mapOrEmpty(dynamic value) {
  if (value is! Map) return {};
  return value.map((key, value) => MapEntry('$key', value));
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

String _money(dynamic value) {
  final amount = _number(value);
  return amount == null ? '—' : '₹${amount.toStringAsFixed(2)}';
}

String _displayAmount(dynamic value) {
  final amount = _number(value);
  return amount == null ? '' : amount.toStringAsFixed(2);
}

double? _number(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

String? _validateAmount(String? value) {
  final amount = double.tryParse(value?.trim() ?? '');
  if (amount == null || !amount.isFinite || amount <= 0) {
    return 'Enter an amount greater than zero.';
  }
  if (value!.trim().contains('.') && value.trim().split('.').last.length > 2) {
    return 'Use no more than two decimal places.';
  }
  return null;
}

String _errorText(Object error) => error
    .toString()
    .replaceFirst('Exception: ', '')
    .replaceFirst('FormatException: ', '');

bool _isSessionExpired(Object error) =>
    error.toString().toLowerCase().contains('session expired');

String _alertKey(Map<String, dynamic> alert) => [
  alert['type'] ?? 'alert',
  '${alert['category'] ?? ''}'.toLowerCase(),
  '${alert['status'] ?? ''}'.toLowerCase(),
  '${alert['description'] ?? ''}'.toLowerCase(),
].join('|');
