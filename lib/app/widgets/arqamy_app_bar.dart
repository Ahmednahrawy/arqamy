import 'package:arqamy/app/main_shell.dart';
import 'package:material_ui/material_ui.dart';
/// A shared app-bar widget that matches the navy header style from
/// [ExpensesScreen].  Implements [PreferredSizeWidget] so it can be used
/// directly as the `appBar:` argument of any [Scaffold].
///
/// Layout (RTL / LTR aware via [Directionality]):
///  ┌─────────────────────────────────────────────┐
///  │ [drawer btn]  title / subtitle  [actions…]  │
///  └─────────────────────────────────────────────┘
class ArqamyAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ArqamyAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions,
    this.showDrawerButton = true,
  });

  /// Main header title.
  final String title;

  /// Optional subtitle rendered below [title] in a smaller, dimmed style.
  final String? subtitle;

  /// Custom leading widget. When null, pushed routes get a back button and
  /// root routes get the drawer button when [showDrawerButton] is true.
  final Widget? leading;

  /// Action widgets placed on the trailing side of the header row.
  final List<Widget>? actions;

  /// Whether to show the drawer hamburger button on root routes when
  /// [leading] is null. Defaults to true.
  final bool showDrawerButton;

  static const _navy = Color(0xFF0D2C4D);

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + 16);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    Widget? leadingWidget = leading;
    if (leadingWidget == null) {
      if (!MainShell.isRoot(context)) {
        leadingWidget = const BackButton(color: Colors.white);
      } else if (showDrawerButton) {
        leadingWidget = Builder(
          builder: (scaffoldContext) => IconButton(
            onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.menu, color: Colors.white),
          ),
        );
      }
    }

    return Container(
      color: _navy,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
          child: IconTheme.merge(
            data: const IconThemeData(color: Colors.white),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Row(
                children: [
                  if (leadingWidget != null) ...[
                    leadingWidget,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: subtitle != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                subtitle!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          )
                        : Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                  ),
                  if (actions != null && actions!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ...actions!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
