import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:intl/intl_standalone.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:waterflyiii/app.dart';
import 'package:waterflyiii/notifications/debug/notification_debug_tools.dart';

void main() => runWaterflyApp();

Future<void> runWaterflyApp({
  NotificationDebugToolsFactory? notificationDebugToolsFactory,
}) async {
  Logger.root.level = kDebugMode ? Level.ALL : Level.INFO;
  Logger.root.onRecord.listen((LogRecord record) {
    developer.log(
      record.message,
      time: record.time,
      sequenceNumber: record.sequenceNumber,
      level: record.level.value,
      name: record.loggerName,
      zone: record.zone,
      error: record.error,
      stackTrace: record.stackTrace,
    );
  });
  tz.initializeTimeZones();
  Intl.defaultLocale = await findSystemLocale();
  await initializeDateFormatting();
  if (kReleaseMode) {
    // The default release-mode error widget is an opaque grey box that covers
    // all remaining space, so a single broken list item hides everything
    // below it. Show a compact notice instead, which keeps the rest of the
    // page usable and makes the problem identifiable.
    ErrorWidget.builder = (FlutterErrorDetails details) =>
        ReleaseErrorNotice(message: details.exceptionAsString());
  }
  return runApp(
    WaterflyApp(notificationDebugToolsFactory: notificationDebugToolsFactory),
  );
}

/// Small inline replacement for the release-mode error box.
class ReleaseErrorNotice extends StatelessWidget {
  const ReleaseErrorNotice({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final String text = message.length > 240
        ? "${message.substring(0, 240)}…"
        : message;
    return Directionality(
      textDirection: .ltr,
      child: Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0x14FF0000),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x55FF0000)),
        ),
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFFB00020), fontSize: 11),
        ),
      ),
    );
  }
}
