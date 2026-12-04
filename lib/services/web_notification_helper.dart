import 'web_notification_stub.dart'
    if (dart.library.html) 'web_notification_web.dart';

class WebNotificationHelper {
  static String getPermissionStatus() {
    return getWebNotificationPermissionImpl();
  }

  static String? getLastError() {
    return getLastWebNotificationErrorImpl();
  }

  static Future<String> requestPermission() async {
    return await requestWebNotificationPermissionImpl();
  }

  static Future<bool> showNotification(String title, String body) async {
    return await showWebNotificationImpl(title, body);
  }

  static void scheduleNotification(
      String id, String title, String body, DateTime triggerTime) {
    scheduleWebNotificationImpl(id, title, body, triggerTime);
  }

  static void cancelNotification(String id) {
    cancelWebNotificationImpl(id);
  }

  static int getScheduledCount() {
    return getScheduledWebNotificationCountImpl();
  }
}
