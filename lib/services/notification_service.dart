import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get_storage/get_storage.dart';
import 'package:workzen/constants/firestore_constants.dart';
import 'package:workzen/services/fcm_service.dart';
import 'package:workzen/utils/logger.dart';

class PushNotificationsService {
  final GetStorage box = GetStorage();
  static final _firebaseMessaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  static bool _messageListenersAttached = false;
  static bool _tokenListenerAttached = false;

  // Initialize notification permissions and settings after login
  Future<void> initAfterLogin() async {
    try {
      logDebug('Initializing notification service after login');

      // Firebase Messaging Permission Configuration
      NotificationSettings settings = await _firebaseMessaging
          .requestPermission(
            alert: true,
            announcement: false,
            badge: true,
            carPlay: false,
            criticalAlert: false,
            provisional: false,
            sound: true,
          );

      // Get FCM token with error handling
      String? token;
      try {
        token = await FCMService.getFcmToken();
        logDebug("FCM token obtained: $token");

        if (token != null) {
          // Save token to local storage
          await box.write("fcmtoken", token);

          // Update token in Firestore and Realtime Database
          await _updateFCMToken(token);
        } else {
          logDebug("FCM token is null, skipping token operations");
        }
      } catch (tokenError) {
        logDebug("Error getting FCM token: $tokenError");
        logDebug(
          "Continuing without FCM token - push notifications may not work",
        );
        // Don't rethrow - allow app to continue without FCM
      }

      // Set up token refresh listener with error handling (once, see above)
      try {
        if (!_tokenListenerAttached) {
          _tokenListenerAttached = true;
          _firebaseMessaging.onTokenRefresh.listen(
            (newToken) {
              logDebug("FCM token refreshed: $newToken");
              _updateFCMToken(newToken);
            },
            onError: (error) {
              logDebug("Error in token refresh listener: $error");
            },
          );
        }
      } catch (listenerError) {
        logDebug("Error setting up token refresh listener: $listenerError");
      }

      if (settings.authorizationStatus == AuthorizationStatus.authorized) {
        logDebug('User granted notification permission');
      } else {
        logDebug('User declined or has not accepted notification permission');
      }

      // Flutter Local Notifications Initialization
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/ic_launcher');

      const DarwinInitializationSettings initializationSettingsIOS =
          DarwinInitializationSettings(
            requestSoundPermission: true,
            requestBadgePermission: true,
            requestAlertPermission: true,
          );

      const InitializationSettings initializationSettings =
          InitializationSettings(
            android: initializationSettingsAndroid,
            iOS: initializationSettingsIOS,
          );

      await flutterLocalNotificationsPlugin.initialize(
        settings: initializationSettings,
        onDidReceiveNotificationResponse: onNotificationTap,
        onDidReceiveBackgroundNotificationResponse: onNotificationTap,
      );

      // The channel the pushes are sent on (see FCMService): created here so a
      // push that arrives while the app is closed pops up with sound
      await flutterLocalNotificationsPlugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              FCMService.notificationChannelId,
              'SeenIT Notifications',
              description: 'Notifications for SeenIT app',
              importance: Importance.max,
            ),
          );

      // Configure Firebase Messaging handlers (once: initAfterLogin runs on
      // every login, and a second listener would show each message twice)
      if (!_messageListenersAttached) {
        _messageListenersAttached = true;
        FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
        FirebaseMessaging.onMessageOpenedApp.listen(_handleMessageOpenedApp);
      }

