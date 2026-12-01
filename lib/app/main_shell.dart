import 'package:arqamy/app/widgets/arqamy_bottom_bar.dart';
import 'package:arqamy/features/customerscreen/ui/pages/customer_screen.dart';
import 'package:arqamy/features/expensesscreen/ui/pages/expenses_screen.dart';
import 'package:arqamy/features/inventoryscreen/ui/pages/inventory_screen.dart';
import 'package:arqamy/features/orderscreen/ui/pages/order_screen.dart';
import 'package:arqamy/features/reportsscreen/ui/pages/reports_screen.dart';
import 'package:material_ui/material_ui.dart';

/// Root application shell hosting the 5 primary tabs and [ArqamyBottomBar].
class MainShell extends StatefulWidget {
  const MainShell({super.key, this.initialTab = MainNavTab.invoices});

  final MainNavTab initialTab;

  /// Allows descendant widgets (such as the drawer) to switch tabs when inside
  /// [MainShell], returning `true` if handled.
  static bool selectTab(BuildContext context, MainNavTab tab) {
    final state = context.findAncestorStateOfType<_MainShellState>();
    if (state == null) return false;
    state._selectTab(tab);
    return true;
  }

  /// Whether [context] is rendered inside the root [MainShell] (i.e. a primary
  /// tab) rather than a pushed route. Used to decide between the drawer button
  /// and a back button.
  static bool isRoot(BuildContext context) =>
      context.findAncestorStateOfType<_MainShellState>() != null;

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late MainNavTab _currentTab;

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab;
  }

  void _selectTab(MainNavTab tab) {
    if (_currentTab == tab) return;
    setState(() => _currentTab = tab);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentTab.index,
        children: const [
          Orderscreen(),
          ExpensesScreen(),
          InventoryScreen(),
          CustomerScreen(),
          ReportsScreen(),
        ],
      ),
      bottomNavigationBar: ArqamyBottomBar(
        currentTab: _currentTab,
        onTabSelected: _selectTab,
      ),
    );
  }
}
