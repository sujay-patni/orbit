import 'package:orbit/core/routing/routes.dart';
import 'package:orbit/features/capture/presentation/capture_find_sources_screen.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';
import 'package:orbit/features/capture/presentation/capture_sms_scan_screen.dart';
import 'package:orbit/features/capture/presentation/capture_teach_screen.dart';
import 'package:orbit/features/capture/presentation/capture_unread_screen.dart';

/// F1 routes (R1 ruling 5: own registry file, one spread line in app/routes.dart). The More tile is F9's.
final Map<String, OrbitPageBuilder> captureRoutes = {
  'capture': (context, route) => const CaptureInboxScreen(),
  'capture/unread': (context, route) => const CaptureUnreadScreen(),
  'capture/setup': (context, route) => const CaptureSetupScreen(),
  'capture/sms-scan': (context, route) => const CaptureSmsScanScreen(),
  'capture/find-senders': (context, route) => const CaptureFindSendersScreen(),
  'capture/add-app': (context, route) => const CaptureAddAppScreen(),
  'capture/teach/{id}': (context, route) => CaptureTeachScreen(eventId: route.params['id']!),
};
