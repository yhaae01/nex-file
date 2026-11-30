import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'features/dashboard/presentation/dashboard_screen.dart';
import 'features/permissions/presentation/storage_permission_gate.dart';

class SuperFileExplorerApp extends StatelessWidget {
  const SuperFileExplorerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nex File',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: const StoragePermissionGate(child: DashboardScreen()),
    );
  }
}
