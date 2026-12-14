import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'route_names.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/models/user_model.dart';
import '../../features/auth/screens/onboarding_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/otp_verification_screen.dart';
import '../../features/auth/screens/role_selection_screen.dart';
import '../../features/customer/screens/customer_main_shell.dart';
import '../../features/customer/screens/ground_detail_screen.dart';
import '../../features/booking/screens/slot_booking_screen.dart';
import '../../features/booking/screens/booking_confirmation_screen.dart';
import '../../features/booking/models/booking_model.dart';
import '../../features/ai/screens/ai_assistant_screen.dart';
import '../../features/customer/screens/grounds_map_screen.dart';
import '../../features/notifications/screens/notifications_screen.dart';
import '../../features/owner/screens/owner_main_shell.dart';
import '../../features/owner/screens/owner_checkin_scanner_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(authProvider, (_, next) => refresh.value++);

  final router = GoRouter(
    refreshListenable: refresh,
    initialLocation: AppRoutes.splash,
    debugLogDiagnostics: false,
    redirect: (BuildContext context, GoRouterState state) {
      final authState = ref.read(authProvider);
      if (authState.restoring) return state.uri.path == AppRoutes.splash ? null : AppRoutes.splash;
      final isAuth = authState.isAuthenticated;
      final currentPath = state.uri.path;

      if (authState.user?.needsInitialRole == true) {
        return currentPath == AppRoutes.roleSelection ? null : AppRoutes.roleSelection;
      }

      // Allow public routes
      final isPublic =
          currentPath == AppRoutes.splash ||
          currentPath == AppRoutes.onboarding ||
          currentPath == AppRoutes.login ||
          currentPath == AppRoutes.roleSelection ||
          currentPath == AppRoutes.verifyOtp;

      // If not logged in and attempting private route, allow demo browsing or redirect
      if (!isAuth && !isPublic) {
        return AppRoutes.login;
      }

      if (isAuth) {
        final home = authState.isOwner ? AppRoutes.ownerRoot : AppRoutes.customerRoot;
        if (isPublic || (authState.isOwner && currentPath.startsWith('/customer')) ||
            (!authState.isOwner && currentPath.startsWith('/owner'))) {
          return home;
        }
      }
      // If on root splash, default to onboarding
      if (currentPath == AppRoutes.splash) {
        if (isAuth) {
          return authState.isOwner
              ? AppRoutes.ownerRoot
              : AppRoutes.customerRoot;
        }
        return AppRoutes.onboarding;
      }

      // Role security: Customers cannot reach owner screens, owners cannot reach customer screens
      if (isAuth) {
        if (!authState.isOwner && currentPath.startsWith(AppRoutes.ownerRoot)) {
          return AppRoutes.customerRoot;
        }
        if (authState.isOwner &&
            currentPath.startsWith(AppRoutes.customerRoot)) {
          return AppRoutes.ownerRoot;
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (context, state) => const Scaffold(body: Center(child: CircularProgressIndicator())),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) {
          final roleParam = state.uri.queryParameters['role'];
          final initialRole = roleParam == 'owner'
              ? UserRole.owner
              : UserRole.customer;
          final tabParam = state.uri.queryParameters['tab'];
          final isLogin = tabParam != 'signup';
          return LoginScreen(initialRole: initialRole, initialIsLogin: isLogin);
        },
      ),
      GoRoute(
        path: AppRoutes.roleSelection,
        builder: (context, state) => Consumer(builder: (context, ref, _) {
          final auth = ref.watch(authProvider);
          if (auth.user?.needsInitialRole != true) return const RoleSelectionScreen();
          return RoleSelectionScreen(
            busy: auth.isLoading,
            onChoose: ref.read(authProvider.notifier).setInitialRole,
            onCancel: ref.read(authProvider.notifier).signOut,
          );
        }),
      ),
      GoRoute(
        path: AppRoutes.verifyOtp,
        builder: (context, state) {
          final email = state.extra is String ? state.extra as String : state.uri.queryParameters['email'] ?? '';
          if (email.isEmpty) return const LoginScreen();
          return OtpVerificationScreen(email: email, recovery: state.uri.queryParameters['flow'] == 'recovery');
        },
      ),
      GoRoute(
        path: AppRoutes.customerRoot,
        builder: (context, state) => const CustomerMainShell(),
      ),
      GoRoute(
        path: AppRoutes.groundDetails,
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? 'ground_1';
          return GroundDetailScreen(groundId: id);
        },
      ),
      GoRoute(
        path: AppRoutes.slotBooking,
        builder: (context, state) {
          final id = state.pathParameters['id'] ?? 'ground_1';
          return SlotBookingScreen(groundId: id);
        },
      ),
      GoRoute(
        path: AppRoutes.confirmationTicket,
        builder: (context, state) {
          final bookingId = state.pathParameters['bookingId'] ?? 'GZ-789254';
          final bookingExtra = state.extra as BookingModel?;
          return BookingConfirmationScreen(
            bookingId: bookingId,
            bookingExtra: bookingExtra,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.aiAssistant,
        builder: (context, state) => const AiAssistantScreen(),
      ),
      GoRoute(
        path: AppRoutes.groundsMap,
        builder: (context, state) => const GroundsMapScreen(),
      ),
      GoRoute(
        path: AppRoutes.notifications,
        builder: (context, state) => const NotificationsScreen(),
      ),
      GoRoute(
        path: AppRoutes.ownerRoot,
        builder: (context, state) => const OwnerMainShell(),
      ),
      GoRoute(
        path: AppRoutes.ownerCheckIn,
        builder: (context, state) => const OwnerCheckInScannerScreen(),
      ),
    ],
  );
  ref.onDispose(() { router.dispose(); refresh.dispose(); });
  return router;
});
