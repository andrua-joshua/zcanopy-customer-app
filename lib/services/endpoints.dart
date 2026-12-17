import 'package:zcanopy/config/api_config.dart';

class Endpoints {
  Endpoints._();

  static const String customerSession = '/customer/session';
  static const String customerLogin = '/web/customer/login';
  static const String customerLoginGoogle = '/web/customer/login/google';
  static const String customerRegister = '/web/customer/register';
  static const String customerConfirmOtp = '/web/customer/confirm-otp';
  static const String customerProfile = '/web/customer/profile';
  static const String customerBrokerUpgrade = '/web/customer/broker-upgrade';
  static const String customerBrokerUpgradeOtpSend =
      '/web/customer/broker-upgrade/otp/send';
  static const String customerBrokerUpgradeOtpVerify =
      '/web/customer/broker-upgrade/otp/verify';
  static const String customerBrokerSession = '/web/customer/broker-session';
  static String customerBrokerSummary(String brokerCode) =>
      '/web/customer/broker/${Uri.encodeComponent(brokerCode)}/summary';
  static const String customerPhone = '/web/customer/profile/phone';
  static const String customerLogout = '/web/customer/logout';
  static const String customerVideoTours = '/web/customer/video-tours';
  static const String customerAllProperties = '/web/customer/all-properties';
  static const String customerExplorer = '/web/customer/explorer';
  static const String customerNotifications = '/web/customer/notifications';
  static const String customerTransactions = '/web/customer/transactions';
  static const String customerWallet = '/web/customer/wallet';
  static const String webCustomerBookings = '/web/customer/bookings';
  static const String forgotPasswordSend = '/customer/forgot-password/otp/send';
  static const String forgotPasswordVerify =
      '/customer/forgot-password/otp/verify';
  static const String forgotPasswordReset = '/customer/forgot-password/reset';
  static const String validateSession = '/gate-way/validate-session';
  static const String checkSessionValidity =
      '/gate-way/check-session-id-validity';
  static const String logoutUser = '/users/logout-user';

  static const String customerProperties = '/customer/properties';
  static const String customerPropertyDetails = '/customer/properties/details';
  static const String customerSearch = '/customer/search';
  static const String listingsSearch = '/listings/search';
  static const String listingsNearby = '/listings/nearby';
  static const String listingsProperties = '/listings/get_properties';
  static const String customerBrokerProperties = '/customer/broker-properties';
  static const String featuredProperties = '/public/properties/featured';
  static const String resolveLocationName = '/properties/resolve-location-name';
  static const String currentLocation = '/gate-way/get-current-location';
  static const String propertyLocations = '/properties/locations';

  static const String favoritesToggle = '/customer/favorites/toggle';
  static const String favorites = '/customer/favorites';

  static const String comments = '/customer/comments';
  static String propertyComments(String propertyId) =>
      '/customer/properties/$propertyId/comments';

  static const String searchRecord = '/customer/search/record';
  static const String searchesRetrieve = '/customer/searches/retrieve';
  static const String searches = '/customer/searches';

  static const String customerBookings = '/customer/bookings';
  static const String bookingsBySession = '/bookings';
  static const String customerBookingsPhone = '/customer/bookings/phone';
  static const String bookingsRetrieve = '/customer/bookings/retrieve';
  static const String bookingsRetrieveByCode =
      '/customer/bookings/retrieve-by-code';
  static const String bookingsByCode = '/customer/bookings/code';
  static const String legacyBookings = '/bookings/get_bookings';
  static const String declineBooking = '/gate-way/decline-booking-request';

  static const String transactions = '/payments/transactions';
  static const String transactionRecords = '/payment/get_transaction_records';
  static const String initiatePayment = '/payment/initiate_payment';
  static const String accessPayment = '/customer/properties/access-payment';
  static const String paymentsRetrieve = '/customer/payments/retrieve';

  static const String notifications = '/notifications/get_notifications';
  static const String markNotificationsRead = '/notifications/mark_as_read';

  static const String subscriptionPackages = '/subscriptions/get_packages';
  static const String subscriptionDetails = '/users/get-subscription-details';
  static const String subscriptionCancel = '/subscriptions/cancel';
  static const String brokerSubscribeSuffix = '/subscribe';
  static const String brokerDashboard = '/brokers/dashboard/me';
  static const String brokerRegister = '/broker/register';
  static const String brokerOtpSend = '/broker/otp/send';
  static const String brokerOtpVerify = '/broker/otp/verify';
  static const String brokerSetup = '/auth/broker/setup';
  static const String brokerLogin = '/auth/broker/login';
  static const String authRefresh = '/auth/refresh';
  static const String brokerMe = '/brokers/me';
  static const String brokerBookings = '/brokers/bookings';
  static const String brokerWallet = '/brokers/wallet';
  static const String brokerWalletTransactions = '/brokers/wallet/transactions';
  static const String brokerWithdraw = '/brokers/withdraw';
  static const String brokerWithdrawOtp = '/brokers/withdraw/request-otp';
  static String bookingEscrow(String bookingCode) =>
      '/web/customer/bookings/${Uri.encodeComponent(bookingCode)}/escrow';
  static String bookingRelease(String bookingCode) =>
      '/web/customer/bookings/${Uri.encodeComponent(bookingCode)}/release';

  static const String feedbackSubmit = '/brokers/feedback/submit';
  static const String accountDeletionOtp =
      '/users/request-account-deletion-otp';
  static const String deleteUserAccount = '/gate-way/delete-user-account';
  static const String changePasswordOtp = '/gate-way/get-change-passsword-otp';
  static const String updateUserField = '/users/update-user-field';
  static const String saveUserInfo = '/users/save-user-info';

  static const String properties = '/properties';
  static const String uploadPresign = '/upload/presign';
  static const String uploadPublic = '/upload/public';

  static const String recommendations = '/recommendations';
  static const String recommendationTemplates = '/recommendations/templates';
  static const String recommendationTemplateSelect =
      '/recommendations/template';
  static const String recommendationProfile = '/recommendations/profile';
  static String similarListings(String id) =>
      '/listings/${Uri.encodeComponent(id)}/similar';

  static const String activityViewed = '/activity/viewed';
  static const String activityHistory = '/activity/history';
  static const String activityLinkDevice = '/activity/link-device';
  static const String activitySessionEvents = '/activity/session/events';
  static const String activitySessionFunnel = '/activity/session/funnel';

  static const String notificationsRead = '/web/customer/notifications/read';
  static const String notificationsUnreadCount =
      '/web/customer/notifications/unread-count';
  static const String pushToken = '/customer/push/token';

  static Uri uri(String path, [Map<String, dynamic> query = const {}]) {
    final params = <String, String>{};
    query.forEach((key, value) {
      if (value == null) return;
      final text = value.toString();
      if (text.isEmpty) return;
      params[key] = text;
    });
    return Uri.parse(
      '${ApiConfig.baseUrl}$path',
    ).replace(queryParameters: params.isEmpty ? null : params);
  }
}
