import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:waterflyiii/auth.dart';
import 'package:waterflyiii/generated/l10n/app_localizations.dart';
import 'package:waterflyiii/generated/swagger_fireflyiii_api/firefly_iii.swagger.dart';
import 'package:waterflyiii/pages/home/transactions.dart';
import 'package:waterflyiii/pages/home/transactions/filter.dart';
import 'package:waterflyiii/settings.dart';
import 'package:waterflyiii/stock.dart';
import 'package:waterflyiii/theme.dart';
import 'package:waterflyiii/timezonehandler.dart';

class _FakeTZ implements TimeZoneHandler {
  @override
  tz.TZDateTime sNow() => tz.TZDateTime.now(tz.UTC);

  @override
  tz.TZDateTime sTime(DateTime t) => tz.TZDateTime.from(t, tz.UTC);

  @override
  tz.TZDateTime newTXTime() => tz.TZDateTime.now(tz.UTC);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStock extends TransStock {
  _FakeStock(super.api);

  List<TransactionRead> items = <TransactionRead>[];

  @override
  Future<TransStockRead> getAccount({
    String? xTraceId,
    required String id,
    int? page,
    int? limit,
    String? start,
    String? end,
    TransactionTypeFilter? type,
  }) async {
    return TransStockRead(
      items,
      Meta$Pagination(
        currentPage: 1,
        totalPages: 1,
        total: items.length,
        perPage: 50,
        count: items.length,
      ),
    );
  }
}

class _FakeService extends FireflyService {
  _FakeService(this._api, this._stock);

  final FireflyIii _api;
  final _FakeStock _stock;

  @override
  FireflyIii get api => _api;

