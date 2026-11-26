import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../constants/firestore_constants.dart';
import '../models/office_hours_model.dart';
import '../utils/logger.dart';
import 'fcm_service.dart';
import 'notification_service.dart';

/// "Office time is over, don't forget to punch out": a notification the phone
/// itself shows at the office end time, so it also comes when the app is
/// closed or killed and needs no server. It is set when the person punches in,
/// and removed when they punch out or log out.
///
/// On Android the time is not exact to the second (the phone may move it by a
/// minute or two to save battery); no extra permission is needed for that.
class PunchOutReminderService {
  PunchOutReminderService._();

  static const int _notificationId = 4710;

  static FlutterLocalNotificationsPlugin get _plugin =>
      PushNotificationsService.flutterLocalNotificationsPlugin;

  /// Sets today's reminder for the office end time the admin chose. Nothing is
  /// set when no office hours exist or the end time has already passed.
  static Future<void> scheduleForToday() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection(FirestoreCollections.organizationDetails)
          .doc(FirestoreDocs.officeHours)
          .get();
      final hours = OfficeHoursModel.tryFromJson(snapshot.data());
      if (hours == null) return;

      final now = DateTime.now();
      final end = DateTime(
        now.year,
        now.month,
        now.day,
        hours.endTime.hour,
        hours.endTime.minute,
      );
      if (!end.isAfter(now)) {
        await cancel();
        return;
      }

      await _plugin.zonedSchedule(
        id: _notificationId,
        title: 'Office time is over',
        body: "Don't forget to punch out.",
        // The same moment in time; UTC is only how it is written down
        scheduledDate: tz.TZDateTime.from(end, tz.UTC),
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
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
      logDebug('Punch out reminder set for $end');
    } catch (e) {
      // A reminder is a convenience: never break a punch because of it
      logDebug('Could not set the punch out reminder: $e');
    }
  }

  /// Removes the reminder (the person punched out, or logged out).
  static Future<void> cancel() async {
    try {
      await _plugin.cancel(id: _notificationId);
    } catch (e) {
      logDebug('Could not cancel the punch out reminder: $e');
    }
  }
}
