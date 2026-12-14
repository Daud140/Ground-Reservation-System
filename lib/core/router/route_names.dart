/// Centralized route paths for GroundZero go_router navigation
class AppRoutes {
  AppRoutes._();

  // Public / Auth
  static const String splash = '/';
  static const String onboarding = '/onboarding';
  static const String login = '/login';
  static const String roleSelection = '/role-selection';
  static const String verifyOtp = '/verify-otp';

  // Customer Module
  static const String customerRoot = '/customer';
  static const String groundDetails = '/customer/ground/:id';
  static const String slotBooking = '/customer/book/:id';
  static const String confirmationTicket = '/customer/ticket/:bookingId';
  static const String aiAssistant = '/customer/ai-assistant';
  static const String groundsMap = '/customer/map';

  // Shared / General
  static const String notifications = '/notifications';

  // Owner Module
  static const String ownerRoot = '/owner';
  static const String ownerCheckIn = '/owner/check-in';
}