      logDebug('Notification service initialized successfully after login');
    } catch (e) {
      logDebug('Error initializing notification service after login: $e');
      logDebug('App will continue without full notification functionality');
      // Don't rethrow - allow app to continue
    }
  }

  Future<void> _updateFCMToken(String? token) async {
    if (token == null || token.isEmpty) {
      logDebug('Cannot update FCM token: Token is empty');
      return;
    }

    try {
      // Get the current authenticated user
      User? currentUser = _auth.currentUser;

      // Check if user is logged in
      if (currentUser != null) {
        String userId = currentUser.uid;
        logDebug('Updating FCM token for user $userId: $token');

        // Update in Firestore only
        try {
          await FirebaseFirestore.instance
              .collection(FirestoreCollections.users)
              .doc(userId)
              .update({'fcmToken': token});
          logDebug('FCM token updated successfully in Firestore');
        } catch (firestoreError) {
          logDebug('Error updating FCM token in Firestore: $firestoreError');

          // Handle specific Firestore errors
          if (firestoreError.toString().contains('permission-denied')) {
            logDebug(
              'Permission denied for Firestore token update - rules may need time to propagate',
            );
          } else if (firestoreError.toString().contains('not-found')) {
            logDebug('User document not found in Firestore for token update');
          }
        }
      } else {
        logDebug('Cannot update FCM token: User not logged in');
      }
    } catch (e) {
      logDebug('Error updating FCM token: $e');
    }
  }

  // Handle foreground messages
  void _handleForegroundMessage(RemoteMessage message) {
    logDebug('Received foreground message: ${message.messageId}');

    // Show local notification for foreground messages
    _showLocalNotification(message);
  }

  // Handle message opened app
  void _handleMessageOpenedApp(RemoteMessage message) {
    logDebug('Message opened app: ${message.messageId}');

    // Handle navigation based on message data
    _handleNotificationNavigation(message.data);
  }

  /// Tells the user a new app update (a code push patch) is ready to install.
  /// Shown by the phone itself when the app finds the update, so it also
  /// appears in the notification tray after the app is closed again. Returns
  /// true when it was shown.
  static Future<bool> showUpdateAvailable({
    String body =
        'A new version of SeenIT is ready. Open the app and tap Update.',
  }) async {
    try {
      await flutterLocalNotificationsPlugin.show(
        id: _updateNotificationId,
        title: 'Update available',
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            FCMService.notificationChannelId,
            'SeenIT Notifications',
            channelDescription: 'Notifications for SeenIT app',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: false,
            presentSound: true,
          ),
        ),
        payload: 'app_update',
      );
      return true;
    } catch (e) {
      logDebug('Could not show the update notification: $e');
      return false;
    }
  }

  // One notification id for the update message, so a new one replaces it
  static const int _updateNotificationId = 4720;

  // Show local notification
  Future<void> _showLocalNotification(RemoteMessage message) async {
    try {
      final String title = message.notification?.title ?? 'SeenIT';
      final String body =
          message.notification?.body ?? 'You have a new notification';

      final AndroidNotificationDetails androidPlatformChannelSpecifics =
          AndroidNotificationDetails(
            FCMService.notificationChannelId,
            'SeenIT Notifications',
            channelDescription: 'Notifications for SeenIT app',
            importance: Importance.max,
            priority: Priority.high,
            showWhen: true,
            styleInformation: BigTextStyleInformation(
              body,
              htmlFormatBigText: true,
              contentTitle: title,
              htmlFormatContentTitle: true,
              summaryText: 'SeenIT',
              htmlFormatSummaryText: true,
            ),
          );

      const DarwinNotificationDetails iOSPlatformChannelSpecifics =
          DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          );

      final NotificationDetails platformChannelSpecifics = NotificationDetails(
        android: androidPlatformChannelSpecifics,
        iOS: iOSPlatformChannelSpecifics,
      );

      await flutterLocalNotificationsPlugin.show(
        id: message.hashCode,
        title: title,
        body: body,
        notificationDetails: platformChannelSpecifics,
        payload: message.data.toString(),
      );
    } catch (e) {
      logDebug('Error showing local notification: $e');
    }
  }

  // Handle notification navigation
  void _handleNotificationNavigation(Map<String, dynamic> data) {
    try {
      // Navigate based on notification type
      if (data.containsKey('type')) {
        String type = data['type'];

        switch (type) {
          case 'leave_request':
            // Navigate to leave requests screen
            break;
          case 'attendance':
            // Navigate to attendance screen
            break;
          default:
            // Navigate to dashboard
            break;
        }
      }
    } catch (e) {
      logDebug('Error handling notification navigation: $e');
    }
  }

  // Handle notification tap. The entry-point pragma keeps it in release builds
  // (TestFlight): it is also called from the background isolate.
  @pragma('vm:entry-point')
  static void onNotificationTap(NotificationResponse notificationResponse) {
    logDebug('Notification tapped: ${notificationResponse.payload}');

    // Handle notification tap navigation
    // You can parse the payload and navigate accordingly
  }

  // Request notification permissions (iOS specific)
  Future<void> requestIOSPermissions() async {
    await flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(badge: true);
  }
}
