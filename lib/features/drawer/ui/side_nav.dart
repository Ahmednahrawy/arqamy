import 'package:arqamy/app/main_shell.dart';
import 'package:arqamy/app/widgets/arqamy_bottom_bar.dart';
import 'package:arqamy/core/providers/language.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:arqamy/config/routes/routes.dart';
import 'package:arqamy/config/theme/colors.dart';
import 'package:arqamy/core/helpers/spacing.dart';
import 'package:arqamy/core/widgets/textbuilder.dart';
import 'package:arqamy/features/auth/providers/auth_provider.dart';
import 'package:arqamy/features/auth/ui/auth_flow.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:share_plus/share_plus.dart';

class SideNav extends StatefulWidget {
  const SideNav({super.key});

  @override
  State<SideNav> createState() => _SideNavState();
}

class _SideNavState extends State<SideNav> {
  static bool isCollapse = false;
  static const _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.nahro.arqamy';
  bool _hasUpdate = false;

  void collapseDrawer() {
    setState(() {
      isCollapse = !isCollapse;
    });
  }

  @override
  void initState() {
    super.initState();
    _checkForUpdate();
  }

  @override
  void dispose() {
    // Move focus off the drawer before its FocusScopeNode is disposed.
    // Otherwise a pending focus-change microtask can notify a disposed node
    // ("A FocusScopeNode was used after being disposed").
    FocusManager.instance.primaryFocus?.unfocus();
    super.dispose();
  }

