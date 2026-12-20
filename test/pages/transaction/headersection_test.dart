import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' as intl;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/transaction/headersection.dart';
import 'package:waterflyiii/pages/transaction/state.dart';
import 'package:waterflyiii/theme.dart';

import '../../fakes/timezonehandler.dart';

class _FakeService extends FireflyService {
  _FakeService() {
    defaultCurrency = const CurrencyRead(
      type: "currencies",
      id: "1",
      attributes: CurrencyProperties(
        code: "USD",
        name: "US Dollar",
        symbol: r"$",
        decimalPlaces: 2,
      ),
    );
    tzHandler = FakeTimeZoneHandler();
  }
}

TransactionState _makeTx() {
  final TransactionState tx = TransactionState(
    const CurrencyRead(
      type: "currencies",
      id: "1",
      attributes: CurrencyProperties(
        code: "USD",
        name: "US Dollar",
        symbol: r"$",
        decimalPlaces: 2,
      ),
    ),
  );
  // A header section always operates on at least one split.
  tx.splitAdd();
  tx.date = tz.TZDateTime(tz.UTC, 2026, 12, 1, 8, 30);
  return tx;
}

Future<void> _pumpHeader(WidgetTester tester, TransactionState tx) async {
  final _FakeService service = _FakeService();
  addTearDown(() {
    service.dispose();
    tx.dispose();
  });

  await tester.pumpWidget(
    ChangeNotifierProvider<FireflyService>.value(
      value: service,
      child: MaterialApp(
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        locale: const Locale('en'),
        theme: ThemeData(
          extensions: const <ThemeExtension<dynamic>>[
            TransactionColors(
              positiveColor: Colors.green,
              negativeColor: Colors.red,
              transferColor: Colors.blue,
              neutralColor: Colors.grey,
            ),
          ],
        ),
        home: Scaffold(
          body: TransactionHeaderSection(
            tx: tx,
            totalAmountTC: tx.totalAmountTC,
            totalAmountFN: tx.totalAmountFN,
            saving: false,
            readOnly: false,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Etc/UTC'));
  });

  testWidgets('shows the formatted date and time', (
    WidgetTester tester,
  ) async {
    final TransactionState tx = _makeTx();
    await _pumpHeader(tester, tx);

    expect(find.text(intl.DateFormat.yMMMd().format(tx.date)), findsOneWidget);
    expect(find.text(intl.DateFormat.Hm().format(tx.date)), findsOneWidget);
  });

  testWidgets('updates the visible date/time when the state date changes', (
    WidgetTester tester,
  ) async {
    final TransactionState tx = _makeTx();
    await _pumpHeader(tester, tx);

    final String oldDate = intl.DateFormat.yMMMd().format(tx.date);
    final String oldTime = intl.DateFormat.Hm().format(tx.date);
    expect(find.text(oldDate), findsOneWidget);
    expect(find.text(oldTime), findsOneWidget);

    // Change the date through the state setter. This rewrites dateTC/timeTC
    // and notifies; the row's ValueListenableBuilder must pick it up without
    // any parent setState.
    tx.date = tz.TZDateTime(tz.UTC, 2026, 12, 25, 23, 59);
    await tester.pump();

    final String newDate = intl.DateFormat.yMMMd().format(tx.date);
    final String newTime = intl.DateFormat.Hm().format(tx.date);
    expect(find.text(newDate), findsOneWidget);
    expect(find.text(newTime), findsOneWidget);
    expect(find.text(oldDate), findsNothing);
    expect(find.text(oldTime), findsNothing);
  });
}
