part of '../../../app/komekci_app.dart';

extension _SplashFirebaseSetup on _SplashScreenState {
  Future<void> _initializeFirebase() async {
    final devices = context.read<DeviceRegistrar>();
    final notifications = context.read<NotificationProvider>();
    final unread = context.read<SupportUnreadProvider>();
    final chat = context.read<SupportChatRepository>();
    final auth = context.read<AuthProvider>();
    final bookings = context.read<ClientBookingsProvider>();
    final masterBookings = context.read<BookingProvider>();
    final bookingAlerts = context.read<MasterBookingAlertController>();
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
      await FirebaseMessagingService(
        onToken: (token) async {
          devices.onToken(token);
        },
        onMessage: (message, {required bool openedFromTap}) {
          final notification = message.notification;
          if (!auth.isSignedIn) return;
          final isChat =
              message.data['sender_type'] == 'admin' &&
              message.data['conversation_id'] != null;
          if (isChat) {
            unawaited(unread.refresh());
            final conversationId = int.tryParse(
              '${message.data['conversation_id']}',
            );
            final messageId = int.tryParse('${message.data['message_id']}');
            if (!SupportChatScreen.isOpen &&
                conversationId != null &&
                messageId != null) {
              unawaited(
                chat.delivered(conversationId, messageId).catchError((_) {}),
              );
            }
            if (openedFromTap) {
              _chatPushPending = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _openChatPushIfReady();
              });
            }
          }
          if (message.data['type'] == 'earlier_slot' &&
              !auth.isMaster &&
              openedFromTap) {
            _earlierOfferPushPending = Map<String, dynamic>.from(message.data);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _openEarlierOfferIfReady(),
            );
          }
          if (notification == null) return;
          notifications.add(
            title: notification.title ?? 'KÖMEKÇI',
            body: notification.body ?? '',
            data: message.data,
          );
          if (isChat) return;
          if (auth.isMaster) {
            final alert = MasterBookingAlert.fromPush(
              id:
                  message.messageId ??
                  '${message.data['notification_id'] ?? message.data['appointment_id'] ?? DateTime.now().microsecondsSinceEpoch}',
              title: notification.title ?? '',
              body: notification.body ?? '',
              data: message.data,
            );
            if (alert != null) {
              bookingAlerts.show(alert, force: openedFromTap);
              unawaited(masterBookings.refresh());
            }
          } else {
            unawaited(bookings.load());
          }
        },
      ).initialize();
      await AnalyticsService(FirebaseAnalytics.instance).screen('splash');
    } catch (error) {
      debugPrint('Firebase bootstrap failed: $error');
    }
  }
}
