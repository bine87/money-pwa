import 'package:flutter/material.dart';

import 'data/app_paths.dart';
import 'data/backup_service.dart';
import 'data/google_drive_service.dart';
import 'data/ledger_repository.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final paths = await AppPaths.create();
  runApp(
    MoneyApp(
      paths: paths,
      ledgers: LedgerRepository(paths),
      backup: BackupService(paths),
      drive: GoogleDriveService(),
    ),
  );
}

class MoneyApp extends StatelessWidget {
  const MoneyApp({
    super.key,
    required this.paths,
    required this.ledgers,
    required this.backup,
    required this.drive,
  });

  /// money_data 루트 경로(특정 장부에 묶이지 않은 base).
  final AppPaths paths;
  final LedgerRepository ledgers;
  final BackupService backup;
  final GoogleDriveService drive;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '가계부',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: HomeScreen(
        paths: paths,
        ledgers: ledgers,
        backup: backup,
        drive: drive,
      ),
    );
  }
}
