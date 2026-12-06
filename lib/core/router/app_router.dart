import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/state/auth_providers.dart';
import '../../features/auth/ui/forgot_password_page.dart';
import '../../features/auth/ui/login_page.dart';
import '../../features/auth/ui/sign_up_page.dart';
import '../../features/caregiver_home/ui/caregiver_home_page.dart';
import '../../features/child_home/ui/child_home_page.dart';
import '../../features/children/ui/child_picker_page.dart';
import '../../features/parent_pin/state/parent_pin_providers.dart';
import '../../features/parent_pin/ui/pin_setup_page.dart';
import '../../features/parent_pin/ui/pin_verify_page.dart';
import '../../features/schedule/ui/schedule_page.dart';
import '../../features/settings/ui/settings_page.dart';
import '../../features/skills/ui/skill_detail_page.dart';
import '../../features/skills/ui/skill_video_player_page.dart';
import '../../features/skills/ui/skills_page.dart';
import '../widgets/caregiver_shell.dart';
import '../widgets/child_mode_shell.dart';

abstract final class AppRoutes {
  static const String login = '/login';
  static const String signUp = '/signup';
  static const String forgotPassword = '/forgot-password';
  static const String childPicker = '/children';
  static const String caregiverHome = '/caregiver/home';
  static const String skills = '/caregiver/skills';
  static const String schedule = '/caregiver/schedule';
  static const String settings = '/caregiver/settings';
  static const String pinSetup = '/pin/setup';
  static const String childHome = '/child/home';
  static const String childUnlock = '/child/unlock';

  static String skillDetailPath(String skillId) =>
      '$skills/${Uri.encodeComponent(skillId)}';

  static String skillPlayPath(String skillId) =>
      '$skills/${Uri.encodeComponent(skillId)}/play';

  static const Set<String> authRoutes = {
    login,
    signUp,
    forgotPassword,
  };

  static const Set<String> childRoutes = {
    childHome,
    childUnlock,
  };
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen(authStateChangesProvider, (_, _) {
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
    initialLocation: AppRoutes.login,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateChangesProvider);
      final isLoggedIn = authState.when(
        data: (user) => user != null,
        loading: () => ref.read(authRepositoryProvider).currentUser != null,
        error: (_, _) => false,
      );

      final location = state.matchedLocation;
      final isAuthRoute = AppRoutes.authRoutes.contains(location);
      final isChildRoute = AppRoutes.childRoutes.contains(location);

      if (!isLoggedIn && !isAuthRoute) {
        return AppRoutes.login;
      }
      if (isLoggedIn && isAuthRoute) {
        return AppRoutes.childPicker;
      }

      if (isLoggedIn) {
        final isChildMode = ref.read(childModeProvider);
        final hasPin = ref.read(hasParentPinProvider);

        if (isChildMode && !isChildRoute) {
          return AppRoutes.childHome;
        }
        if (isChildRoute && hasPin == false) {
          return AppRoutes.pinSetup;
        }
      }

      return null;
    },
    routes: [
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
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (context, state) => const SettingsPage(),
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
