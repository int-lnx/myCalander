// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:js_util' as js_util;
import 'dart:async';

class _ScheduledWebNotif {
  final String id;
  final String title;
  final String body;
  final DateTime triggerTime;

  _ScheduledWebNotif({
    required this.id,
    required this.title,
    required this.body,
    required this.triggerTime,
  });
}

// Aktif Timer referansları
final Map<String, Timer> _activeWebTimers = {};

// Bekleyen tüm bildirim kayıtları (uzak tarihliler dahil)
final Map<String, _ScheduledWebNotif> _scheduledNotifications = {};

// Bu oturumda zaten gösterilmiş olan bildirimler (mükerrer patlamayı önler)
final Set<String> _deliveredNotificationIds = {};

// Son bildirim hatası (tanı amaçlı)
String? _lastNotificationError;

// 32-bit setTimeout sınırına takılmadan uzun vadeli kontrolleri yapan periyodik zamanlayıcı
Timer? _periodicCheckTimer;
bool _lifecycleListenersAttached = false;

// JavaScript setTimeout 32-bit işaretli tamsayı sınırı: 2.147.483.647 ms ≈ 24.8 gün.
const int _maxSafeTimeoutMs = 1728000000; // 20 gün (ms)

void _ensureLifecycleListeners() {
  if (_lifecycleListenersAttached) return;
  _lifecycleListenersAttached = true;
  try {
    html.document.onVisibilityChange.listen((_) {
      if (html.document.visibilityState == 'visible') {
        _checkPendingNotifications();
      }
    });
    html.window.onFocus.listen((_) {
      _checkPendingNotifications();
    });
  } catch (_) {}
}

void _ensurePeriodicChecker() {
  _ensureLifecycleListeners();
  if (_periodicCheckTimer != null && _periodicCheckTimer!.isActive) return;
  _periodicCheckTimer = Timer.periodic(const Duration(seconds: 20), (_) {
    _checkPendingNotifications();
  });
}

void _checkPendingNotifications() {
  final now = DateTime.now();
  final List<String> toDeliver = [];

  _scheduledNotifications.forEach((id, notif) {
    if (_deliveredNotificationIds.contains(id)) return;

    final diff = notif.triggerTime.difference(now);
    // Vakti gelmiş bildirimler (son 15 dakika içinde olmalı — uyku/arka plan gecikmelerini yakalar)
    if (diff.isNegative && diff.inMinutes.abs() <= 15) {
      toDeliver.add(id);
    } else if (!diff.isNegative &&
        diff.inMilliseconds <= _maxSafeTimeoutMs &&
        !_activeWebTimers.containsKey(id)) {
      _setSafeTimer(notif);
    }
  });

  for (final id in toDeliver) {
    final notif = _scheduledNotifications[id];
    if (notif != null) {
      _deliverNotification(notif);
    }
  }
}

void _setSafeTimer(_ScheduledWebNotif notif) {
  _activeWebTimers[notif.id]?.cancel();
  final now = DateTime.now();
  final diff = notif.triggerTime.difference(now);

  if (diff.isNegative) return;
  if (diff.inMilliseconds > _maxSafeTimeoutMs) {
    return;
  }

  final delay =
      diff.inMilliseconds < 500 ? const Duration(milliseconds: 500) : diff;

  final timer = Timer(delay, () {
    _deliverNotification(notif);
  });
  _activeWebTimers[notif.id] = timer;
}

void _deliverNotification(_ScheduledWebNotif notif) {
  if (_deliveredNotificationIds.contains(notif.id)) return;
  _deliveredNotificationIds.add(notif.id);

  _activeWebTimers[notif.id]?.cancel();
  _activeWebTimers.remove(notif.id);
  _scheduledNotifications.remove(notif.id);

  showWebNotificationImpl(notif.title, notif.body);
}

String getWebNotificationPermissionImpl() {
  try {
    if (!html.Notification.supported) return 'unsupported';
    return html.Notification.permission ?? 'default';
  } catch (_) {
    return 'unsupported';
  }
}

String? getLastWebNotificationErrorImpl() => _lastNotificationError;

Future<String> requestWebNotificationPermissionImpl() async {
  try {
    if (!html.Notification.supported) return 'unsupported';
    if (html.Notification.permission != 'granted') {
      return await html.Notification.requestPermission();
    }
    return html.Notification.permission ?? 'granted';
  } catch (_) {
    return 'denied';
  }
}

Future<bool> showWebNotificationImpl(String title, String body) async {
  _lastNotificationError = null;
  try {
    if (js_util.hasProperty(html.window, '__myPlanShowNotification')) {
      final promise = js_util.callMethod(
        html.window,
        '__myPlanShowNotification',
        [title, body],
      );
      final result = await js_util
          .promiseToFuture<dynamic>(promise)
          .timeout(const Duration(seconds: 8));
      final resStr = result?.toString() ?? '';
      if (resStr == 'OK') {
        return true;
      }
      _lastNotificationError = resStr.isNotEmpty ? resStr : 'Bilinmeyen hata';
      return false;
    }

    // Fallback (index.html eski önbellekteyse)
    if (!html.Notification.supported) {
      _lastNotificationError = 'Tarayıcı bildirimleri desteklemiyor';
      return false;
    }
    if (html.Notification.permission != 'granted') {
      final perm = await html.Notification.requestPermission();
      if (perm != 'granted') {
        _lastNotificationError = 'İzin verilmedi ($perm)';
        return false;
      }
    }

    final sw = html.window.navigator.serviceWorker;
    if (sw != null) {
      try {
        await sw.register('notif_sw.js');
        final reg = await sw.ready.timeout(const Duration(seconds: 5));
        await reg.showNotification(title, {
          'body': body,
          'icon': 'icons/Icon-192.png',
          'badge': 'icons/Icon-192.png',
        });
        return true;
      } catch (e) {
        _lastNotificationError = 'SW hatası: $e';
      }
    }

    html.Notification(title, body: body, icon: 'icons/Icon-192.png');
    return true;
  } catch (e) {
    _lastNotificationError = e.toString();
    return false;
  }
}

void scheduleWebNotificationImpl(
    String id, String title, String body, DateTime triggerTime) {
  _ensurePeriodicChecker();

  if (_deliveredNotificationIds.contains(id)) {
    return;
  }

  cancelWebNotificationImpl(id);

  final now = DateTime.now();
  final difference = triggerTime.difference(now);

  if (difference.inSeconds < -10) {
    return;
  }

  final notif = _ScheduledWebNotif(
    id: id,
    title: title,
    body: body,
    triggerTime: triggerTime,
  );
  _scheduledNotifications[id] = notif;

  if (difference.inMilliseconds <= _maxSafeTimeoutMs) {
    _setSafeTimer(notif);
  }
}

void cancelWebNotificationImpl(String id) {
  if (_activeWebTimers.containsKey(id)) {
    _activeWebTimers[id]?.cancel();
    _activeWebTimers.remove(id);
  }
  _scheduledNotifications.remove(id);
}

int getScheduledWebNotificationCountImpl() => _scheduledNotifications.length;
