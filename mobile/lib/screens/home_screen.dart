import 'package:flutter/material.dart';
import '../services/api_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.onLogout});

  final VoidCallback onLogout;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<dynamic> transactions = [];
  String status = 'Connecting to backend...';

  @override
  void initState() {
    super.initState();
    loadTransactions();
  }

  Future<void> loadTransactions() async {
    try {
      final result = await ApiService.getTransactions();
      if (!mounted) return;
      setState(() {
        transactions = result;
        status = 'Connected';
      });
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().toLowerCase();
      if (message.contains('authentication') ||
          message.contains('credentials')) {
        await ApiService.logout();
        if (mounted) widget.onLogout();
        return;
      }
      setState(() => status = 'Backend unavailable');
    }
  }

  @override
  Widget build(BuildContext context) {
    final expenses = transactions
        .where((t) => t['type'] == 'expense')
        .fold<double>(0, (s, t) => s + (t['amount'] as num).toDouble());
    final income = transactions
        .where((t) => t['type'] == 'income')
        .fold<double>(0, (s, t) => s + (t['amount'] as num).toDouble());
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agentic Finance AI'),
        actions: [
          IconButton(
              onPressed: loadTransactions, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Log out',
            onPressed: () async {
              await ApiService.logout();
              if (mounted) widget.onLogout();
            },
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: loadTransactions,
        child: ListView(padding: const EdgeInsets.all(18), children: [
          Text(status, style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 16),
          Card(
              child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Recorded balance'),
                        const SizedBox(height: 8),
                        Text('₹${(income - expenses).toStringAsFixed(0)}',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 12),
                        Text(
                            'Income  ₹${income.toStringAsFixed(0)}     Expenses  ₹${expenses.toStringAsFixed(0)}'),
                      ]))),
          const SizedBox(height: 18),
          Text('Recent transactions',
              style: Theme.of(context).textTheme.titleLarge),
          for (final item in transactions)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                  child: Icon(item['type'] == 'income'
                      ? Icons.south_west
                      : Icons.north_east)),
              title: Text(item['description'] ?? ''),
              subtitle: Text(
                  '${item['category'] ?? 'Uncategorized'} · ${item['date'] ?? ''}'),
              trailing: Text(
                  '${item['type'] == 'income' ? '+' : '−'}₹${item['amount']}'),
            ),
          const SizedBox(height: 20),
          const Text(
              'Mobile starter: transaction entry, budgets and AI assistant screens will be added in the next development steps.'),
        ]),
      ),
    );
  }
}
