import 'dart:async';

String getWebNotificationPermissionImpl() => 'unsupported';

String? getLastWebNotificationErrorImpl() => null;

Future<String> requestWebNotificationPermissionImpl() async => 'unsupported';

Future<bool> showWebNotificationImpl(String title, String body) async => false;

void scheduleWebNotificationImpl(
    String id, String title, String body, DateTime triggerTime) {
  // Stub
}

void cancelWebNotificationImpl(String id) {
  // Stub
}

int getScheduledWebNotificationCountImpl() => 0;
