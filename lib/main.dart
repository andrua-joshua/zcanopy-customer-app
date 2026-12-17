import 'package:flutter/material.dart';
import 'package:zcanopy/pages/welcome.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:zcanopy/services/auth_service.dart';
import 'package:zcanopy/services/device_identity.dart';
import 'package:zcanopy/services/notification_inbox.dart';
import 'package:zcanopy/services/notification_service.dart';
import 'package:zcanopy/pages/homeScreen.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:zcanopy/theme/app_theme.dart';
import 'package:zcanopy/theme/theme_controller.dart';
import 'package:zcanopy/services/property_monitor_service.dart';
import 'package:zcanopy/services/notification_display.dart';
import 'package:zcanopy/services/push_service.dart';
import 'package:zcanopy/services/funnel_tracker.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// Handle messages when app is in background. The entry-point pragma keeps this
// function in release/profile snapshots; without it the background isolate
// cannot resolve the callback handle ("No top-level getter ... declared").
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  await Hive.initFlutter();
  await Hive.openBox('notifications');
  final data = message.data;
  await NotificationInbox.append(
    id: message.messageId,
    title: message.notification?.title ?? 'ZCanopy Update',
    message: message.notification?.body ?? '',
    type: data['type']?.toString(),
    propertyId: data['propertyId']?.toString(),
    imageUrl: data['imageUrl']?.toString(),
    deepLink: data['deepLink']?.toString(),
  );

  // The inbox write above is what the app reads on launch; a failure to render
  // the tray notification must not lose it.
  try {
    await _showNotification(message);
  } catch (e) {
    debugPrint('Background notification display failed: $e');
  }
}

Future<void> _showNotification(RemoteMessage message) async {
  await NotificationDisplay.show(flutterLocalNotificationsPlugin, message, id: 0);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  await Hive.initFlutter();
  await Hive.openBox('myStore');
  await Hive.openBox('notifications');
  await DeviceIdentity.initialize();

  themeController.init();

  // Run the app immediately to show splash
  runApp(const ZCanopy());

  // Initialize async services in background
  try {
    await _initializeServices();
  } catch (e) {
    debugPrint('Background service init failed: $e');
  }
}

Future<void> _initializeServices() async {
  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('ic_notification');
  const DarwinInitializationSettings initializationSettingsIOS =
      DarwinInitializationSettings();
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
    iOS: initializationSettingsIOS,
  );
  // Tap on a locally displayed notification -> deep link to the property.
  await flutterLocalNotificationsPlugin.initialize(
    initializationSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      PushService.instance.handleLocalTap(response.payload);
    },
  );

  // Initialize Hive
  await Hive.initFlutter();
  await Hive.openBox('myStore');
  await Hive.openBox('notifications');
  await Hive.openBox('propertyMonitor');

  await MobileAds.instance.initialize();

  FunnelTracker.instance.attach();
  PropertyMonitorService.navigatorKey = navigatorKey;
  await PropertyMonitorService().init();
  PropertyMonitorService().startMonitoring();
}

class ZCanopy extends StatelessWidget {
  const ZCanopy({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: navigatorKey,
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: themeController.themeMode,
          home: const SplashWrapper(),
        );
      },
    );
  }
}

class SplashWrapper extends StatefulWidget {
  const SplashWrapper({super.key});

  @override
  State<SplashWrapper> createState() => _SplashWrapperState();
}

class _SplashWrapperState extends State<SplashWrapper> {
  final database = Hive.box('myStore');
  String? userID;

  @override
  void initState() {
    super.initState();
    userID = database.get('userID');
    _initSettings();

    NotificationService().init();

    // Navigate after short delay
    Future.delayed(const Duration(seconds: 3), () {
      _handleNavigation();
    });
  }

  void _initSettings() async {
    await Firebase.initializeApp();

    PushService.instance.onForcedLogout = () async {
      await AuthService.instance.signOut();
      await PushService.instance.unregister();
      final nav = navigatorKey.currentState;
      if (nav != null) {
        nav.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const OnBoardingScreen()),
          (_) => false,
        );
      }
    };

    // Token registration, foreground display and tap deep-links all live in
    // PushService; a printed-only token was why no customer push arrived.
    await PushService.instance.init(flutterLocalNotificationsPlugin, navigatorKey);
  }

  void _handleNavigation() {
    // Guests browse with an anonymous session id. Signing in is optional and
    // only required for favourites, bookings, payments and notifications.
    // First launch shows onboarding; afterwards go straight home.
    final sessionID = database.get('sessionID');

    if (sessionID == null || sessionID.toString().isEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const OnBoardingScreen()),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => BottomNavBar()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return const SplashScreen();
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SizedBox(
        width: double.infinity,
        height: double.infinity,
        child: Image.asset('assets/splashScreen.png', fit: BoxFit.cover),
      ),
    );
  }
}
