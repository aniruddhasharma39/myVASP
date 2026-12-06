import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/procurement_provider.dart';
import '../../providers/reimbursements_provider.dart';
import '../../widgets/notifications_drawer.dart';
import '../../widgets/vasp_app_bar.dart';
import '../auth/login_screen.dart';
import '../orders/orders_dashboard_screen.dart';
import '../reimbursements/reimbursements_dashboard_screen.dart';
import 'admin_dashboard_tab.dart';
import 'attendance_section_screen.dart';
import 'projects_dashboard_screen.dart';
import 'users_section_screen.dart';

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  // 0: Dashboard, 1: Projects, 2: Orders, 3: Reimbursements, 4: Users, 5: Attendance, 6: Settings
  int _activeSection = 0;

  int get _navIndex => _activeSection < 4 ? _activeSection : 4;

  static const _titles = [
    'Executive Dashboard',
    'Projects Portfolio',
    'Central Orders',
    'Reimbursements',
    'Users & Approvals',
    'Attendance & Reports',
    'Category Settings',
  ];

  void _handleLogout() async {
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  void _openMoreMenu() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('More Admin Sections', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.people_alt_outlined),
              title: const Text('Employees & Approvals'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _activeSection = 4);
              },
            ),
            ListTile(
              leading: const Icon(Icons.fact_check_outlined),
              title: const Text('Attendance, Schedule & Reports'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _activeSection = 5);
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune_outlined),
              title: const Text('Dynamic Order & Expense Categories'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _activeSection = 6);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveView() {
    switch (_activeSection) {
      case 0:
        return const AdminDashboardTab();
      case 1:
        return const ProjectsDashboardScreen();
      case 2:
        return const OrdersDashboardScreen();
      case 3:
        return const ReimbursementsDashboardScreen();
      case 4:
        return const UsersSectionScreen();
      case 5:
        return const AttendanceSectionScreen();
      case 6:
        return const _CategorySettingsView();
      default:
        return const AdminDashboardTab();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: VaspAppBar(
        title: _titles[_activeSection],
        actions: [
          const NotificationBellButton(),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _handleLogout,
          ),
        ],
      ),
      body: _buildActiveView(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _navIndex,
        onDestinationSelected: (idx) {
          if (idx == 4) {
            _openMoreMenu();
          } else {
            setState(() => _activeSection = idx);
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.workspaces_outlined),
            selectedIcon: Icon(Icons.workspaces),
            label: 'Projects',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Orders',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Claims',
          ),
          NavigationDestination(
            icon: Icon(Icons.menu),
            label: 'More',
          ),
        ],
      ),
    );
  }
}

class _CategorySettingsView extends StatefulWidget {
  const _CategorySettingsView();

  @override
  State<_CategorySettingsView> createState() => _CategorySettingsViewState();
}

class _CategorySettingsViewState extends State<_CategorySettingsView> {
  final _orderCatCtrl = TextEditingController();
  final _expCatCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProcurementProvider>().fetchCategories(includeInactive: true);
      context.read<ReimbursementsProvider>().fetchCategories(includeInactive: true);
    });
  }

  @override
  void dispose() {
    _orderCatCtrl.dispose();
    _expCatCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final proc = context.watch<ProcurementProvider>();
    final reimb = context.watch<ReimbursementsProvider>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('Order Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _orderCatCtrl,
                decoration: const InputDecoration(hintText: 'Add order category...', isDense: true, border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                if (_orderCatCtrl.text.trim().isEmpty) return;
                await proc.createCategory(_orderCatCtrl.text.trim());
                _orderCatCtrl.clear();
              },
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: proc.categories.map((c) => Chip(label: Text(c['name'].toString()))).toList(),
        ),
        const Divider(height: 32),
        const Text('Expense Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _expCatCtrl,
                decoration: const InputDecoration(hintText: 'Add expense category...', isDense: true, border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                if (_expCatCtrl.text.trim().isEmpty) return;
                await reimb.createCategory(_expCatCtrl.text.trim());
                _expCatCtrl.clear();
              },
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: reimb.categories.map((c) => Chip(label: Text(c['name'].toString()))).toList(),
        ),
      ],
    );
  }
}