  @override
  TransStock? get transStock => _stock;
}

const String accId = "12";

TransactionSplit _split({
  TransactionTypeProperty type = TransactionTypeProperty.withdrawal,
  String amount = "8.42",
  String description = "测试",
  String? category,
  String? sourceId = accId,
  String? sourceName = "中信银行信用卡",
  String? destinationId = "3",
  String? destinationName = "Cash account",
  AccountTypeProperty? sourceType,
  AccountTypeProperty? destinationType,
  String? pcAmount,
  String? foreignAmount,
  String? foreignCurrencySymbol,
  String? foreignCurrencyCode,
  String? sourceBalanceAfter,
  String? destinationBalanceAfter,
  String? notes,
  List<String>? tags,
  bool? reconciled,
}) {
  return TransactionSplit(
    type: type,
    date: DateTime.parse("2026-11-24T12:00:00+08:00"),
    amount: amount,
    description: description,
    pcAmount: pcAmount ?? amount,
    currencyId: "23",
    currencyCode: "CNY",
    currencySymbol: "¥",
    currencyName: "Chinese Yuan",
    currencyDecimalPlaces: 2,
    sourceId: sourceId,
    sourceName: sourceName,
    sourceType: sourceType,
    destinationId: destinationId,
    destinationName: destinationName,
    destinationType: destinationType,
    categoryName: category,
    foreignAmount: foreignAmount,
    foreignCurrencySymbol: foreignCurrencySymbol,
    foreignCurrencyCode: foreignCurrencyCode,
    foreignCurrencyId: foreignCurrencySymbol != null ? "1" : null,
    sourceBalanceAfter: sourceBalanceAfter,
    destinationBalanceAfter: destinationBalanceAfter,
    notes: notes,
    tags: tags,
    reconciled: reconciled,
  );
}

TransactionRead _tx(String id, List<TransactionSplit> splits) {
  return TransactionRead(
    type: "transactions",
    id: id,
    attributes: Transaction(transactions: splits),
    links: const ObjectLink(),
  );
}

Future<Object?> _pumpPage(
  WidgetTester tester,
  List<TransactionRead> items, {
  ShortAccountTypeProperty accType = ShortAccountTypeProperty.asset,
}) async {
  final FireflyIii api = FireflyIii.create(
    baseUrl: Uri.parse('https://example.invalid/api'),
  );
  final _FakeStock stock = _FakeStock(api);
  final _FakeService service = _FakeService(api, stock);
  service.tzHandler = _FakeTZ();
  service.defaultCurrency = const CurrencyRead(
    id: "23",
    type: "currencies",
    attributes: CurrencyProperties(
      code: "CNY",
      name: "Chinese Yuan",
      symbol: "¥",
      decimalPlaces: 2,
    ),
  );

  final AccountRead account = AccountRead(
    type: "accounts",
    id: accId,
    attributes: AccountProperties(
      name: "中信银行信用卡",
      type: accType,
      currencyId: "23",
      currencyCode: "CNY",
      currencySymbol: "¥",
      currencyName: "Chinese Yuan",
      currencyDecimalPlaces: 2,
      currentBalance: "-259.18",
    ),
  );

  stock.items = items;
  final SettingsProvider settings = SettingsProvider();
  addTearDown(() {
    api.client.dispose();
    service.dispose();
    settings.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: <SingleChildWidget>[
        ChangeNotifierProvider<FireflyService>.value(value: service),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ],
      child: MaterialApp(
        localizationsDelegates: <LocalizationsDelegate<dynamic>>[
          S.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: S.supportedLocales,
        locale: const Locale('zh'),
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
          body: HomeTransactions(filters: TransactionFilters(account: account)),
        ),
      ),
    ),
  );

  await tester.pumpAndSettle();
  return tester.takeException();
}

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Etc/UTC'));
  });

  final Map<String, List<TransactionRead>> cases =
      <String, List<TransactionRead>>{
        "simple withdrawals": <TransactionRead>[
          _tx("1", <TransactionSplit>[_split(sourceBalanceAfter: "-280.60")]),
          _tx("2", <TransactionSplit>[_split(amount: "13.00")]),
        ],
        "transfer out": <TransactionRead>[
          _tx("3", <TransactionSplit>[
            _split(
              type: TransactionTypeProperty.transfer,
              amount: "50.00",
              destinationId: "5",
              destinationName: "支付宝",
            ),
          ]),
        ],
        "transfer in": <TransactionRead>[
          _tx("4", <TransactionSplit>[
            _split(
              type: TransactionTypeProperty.transfer,
              amount: "50.00",
              sourceId: "5",
              sourceName: "支付宝",
              destinationId: accId,
              destinationName: "中信银行信用卡",
            ),
          ]),
        ],
        "deposit": <TransactionRead>[
          _tx("5", <TransactionSplit>[
            _split(
              type: TransactionTypeProperty.deposit,
              sourceId: "5",
              sourceName: "工资",
              destinationId: accId,
              destinationName: "中信银行信用卡",
            ),
          ]),
        ],
        "opening balance": <TransactionRead>[
          _tx("6", <TransactionSplit>[
            _split(
              type: TransactionTypeProperty.openingBalance,
              description: "Opening balance",
              sourceName: null,
              destinationName: "中信银行信用卡",
            ),
          ]),
        ],
        "reconciliation": <TransactionRead>[
          _tx("7", <TransactionSplit>[
            _split(
              type: TransactionTypeProperty.reconciliation,
              sourceName: "Reconciliation account",
              sourceType: AccountTypeProperty.reconciliationAccount,
              destinationName: "中信银行信用卡",
            ),
          ]),
        ],
        "null names": <TransactionRead>[
          _tx("8", <TransactionSplit>[
            _split(sourceName: null, destinationName: null),
          ]),
        ],
        "foreign currency": <TransactionRead>[
          _tx("9", <TransactionSplit>[
            _split(
              foreignAmount: "1.15",
              foreignCurrencySymbol: r"$",
              foreignCurrencyCode: "USD",
            ),
          ]),
        ],
        "empty pc amount": <TransactionRead>[
          _tx("10", <TransactionSplit>[_split(pcAmount: "")]),
        ],
        "tags notes": <TransactionRead>[
          _tx("11", <TransactionSplit>[
            _split(
              tags: <String>["信用卡", "餐饮"],
              notes: "一条备注",
              reconciled: true,
              category: "餐饮美食",
            ),
          ]),
        ],
        "multiple splits": <TransactionRead>[
          _tx("12", <TransactionSplit>[
            _split(sourceName: "A", destinationName: "B"),
            _split(sourceName: "C", destinationName: "D", category: "其它"),
          ]),
        ],
      };

  for (final MapEntry<String, List<TransactionRead>> entry in cases.entries) {
    testWidgets("renders account transactions: ${entry.key}", (
      WidgetTester tester,
    ) async {
      final Object? ex = await _pumpPage(tester, entry.value);
      expect(ex, isNull);
      // The transaction row and the summary footer must both be built, so a
      // single odd transaction cannot hide the rest of the page.
      expect(find.byType(ListTile), findsWidgets);
      expect(find.byType(Table), findsOneWidget);
    });
  }
}
