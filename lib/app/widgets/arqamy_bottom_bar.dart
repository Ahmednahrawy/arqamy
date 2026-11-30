import 'package:arqamy/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// Top-level destinations for the main bottom navigation bar.
enum MainNavTab {
  invoices,
  expenses,
  inventory,
  customers,
  reports,
}

/// Bottom navigation bar matching the Arqamy 5-tab layout.
class ArqamyBottomBar extends StatelessWidget {
  const ArqamyBottomBar({
    super.key,
    required this.currentTab,
    required this.onTabSelected,
  });

  final MainNavTab currentTab;
  final ValueChanged<MainNavTab> onTabSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final strings = S.of(context);

    final activeColor = currentTab == MainNavTab.expenses
        ? (isDark ? const Color(0xFFFF6B8B) : const Color(0xFFD91E48))
        : (isDark ? colors.primary : const Color(0xFF0F3557));
    final inactiveColor = isDark
        ? colors.onSurfaceVariant
        : const Color(0xFF8A97A8);
    final topBorderColor = colors.outlineVariant.withValues(
      alpha: isDark ? 0.35 : 0.55,
    );

    final items = <_BottomBarItemData>[
      _BottomBarItemData(
        tab: MainNavTab.invoices,
        label: strings.invoices,
        icon: Icons.description_outlined,
        activeIcon: Icons.description,
      ),
      _BottomBarItemData(
        tab: MainNavTab.expenses,
        label: strings.expenses,
        icon: Icons.payments_outlined,
        activeIcon: Icons.payments,
      ),
      _BottomBarItemData(
        tab: MainNavTab.inventory,
        label: strings.inventory,
        icon: Icons.inventory_2_outlined,
        activeIcon: Icons.inventory_2,
      ),
      _BottomBarItemData(
        tab: MainNavTab.customers,
        label: strings.customers,
        icon: Icons.people_outline,
        activeIcon: Icons.people,
      ),
      _BottomBarItemData(
        tab: MainNavTab.reports,
        label: strings.reports,
        icon: Icons.bar_chart_outlined,
        activeIcon: Icons.bar_chart,
      ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: topBorderColor, width: 1)),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 66,
          child: Row(
            children: [
              for (final item in items)
                Expanded(
                  child: _BottomBarButton(
                    item: item,
                    selected: item.tab == currentTab,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    onTap: () => onTabSelected(item.tab),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBarItemData {
  const _BottomBarItemData({
    required this.tab,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final MainNavTab tab;
  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class _BottomBarButton extends StatelessWidget {
  const _BottomBarButton({
    required this.item,
    required this.selected,
    required this.activeColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final _BottomBarItemData item;
  final bool selected;
  final Color activeColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? activeColor : inactiveColor;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkWell(
        key: ValueKey('bottom-nav-${item.tab.name}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? item.activeIcon : item.icon,
                size: 24,
                color: color,
              ),
              const SizedBox(height: 4),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
