import 'dart:io' show Platform;

import 'package:device_calendar_plus/device_calendar_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/services/firebase_messaging_service.dart';

class MissingAppPermissions {
  const MissingAppPermissions({
    required this.notifications,
    required this.calendar,
  });

  final bool notifications;
  final bool calendar;

  bool get any => notifications || calendar;
}

abstract interface class RequiredPermissions {
  Future<MissingAppPermissions> missing({required bool needsCalendar});
  Future<void> request(MissingAppPermissions permissions);
  Future<void> openSettings();
}

class DeviceRequiredPermissions implements RequiredPermissions {
  const DeviceRequiredPermissions();

  @override
  Future<MissingAppPermissions> missing({required bool needsCalendar}) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      return const MissingAppPermissions(notifications: false, calendar: false);
    }
    final notificationStatus =
        (await FirebaseMessaging.instance.getNotificationSettings())
            .authorizationStatus;
    final calendarStatus = needsCalendar
        ? await DeviceCalendar.instance.hasPermissions()
        : CalendarPermissionStatus.granted;
    // Permissions never asked for are left to the system prompt: notifications
    // at launch, calendar when a booking is saved. Only refusals are reported.
    return MissingAppPermissions(
      notifications:
          notificationStatus != AuthorizationStatus.notDetermined &&
          notificationStatus != AuthorizationStatus.authorized &&
          notificationStatus != AuthorizationStatus.provisional,
      // Write-only access cannot reconcile moved or cancelled bookings.
      calendar:
          calendarStatus != CalendarPermissionStatus.granted &&
          calendarStatus != CalendarPermissionStatus.notDetermined,
    );
  }

  @override
  Future<void> request(MissingAppPermissions permissions) async {
    // After a permanent denial the system shows no dialog, so "Allow" would
    // appear to do nothing; send the user to the app settings instead.
    var refused = false;
    if (permissions.notifications) {
      await FirebaseMessagingService.requestNotificationPermission();
      final status =
          (await FirebaseMessaging.instance.getNotificationSettings())
              .authorizationStatus;
      refused =
          status != AuthorizationStatus.authorized &&
          status != AuthorizationStatus.provisional;
    }
    if (permissions.calendar) {
      final status = await DeviceCalendar.instance.requestPermissions();
      refused = refused || status != CalendarPermissionStatus.granted;
    }
    if (refused) await openAppSettings();
  }

  @override
  Future<void> openSettings() async {
    await openAppSettings();
  }
}