  Future<void> _checkForUpdate() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final status = await InAppUpdate.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _hasUpdate =
            status.updateAvailability == UpdateAvailability.updateAvailable;
      });
    } on PlatformException catch (error, stackTrace) {
      if (_isAppNotOwnedError(error)) return;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'side navigation',
          context: ErrorDescription('while checking for app updates'),
        ),
      );
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'side navigation',
          context: ErrorDescription('while checking for app updates'),
        ),
      );
    }
  }

  bool _isAppNotOwnedError(PlatformException error) {
    final message = error.message ?? '';
    return error.code == 'TASK_FAILURE' &&
        (message.contains('ERROR_APP_NOT_OWNED') ||
            message.contains('Install Error(-10)'));
  }

  Future<void> _openStoreListing() async {
    try {
      final launched = await launchUrl(
        Uri.parse(_playStoreUrl),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw Exception('Could not open the app store listing.');
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'side navigation',
          context: ErrorDescription('while opening the app store listing'),
        ),
      );
    }
  }

  /// Signs out an account holder, or opens sign-in for a guest. The drawer is
  /// closed when the flow is dismissed; a successful auth change rebuilds the
  /// whole app through the auth gate, which disposes this widget.
  Future<void> _handleAuthTap(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    if (auth.isSignedIn) {
      final signedOut = await confirmAndSignOut(context);
      if (signedOut && context.mounted) {
        FocusScope.of(context).unfocus();
        Navigator.of(context).pop();
      }
      return;
    }
    final signedIn = await openAuthFlow(context);
    if (!signedIn && context.mounted) {
      FocusScope.of(context).unfocus();
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final drawer = DrawersController(context, hasUpdate: _hasUpdate);
    final languageProvider = Provider.of<Language>(context);
    final auth = context.watch<AuthProvider>();
    final colors = Theme.of(context).colorScheme;
    final semanticColors = AppSemanticColors.of(context);
    final strings = S.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Drawer(
      width: isCollapse ? 90 : 180,
      child: Material(
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                // logo
                isCollapse
                    ? const Text('Arqamy')
                    : Padding(
                        padding: const EdgeInsets.all(10.0),
                        child: Container(
                          height: 100.0,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: colors.surface,
                          ),
                          child: const Center(
                            child: ListTile(
                              leading: CircleAvatar(
                                maxRadius: 55.0,
                                backgroundImage: AssetImage(
                                  'assets/images/arqamy.png',
                                ),
                                child: Text(''),
                              ),
                            ),
                          ),
                        ),
                      ),
                //items
                verticalSpace(10),
                ListView.builder(
                  shrinkWrap: true,
                  itemCount: drawer.sideDrawer.length,
                  itemBuilder: (BuildContext context, int i) {
                    return ListTile(
                      onTap: () async {
                        if (i == 4) {
                          final size = MediaQuery.sizeOf(context);
                          final sharePositionOrigin = Rect.fromLTWH(
                            0,
                            0,
                            size.width,
                            size.height,
                          );
                          FocusScope.of(context).unfocus();
                          Navigator.pop(context);
                          shareApp(
                            sharePositionOrigin,
                            '${strings.share_app_message}: $_playStoreUrl',
                          );
                          return;
                        }
                        FocusScope.of(context).unfocus();
           Navigator.pop(context);
                        if (i == 5) {
                          await _openStoreListing();
                          return;
                        }
                        _navigateToRoute(context, i);
                      },
                      leading: Icon(
                        drawer.sideDrawer[i].icon,
                        color: i == 5 && _hasUpdate
                            ? semanticColors.warning
                            : colors.onSurface,
                      ),
                      title: isCollapse
                          ? null
                          : TextBuilder(
                              text: drawer.sideDrawer[i].title!,
                              fontSize: 18.0,
                              color: colors.onSurface,
                            ),
                    );
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: strings.language,
                  color: colors.surface,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onSelected: (code) => languageProvider.switchLanguage(code),
                  itemBuilder: (context) => languageProvider.languageOptions
                      .map(
                        (lang) => PopupMenuItem<String>(
                          value: lang['code'],
                          child: Row(
                            children: [
                              Icon(
                                lang['code'] ==
                                        languageProvider
                                            .currentLocale
                                            .languageCode
                                    ? Icons.check
                                    : Icons.language_outlined,
                                size: 18,
                                color:
                                    lang['code'] ==
                                        languageProvider
                                            .currentLocale
                                            .languageCode
                                    ? colors.primary
                                    : colors.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Text(
                                lang['code'] == 'ar'
                                    ? strings.arabic
                                    : strings.english,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: colors.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: ListTile(
                    leading: Icon(Icons.language, color: colors.onSurface),
                    title: isCollapse
                        ? null
                        : TextBuilder(
                            text: strings.language,
                            fontSize: 18.0,
                            color: colors.onSurface,
                          ),
                  ),
                ),
                // One auth entry: Log out for account holders, Log in for guests
                // who skipped sign-in and want to sign in later.
                ListTile(
                  key: const ValueKey('side-nav-auth'),
                  onTap: () => _handleAuthTap(context),
                  leading: Icon(
                    auth.isSignedIn ? Icons.logout : Icons.login,
                    color: colors.onSurface,
                  ),
                  title: isCollapse
                      ? null
                      : TextBuilder(
                          text: auth.isSignedIn
                              ? strings.logout
                              : strings.login,
                          fontSize: 18.0,
                          color: colors.onSurface,
                        ),
                ),
                IconButton(
                  onPressed: collapseDrawer,
                  icon: isCollapse
                      ? Icon(
                          isRtl
                              ? Icons.arrow_back_ios
                              : Icons.arrow_forward_ios,
                        )
                      : Icon(
                          isRtl
                              ? Icons.arrow_forward_ios
                              : Icons.arrow_back_ios,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _navigateToRoute(BuildContext context, int index) {
  switch (index) {
    case 0:
      if (MainShell.selectTab(context, MainNavTab.invoices)) return;
      Navigator.pushNamed(context, Routes.orderScreen);
      return;
    case 1:
      if (MainShell.selectTab(context, MainNavTab.customers)) return;
      Navigator.pushNamed(context, Routes.customerScreen);
      return;
    case 2:
      if (MainShell.selectTab(context, MainNavTab.inventory)) return;
      Navigator.pushNamed(context, Routes.inventoryScreen);
      return;
    case 3:
      Navigator.pushNamed(context, Routes.settingsScreen);
      return;
  }
}

Future<void> shareApp(Rect sharePositionOrigin, String message) async {
  await SharePlus.instance.share(
    ShareParams(text: message, sharePositionOrigin: sharePositionOrigin),
  );
}

class DrawersController {
  final BuildContext context;
  final bool hasUpdate;

  DrawersController(this.context, {this.hasUpdate = false});

  List<DrawerModel> get sideDrawer => [
    DrawerModel(S.of(context).home, Icons.home),
    DrawerModel(S.of(context).customers_and_suppliers, Icons.receipt_long),
    DrawerModel(S.of(context).inventory, Icons.inventory_2_outlined),
    DrawerModel(S.of(context).settings, Icons.settings),
    DrawerModel(S.of(context).share_app, Icons.share),
    DrawerModel(
      S.of(context).update_app,
      hasUpdate ? Icons.system_update_alt : Icons.system_update,
    ),
  ];
}

class DrawerModel {
  final String? title;
  final IconData? icon;

  DrawerModel(this.title, this.icon);
}
