import 'package:flutter/material.dart';

import 'data/app_paths.dart';
import 'data/category_repository.dart';
import 'data/transaction_repository.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final paths = await AppPaths.create();
  runApp(
    MoneyApp(
      categories: CategoryRepository(paths),
      transactions: TransactionRepository(paths),
    ),
  );
}

class MoneyApp extends StatelessWidget {
  const MoneyApp({
    super.key,
    required this.categories,
    required this.transactions,
  });

  final CategoryRepository categories;
  final TransactionRepository transactions;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '가계부',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: HomeScreen(
        categories: categories,
        transactions: transactions,
      ),
    );
  }
}
