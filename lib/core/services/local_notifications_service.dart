import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as timezone_data;
import 'package:timezone/timezone.dart' as tz;

class LocalNotificationsService {
  LocalNotificationsService._();
  static final instance = LocalNotificationsService._();
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;
  void Function(String payload)? onNotificationTap;

  /// A channel's sound is fixed once Android creates it, so changing the
  /// sound needs a new id. Also named in AndroidManifest.xml for FCM.
  static const _channelId = 'komekci_alerts_v2';
  static const _sound = RawResourceAndroidNotificationSound('komekci_alert');
  static const _iosSound = 'komekci_alert.caf';
  static const _channel = AndroidNotificationChannel(
    _channelId,
    'Appointment notifications',
    description: 'Booking, reminder and waitlist notifications',
    importance: Importance.high,
    sound: _sound,
  );
  static const _masterSetupChannel = AndroidNotificationChannel(
    'komekci_master_setup',
    'Master setup reminders',
    description: 'Reminders to finish setting up a master profile',
    importance: Importance.high,
  );

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    timezone_data.initializeTimeZones();
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('komekci_notification_icon'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) onNotificationTap?.call(payload);
      },
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_masterSetupChannel);
    // The silent-prone predecessor of [_channel]; drop it from system settings.
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.deleteNotificationChannel('komekci_appointments');
    // `komekci_alerts` was frozen with the previous sound; v2 carries the new one.
    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.deleteNotificationChannel('komekci_alerts');
  }

  Future<String?> notificationLaunchPayload() async {
    await initialize();
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp != true) return null;
    return launch?.notificationResponse?.payload;
  }

  Future<void> show({String? title, String? body, String? payload}) =>
      _plugin.show(
        DateTime.now().millisecondsSinceEpoch.remainder(100000),
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            'Appointment notifications',
            channelDescription: 'Booking, reminder and waitlist notifications',
            sound: _sound,
            icon: 'komekci_notification_icon',
            importance: Importance.high,
            priority: Priority.high,
            largeIcon: DrawableResourceAndroidBitmap(
              'komekci_notification_logo',
            ),
          ),
          iOS: DarwinNotificationDetails(sound: _iosSound),
        ),
        payload: payload,
      );

  Future<List<PendingNotificationRequest>> pending() async {
    await initialize();
    return _plugin.pendingNotificationRequests();
  }

  Future<void> cancel(int id) async {
    await initialize();
    await _plugin.cancel(id);
  }

  Future<void> scheduleAppointmentReminder({
    required int id,
    required String title,
    required String body,
    required DateTime startsAt,
    required String payload,
  }) async {
    await initialize();
    final ashgabat = tz.getLocation('Asia/Ashgabat');
    final start = tz.TZDateTime(
      ashgabat,
      startsAt.year,
      startsAt.month,
      startsAt.day,
      startsAt.hour,
      startsAt.minute,
    );
    await _schedule(
      id: id,
      title: title,
      body: body,
      when: start.subtract(const Duration(hours: 1)),
      payload: payload,
    );
  }

  Future<void> scheduleMasterServiceReminder({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    await initialize();
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(when.toUtc(), tz.getLocation('Asia/Ashgabat')),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'komekci_master_setup',
          'Master setup reminders',
          channelDescription: 'Reminders to finish setting up a master profile',
          icon: 'komekci_notification_icon',
          importance: Importance.high,
          priority: Priority.high,
          largeIcon: DrawableResourceAndroidBitmap('komekci_notification_logo'),
        ),
        iOS: DarwinNotificationDetails(),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  /// Debug-only manual probe for the same scheduled notification channel.
  Future<void> scheduleTestNotification({
    required String title,
    required String body,
  }) async {
    await initialize();
    await _schedule(
      id: 99999,
      title: title,
      body: body,
      when: tz.TZDateTime.now(
        tz.getLocation('Asia/Ashgabat'),
      ).add(const Duration(seconds: 30)),
      payload: 'komekci:test-reminder',
    );
  }

  Future<void> _schedule({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime when,
    required String payload,
  }) async {
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      when,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'Appointment notifications',
          channelDescription: 'Booking, reminder and waitlist notifications',
          sound: _sound,
          icon: 'komekci_notification_icon',
          importance: Importance.high,
          priority: Priority.high,
          largeIcon: DrawableResourceAndroidBitmap('komekci_notification_logo'),
        ),
        iOS: DarwinNotificationDetails(sound: _iosSound),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }
}
