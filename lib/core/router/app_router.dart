import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/state/auth_providers.dart';
import '../../features/auth/ui/forgot_password_page.dart';
import '../../features/auth/ui/login_page.dart';
import '../../features/auth/ui/sign_up_page.dart';
import '../../features/caregiver_home/ui/caregiver_home_page.dart';
import '../../features/child_home/ui/child_activity_player_page.dart';
import '../../features/child_home/ui/child_home_page.dart';
import '../../features/children/state/children_providers.dart';
import '../../features/children/ui/child_picker_page.dart';
import '../../features/guided/ui/ai_check_debug_page.dart';
import '../../features/guided/ui/camera_debug_page.dart';
import '../../features/guided/ui/guided_step_player_page.dart';
import '../../features/nfc/ui/nfc_cards_page.dart';
import '../../features/nfc/ui/nfc_debug_page.dart';
import '../../features/nfc/ui/nfc_scan_page.dart';
import '../../features/parent_pin/state/device_binding_provider.dart';
import '../../features/parent_pin/state/parent_pin_providers.dart';
import '../../features/parent_pin/ui/pin_setup_page.dart';
import '../../features/parent_pin/ui/pin_verify_page.dart';
import '../../features/reminders/ui/notification_debug_page.dart';
import '../../features/schedule/ui/schedule_form_page.dart';
import '../../features/schedule/ui/schedule_page.dart';
import '../../features/settings/ui/settings_page.dart';
import '../../features/skills/ui/skill_detail_page.dart';
import '../../features/skills/ui/skill_video_player_page.dart';
import '../../features/skills/ui/skills_page.dart';
import '../theme/app_colors.dart';
import '../widgets/caregiver_shell.dart';
import '../widgets/child_mode_shell.dart';

abstract final class AppRoutes {
  static const String startup = '/startup';
  static const String login = '/login';
  static const String signUp = '/signup';
  static const String forgotPassword = '/forgot-password';
  static const String childPicker = '/children';
  static const String caregiverHome = '/caregiver/home';
  static const String caregiverNfcScan = '/caregiver/nfc-scan';
  static const String skills = '/caregiver/skills';
  static const String schedule = '/caregiver/schedule';
  static const String settings = '/caregiver/settings';
  static const String nfcCards = '$settings/nfc-cards';
  static const String notificationDebug = '$settings/notifications-debug';
  static const String cameraDebug = '$settings/camera-debug';
  static const String aiCheckDebug = '$settings/ai-check-debug';
  static const String nfcDebug = '$settings/nfc-debug';
  static const String pinSetup = '/pin/setup';
  static const String childHome = '/child/home';
  static const String childNfcScan = '$childHome/nfc';
  static const String childUnlock = '/child/unlock';

  static String nfcCardsPath({String? tagId}) {
    if (tagId == null || tagId.trim().isEmpty) {
      return nfcCards;
    }
    return '$nfcCards?tagId=${Uri.encodeQueryComponent(tagId.trim())}';
  }

  static String skillDetailPath(String skillId) =>
      '$skills/${Uri.encodeComponent(skillId)}';

  static String skillPlayPath(String skillId) =>
      '$skills/${Uri.encodeComponent(skillId)}/play';

  static String skillGuidedPath(String skillId) =>
      '$skills/${Uri.encodeComponent(skillId)}/guided';

  static const String scheduleAdd = '$schedule/add';

  static String scheduleEditPath(String itemId) =>
      '$schedule/${Uri.encodeComponent(itemId)}/edit';

  static String childActivityPlayPath(String itemId) =>
      '$childHome/activity/${Uri.encodeComponent(itemId)}';

  static String childSkillPlayPath(String skillId) =>
      '$childHome/skill/${Uri.encodeComponent(skillId)}';

  static const Set<String> authRoutes = {
    login,
    signUp,
    forgotPassword,
  };

  static const Set<String> childRoutes = {
    childHome,
    childNfcScan,
    childUnlock,
  };

  static final RegExp _childActivityRoutePattern =
      RegExp(r'^/child/home/activity/[^/]+$');

  static final RegExp _childSkillRoutePattern =
      RegExp(r'^/child/home/skill/[^/]+$');

  static bool isChildRoute(String location) =>
      childRoutes.contains(location) ||
      _childActivityRoutePattern.hasMatch(location) ||
      _childSkillRoutePattern.hasMatch(location);
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

class _StartupLoadingPage extends StatelessWidget {
  const _StartupLoadingPage();

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return Scaffold(
      key: const Key('startup_loading_screen'),
      backgroundColor: palette.background,
      body: Center(
        child: CircularProgressIndicator(color: palette.primary),
      ),
    );
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen(authStateChangesProvider, (_, _) {
    refreshNotifier.refresh();
  });
  ref.listen(startupResolutionProvider, (_, _) {
    refreshNotifier.refresh();
  });
  ref.listen(childModeProvider, (_, _) {
    refreshNotifier.refresh();
  });
  ref.listen(parentPinHashProvider, (_, _) {
    refreshNotifier.refresh();
  });

  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.startup,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final location = state.matchedLocation;
      final isStartupRoute = location == AppRoutes.startup;
      final isAuthRoute = AppRoutes.authRoutes.contains(location);
      final isChildRoute = AppRoutes.isChildRoute(location);

