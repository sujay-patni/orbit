import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:orbit/core/platform/orbit_platform.dart';

/// One channel per feature. A feature that notifies adds one
/// value here and a matching enum entry on Android. Users can mute each channel in system settings.
enum OrbitNotificationChannel {
  /// F1: payments to review.
  capture,

  /// F3: budget alerts.
  budgets,

  /// F11: agent access.
  agent;

  String get native => name.toUpperCase();
}

/// Whether a channel can post now, in the order a feature's toggle explains it.
enum NotificationStatus {
  allowed,

  /// Android 13+: ask with [OrbitNotifications.requestPermission] from the feature's "turn on" toggle.
  permissionNeeded,

  /// All of Orbit's notifications are off in system settings.
  appBlocked,

  /// This channel is off in system settings.
  channelBlocked,

  /// Not Android (tests, desktop).
  unavailable,
}

/// A tap on an Orbit notification, waiting to be opened behind the lock.
class NotificationTap {
  const NotificationTap(this.id, this.channel, this.route);
  final String id;
  final OrbitNotificationChannel channel;

  /// The route to open, or null for "just open Orbit".
  final String? route;

  static NotificationTap? parse(Map<Object?, Object?>? value) {
    if (value == null) return null;
    final id = value['id'], channel = value['channel'], route = value['route'];
    final c = OrbitNotificationChannel.values.where((v) => v.native == channel).firstOrNull;
    if (id is! String || id.isEmpty || c == null || route is! String) {
      return null;
    }
    if (route.isNotEmpty && !OrbitNotifications.isRoute(route)) return null;
    return NotificationTap(id, c, route.isEmpty ? null : route);
  }
}

/// Taps the app shell opens (an interface so widget tests can fake it).
abstract interface class NotificationTaps {
  Stream<void> get changes;
  Future<NotificationTap?> peek();
  Future<void> acknowledge(String id);
}

/// Orbit's notifications, reached as `OrbitPlatform.notifications`. Native Android services that run while Orbit
/// is closed call `app.orbit.notify.OrbitNotifier` directly; both share the channels and the rules:
/// - `POST_NOTIFICATIONS` is asked only from a feature's "turn on" toggle ([requestPermission]); if it is
///   refused, the toggle stays off with a plain explanation. Nothing asks at startup.
/// - Text never carries amounts, account numbers or names ("3 payments to review"); [post] refuses
///   money-like text. The lock screen shows only "Orbit".
/// - A tap opens [route] inside Orbit, behind the app lock.
class OrbitNotifications implements NotificationTaps {
  const OrbitNotifications() : _android = null;

  @visibleForTesting
  // A named parameter cannot be a private initializing formal.
  const OrbitNotifications.forTesting({required bool android})
    // ignore: prefer_initializing_formals
    : _android = android;

  final bool? _android;
  bool get _isAndroid => _android ?? Platform.isAndroid;

  static final _money = RegExp(
    r'(₹|\bRs\.?|\bINR\b|\$|€|£)|\d[\d,]*[.,]\d',
    caseSensitive: false,
  );
  static final _route = RegExp(
    r'^[a-z0-9_\-]+(/[A-Za-z0-9_\-]+)*(\?[A-Za-z0-9_\-=&]*)?$',
  );

  /// No currency marker and no grouped or decimal number; plain counts are fine.
  static bool isSafeText(String text) => text.length <= 200 && !_money.hasMatch(text);

  /// An in-app route name such as `capture/inbox` (no scheme, no leading slash).
  static bool isRoute(String value) => value.length <= 200 && _route.hasMatch(value);

  /// Shows or replaces notification [key] on [channel]. False (nothing shown) when it cannot post now.
  Future<bool> post(
    OrbitNotificationChannel channel, {
    required String key,
    required String title,
    required String text,
    String? route,
  }) async {
    if (!isSafeText(title) || !isSafeText(text)) {
      throw ArgumentError('Notification text must not contain amounts');
    }
    if (route != null && !isRoute(route)) {
      throw ArgumentError.value(route, 'route', 'Not an Orbit route');
    }
    if (key.isEmpty || key.length > 100) {
      throw ArgumentError.value(key, 'key', 'Bad notification key');
    }
    if (!_isAndroid) return false;
    return await OrbitPlatform.channel.invokeMethod<bool>('notifyPost', {
          'channel': channel.native,
          'key': key,
          'title': title,
          'text': text,
          'route': route,
        }) ??
        false;
  }

  Future<void> cancel(OrbitNotificationChannel channel, String key) async {
    if (_isAndroid) {
      await OrbitPlatform.channel.invokeMethod<void>('notifyCancel', {
        'channel': channel.native,
        'key': key,
      });
    }
  }

  Future<NotificationStatus> status(OrbitNotificationChannel channel) async {
    if (!_isAndroid) return NotificationStatus.unavailable;
    final s = await OrbitPlatform.channel.invokeMethod<String>('notifyStatus', {
      'channel': channel.native,
    });
    return switch (s) {
      'ALLOWED' => NotificationStatus.allowed,
      'PERMISSION_NEEDED' => NotificationStatus.permissionNeeded,
      'APP_BLOCKED' => NotificationStatus.appBlocked,
      'CHANNEL_BLOCKED' => NotificationStatus.channelBlocked,
      _ => NotificationStatus.unavailable,
    };
  }

  /// Asks for `POST_NOTIFICATIONS` (Android 13+). Call only from a feature's "turn on" toggle.
  Future<bool> requestPermission() async =>
      _isAndroid &&
      (await OrbitPlatform.channel.invokeMethod<bool>(
            'notifyRequestPermission',
          ) ??
          false);

  /// System notification settings for [channel], or for all of Orbit.
  Future<void> openSettings([OrbitNotificationChannel? channel]) async {
    if (_isAndroid) {
      await OrbitPlatform.channel.invokeMethod<void>('notifyOpenSettings', {
        'channel': channel?.native,
      });
    }
  }

  @override
  Stream<void> get changes => OrbitPlatform.events.where((c) => c.method == 'notificationTap').map((_) {});

  @override
  Future<NotificationTap?> peek() async => _isAndroid
      ? NotificationTap.parse(
          await OrbitPlatform.channel.invokeMapMethod<Object?, Object?>(
            'peekNotificationTap',
          ),
        )
      : null;

  @override
  Future<void> acknowledge(String id) async {
    if (_isAndroid) {
      await OrbitPlatform.channel.invokeMethod<void>('ackNotificationTap', {
        'id': id,
      });
    }
  }
}