      final startupResolution = ref.read(startupResolutionProvider);
      if (startupResolution == StartupResolution.loading) {
        return isStartupRoute ? null : AppRoutes.startup;
      }

      final binding = ref.read(deviceBindingProvider);
      final authState = ref.read(authStateChangesProvider);
      final authLoggedIn = authState.when(
        data: (user) => user != null,
        loading: () => ref.read(authRepositoryProvider).currentUser != null,
        error: (_, _) => false,
      );
      // If startup timed out offline before auth emitted, keep the persisted
      // child-mode lock active instead of dropping to login.
      final isLoggedIn = authLoggedIn ||
          (authState.isLoading &&
              binding.startupTimedOut &&
              binding.childModeActive);

      if (!isLoggedIn) {
        return isAuthRoute ? null : AppRoutes.login;
      }

      final isChildMode = ref.read(childModeProvider);
      final hasPin = ref.read(hasParentPinProvider);

      if (isChildMode) {
        if (hasPin == false) {
          return location == AppRoutes.pinSetup ? null : AppRoutes.pinSetup;
        }
        return isChildRoute ? null : AppRoutes.childHome;
      }

      if (isChildRoute && hasPin == false) {
        return AppRoutes.pinSetup;
      }

      if (isStartupRoute || isAuthRoute) {
        final selectedChildId = ref.read(selectedChildIdProvider);
        if (selectedChildId != null && selectedChildId.isNotEmpty) {
          return AppRoutes.caregiverHome;
        }
        return AppRoutes.childPicker;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.startup,
        builder: (context, state) => const _StartupLoadingPage(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: AppRoutes.signUp,
        builder: (context, state) => const SignUpPage(),
      ),
      GoRoute(
        path: AppRoutes.forgotPassword,
        builder: (context, state) => const ForgotPasswordPage(),
      ),
      GoRoute(
        path: AppRoutes.childPicker,
        builder: (context, state) => const ChildPickerPage(),
      ),
      GoRoute(
        path: AppRoutes.pinSetup,
        builder: (context, state) => const PinSetupPage(),
      ),
      GoRoute(
        path: AppRoutes.caregiverNfcScan,
        builder: (context, state) => const NfcScanPage(isChildMode: false),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return CaregiverShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.caregiverHome,
                builder: (context, state) => const CaregiverHomePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.skills,
                builder: (context, state) => const SkillsPage(),
                routes: [
                  GoRoute(
                    path: ':skillId',
                    builder: (context, state) => SkillDetailPage(
                      skillId: state.pathParameters['skillId'] ?? '',
                    ),
                    routes: [
                      GoRoute(
                        path: 'play',
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => SkillVideoPlayerPage(
                          skillId: state.pathParameters['skillId'] ?? '',
                        ),
                      ),
                      GoRoute(
                        path: 'guided',
                        parentNavigatorKey: rootNavigatorKey,
                        builder: (context, state) => GuidedStepPlayerPage(
                          skillId: state.pathParameters['skillId'] ?? '',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.schedule,
                builder: (context, state) => const SchedulePage(),
                routes: [
                  GoRoute(
                    path: 'add',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => const ScheduleFormPage(),
                  ),
                  GoRoute(
                    path: ':itemId/edit',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (context, state) => ScheduleFormPage(
                      itemId: state.pathParameters['itemId'] ?? '',
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'nfc-cards',
                    builder: (context, state) => NfcCardsPage(
                      initialTagId: state.uri.queryParameters['tagId'],
                    ),
                  ),
                  if (kDebugMode)
                    GoRoute(
                      path: 'notifications-debug',
                      builder: (context, state) =>
                          const NotificationDebugPage(),
                    ),
                  if (kDebugMode)
                    GoRoute(
                      path: 'camera-debug',
                      builder: (context, state) => const CameraDebugPage(),
                    ),
                  if (kDebugMode)
                    GoRoute(
                      path: 'ai-check-debug',
                      builder: (context, state) => const AiCheckDebugPage(),
                    ),
                  if (kDebugMode)
                    GoRoute(
                      path: 'nfc-debug',
                      builder: (context, state) => const NfcDebugPage(),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
      ShellRoute(
        builder: (context, state, child) => ChildModeShell(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.childHome,
            builder: (context, state) => const ChildHomePage(),
            routes: [
              GoRoute(
                path: 'activity/:itemId',
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => ChildActivityPlayerPage(
                  itemId: state.pathParameters['itemId'] ?? '',
                ),
              ),
              GoRoute(
                path: 'nfc',
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => const NfcScanPage(
                  isChildMode: true,
                ),
              ),
              GoRoute(
                path: 'skill/:skillId',
                parentNavigatorKey: rootNavigatorKey,
                builder: (context, state) => ChildStandaloneSkillPlayerPage(
                  skillId: state.pathParameters['skillId'] ?? '',
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.childUnlock,
        builder: (context, state) => const PinVerifyPage(),
      ),
    ],
  );

  ref.onDispose(() {
    refreshNotifier.dispose();
    router.dispose();
  });

  return router;
});
