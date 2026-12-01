import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:haseela/database.dart';
import 'package:haseela/design.dart';
import 'package:haseela/domain.dart';
import 'package:haseela/forms.dart';
import 'package:haseela/main.dart';
import 'package:haseela/screens.dart';
import 'package:haseela/store.dart';
import 'package:haseela/finance.dart';
import 'package:haseela/home.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _DelayedSaveStore extends AppStore {
  _DelayedSaveStore(super.database);

  final finishSave = Completer<void>();

  @override
  Future<T> mutate<T>(Future<T> Function() action) async {
    final result = await super.mutate(action);
    await finishSave.future;
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppDatabase db;
  late AppStore store;
  setUpAll(() async {
    sqfliteFfiInit();
    final font = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('haseela_ui_');
    db = await AppDatabase.open(
      path: '${dir.path}/ui.db',
      factory: databaseFactoryFfi,
    );
    await db.db.delete('products');
    store = AppStore(db);
    await store.load();
  });
  tearDown(() async {
    store.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });
  Future<void> seed() async {
    final a = await db.saveAccount('طلبات سبتمبر');
    final b = await db.saveAccount('دفعة أمازون');
    final p = await db.saveProduct('AirPods Pro', 55000);
    await db.saveProduct('عطر روز بلَش', 32000);
    await db.saveOrder(
      accountId: a,
      productId: p,
      productName: 'AirPods Pro',
      quantity: 2,
      purchase: 40000,
      sale: 55000,
      status: OrderStatus.pending,
    );
    await db.saveOrder(
      accountId: a,
      productId: null,
      productName: 'حقيبة ليلك',
      quantity: 3,
      purchase: 30000,
      sale: 45000,
      status: OrderStatus.arrived,
    );
    await db.saveOrder(
      accountId: b,
      productId: null,
      productName: 'ساعة روز',
      quantity: 3,
      purchase: 35000,
      sale: 50000,
      status: OrderStatus.cancelled,
    );
    await store.load();
  }

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
    }
    await tester.pumpAndSettle(
      const Duration(milliseconds: 50),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 2),
    );
  }

  Future<void> confirmProducts(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_picker_products')));
    await flush(tester);
  }

  Future<void> launch(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: HaseelaApp(store: store),
          ),
        ),
      ),
    );
    await flush(tester);
  }

  Future<void> screenshot(WidgetTester tester, String name) async {
    final oldShadows = debugDisableShadows;
    debugDisableShadows = false;
    await tester.pump();
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = Directory('artifacts/screenshots');
      await out.create(recursive: true);
      await File(
        '${out.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    debugDisableShadows = oldShadows;
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'closed accounts move immediately between lists and reopen from card, details and form',
    (tester) async {
      late int accountId;
      await tester.runAsync(() async {
        accountId = await db.saveAccount('حساب محفوظ');
        await db.saveOrder(
          accountId: accountId,
          productId: null,
          productName: 'طلب محفوظ',
          quantity: 2,
          purchase: 10000,
          sale: 15000,
          status: OrderStatus.arrived,
        );
        await db.saveReceipt(1000, 'أرباح محفوظة');
        await store.load();
      });
      await launch(tester);
      final menu = find.byTooltip('خيارات الحساب');
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<String>, 'إغلاق الحساب'),
      );
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsNothing);
      expect(store.report.orders, 1);
      expect(store.report.spent, 20000);
      expect(store.report.realizedProfit, 1000);
      await tester.tap(find.text('الحسابات').hitTestable());
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsNothing);
      await tester.tap(find.text('الرئيسية').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('closed_accounts')));
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsOneWidget);
      final reopen = find.byKey(ValueKey('reopen_account_$accountId'));
      await tester.ensureVisible(reopen);
      await tester.tap(reopen);
      await flush(tester);
      expect(find.text('لا توجد حسابات مغلقة'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsOneWidget);
      await tester.ensureVisible(find.text('حساب محفوظ'));
      await tester.tap(find.text('حساب محفوظ'));
      await flush(tester);
      await tester.tap(find.byTooltip('إغلاق الحساب'));
      await flush(tester);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.text('طلب محفوظ'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('closed_accounts')));
      await flush(tester);
      await tester.tap(find.text('حساب محفوظ'));
      await flush(tester);
      // Existing orders remain accessible and editable while the account is closed.
      await tester.tap(find.text('وصل').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<OrderStatus>, 'قيد الانتظار'),
      );
      await flush(tester);
      expect(store.report.pending, 1);
      await tester.tap(find.byTooltip('إعادة فتح الحساب'));
      await flush(tester);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await tester.tap(find.byTooltip('إغلاق الحساب'));
      await flush(tester);
      await tester.tap(find.byTooltip('تعديل الحساب'));
      await flush(tester);
      await tester.tap(find.byType(Switch));
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      expect(find.text('لا توجد حسابات مغلقة'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      expect(find.text('حساب محفوظ'), findsOneWidget);
      expect(store.report.orders, 1);
      expect(store.report.spent, 20000);
      expect(store.report.realizedProfit, 1000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'account created closed is archived and picker offers adding an open account',
    (tester) async {
      await launch(tester);
      await tester.tap(find.text('إضافة حساب').first);
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('account_name')),
        'من النموذج',
      );
      await tester.tap(find.byType(Switch));
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(find.text('من النموذج'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      expect(find.byType(AccountPicker), findsOneWidget);
      expect(find.text('من النموذج'), findsNothing);
      expect(
        find.byKey(const ValueKey('add_account_from_picker')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('closed_accounts')));
      await flush(tester);
      expect(find.text('من النموذج'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'closed archive renders light, dark and narrow large-text layouts',
    (tester) async {
      await tester.runAsync(() async {
        await db.saveAccount('riham@example.com', isClosed: true);
        await db.saveAccount(
          'حساب الطلبات المحفوظة مع اسم طويل لعرض جميع التفاصيل',
          isClosed: true,
        );
        await store.load();
      });
      await launch(tester);
      await screenshot(tester, 'home-closed-accounts');
      await tester.tap(find.byKey(const ValueKey('closed_accounts')));
      await flush(tester);
      await screenshot(tester, 'closed-accounts-light');
      await tester.runAsync(() => store.setTheme('dark'));
      await flush(tester);
      await screenshot(tester, 'closed-accounts-dark');
      await launch(tester, size: const Size(320, 640), scale: 1.8);
      expect(
        MediaQuery.textScalerOf(
          tester.element(find.text('حساباتك المحفوظة')),
        ).scale(10),
        18,
      );
      await screenshot(tester, 'closed-accounts-small-large-text');
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      await screenshot(tester, 'home-archive-small-large-text');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'dashboard, dark mode, products and account render without overflow',
    (tester) async {
      await tester.runAsync(seed);
      await launch(tester);
      expect(find.text('إجمالي المبلغ المنفق'), findsNothing);
      await screenshot(tester, 'home-light');
      await tester.tap(find.text('التقارير').hitTestable());
      await flush(tester);
      expect(find.text('2,750'), findsOneWidget);
      expect(find.text('750'), findsOneWidget);
      await screenshot(tester, 'reports-light');
      await tester.runAsync(() => store.setTheme('dark'));
      await flush(tester);
      await screenshot(tester, 'reports-dark');
      await tester.runAsync(() => store.setTheme('light'));
      await flush(tester);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      await screenshot(tester, 'products-light');
      await tester.tap(find.text('الحسابات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('طلبات سبتمبر').hitTestable());
      await flush(tester);
      await screenshot(tester, 'account-light');
      expect(find.byType(OrderTile).evaluate().length, greaterThan(0));
      await tester.tap(find.text('قيد الانتظار').hitTestable());
      await flush(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<OrderStatus>, 'وصل'));
      await flush(tester);
      expect(store.report.realizedProfit, 0);
      expect(store.report.pending, 0);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );
  testWidgets(
    'product and account creation, search, order pricing and cancellation',
    (tester) async {
      await launch(tester);
      expect(find.text('ابدئي بإضافة أول حساب ✨'), findsOneWidget);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('add_item')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('product_name')),
        'سماعة روز',
      );
      await tester.enterText(
        find.byKey(const ValueKey('product_price')),
        '٥٥٠٫٢٥',
      );
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(store.report.products, 1);
      await tester.enterText(find.byType(TextField).hitTestable(), 'غير موجود');
      await flush(tester);
      expect(find.text('لا توجد نتائج').hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField).hitTestable(), '');
      await flush(tester);
      await tester.tap(find.text('الحسابات').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('add_item')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('account_name')),
        'حسابي',
      );
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(store.report.accounts, 1);
      await tester.tap(find.text('حسابي').hitTestable());
      await flush(tester);
      await tester.tap(find.widgetWithText(FloatingActionButton, 'إضافة طلب'));
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات'));
      await flush(tester);
      await tester.tap(find.text('سماعة روز').hitTestable());
      await confirmProducts(tester);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('order_sale')))
            .controller!
            .text,
        '550.25',
      );
      await tester.enterText(find.byKey(const ValueKey('order_quantity')), '٢');
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '٤٠٠٫١٠',
      );
      // Scroll within the sheet so save stays reachable with long forms.
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.pumpAndSettle();
      await screenshot(tester, 'order-sheet');
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(store.report.orders, 1);
      expect(store.report.spent, 80020);
      expect(store.report.expectedProfit, 30030);
      await tester.tap(find.text('قيد الانتظار').hitTestable());
      await flush(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<OrderStatus>, 'ملغي'));
      await flush(tester);
      expect(store.report.refund, 80020);
      expect(store.report.expectedProfit, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );
  testWidgets(
    'small screen, large text, reduced motion and keyboard insets stay usable',
    (tester) async {
      await tester.runAsync(seed);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await launch(tester, size: const Size(320, 640), scale: 1.6);
      await screenshot(tester, 'small-large-text');
      await tester.tap(find.text('التقارير').hitTestable());
      await flush(tester);
      expect(find.byType(MoneyCounter).evaluate().isNotEmpty, true);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('add_item')));
      await flush(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      addTearDown(() => tester.view.viewInsets = FakeViewPadding.zero);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('product_name')),
        'منتج',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('product_price')));
      await tester.pumpAndSettle();
      await screenshot(tester, 'keyboard-small');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );
  testWidgets('10000-order list builds visible cards and scrolls lazily', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final a = await db.saveAccount('حساب كبير');
      await db.db.transaction((tx) async {
        final batch = tx.batch();
        for (var i = 1; i <= 10000; i++) {
          batch.insert('orders', {
            'account_id': a,
            'product_id': null,
            'product_name': 'منتج $i',
            'quantity': 1,
            'purchase': 10000,
            'sale': 15000,
            'status': 'pending',
            'created_at': 1000 + i,
            'updated_at': 1000 + i,
          });
        }
        await batch.commit(noResult: true);
      });
      await store.load();
    });
    await launch(tester);
    await tester.tap(find.text('الحسابات').hitTestable());
    await flush(tester);
    await tester.tap(find.text('حساب كبير').hitTestable());
    await flush(tester);
    expect(find.text('منتج 10000'), findsOneWidget);
    expect(find.byType(OrderTile).evaluate().length, lessThan(15));
    final scroll = find.byType(CustomScrollView).hitTestable();
    for (var i = 0; i < 6; i++) {
      await tester.drag(scroll, const Offset(0, -2200));
      await flush(tester);
    }
    expect(find.byType(OrderTile).evaluate().length, lessThan(15));
    expect(store.report.orders, 10000);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
  });

  testWidgets(
    'automatic and manual product order apply in the compact order picker',
    (tester) async {
      final priorityId = await tester.runAsync(() async {
        final account = await db.saveAccount('حساب للطلبات');
        var priority = 0;
        for (var i = 1; i <= 12; i++) {
          final id = await db.saveProduct('صنف رقم $i', 15000);
          if (i == 8) priority = id;
          if (i == 3) {
            await db.saveOrder(
              accountId: account,
              productId: id,
              productName: 'صنف رقم 3',
              quantity: 5,
              purchase: 0,
              sale: 15000,
              status: OrderStatus.pending,
            );
          }
        }
        await store.load();
        return priority;
      });
      await launch(tester, size: const Size(320, 640), scale: 1.4);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('reorder_products')));
      await flush(tester);
      final autoChip = find.byKey(const ValueKey('product_order_auto'));
      final manualChip = find.byKey(const ValueKey('product_order_manual'));
      final save = find.byKey(const ValueKey('save_product_order'));
      expect(tester.widget<ChoiceChip>(autoChip).selected, isTrue);
      await tester.tap(manualChip);
      await flush(tester);
      final top = find.byKey(ValueKey('move_product_to_top_$priorityId'));
      await tester.ensureVisible(top);
      await tester.tap(top);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await flush(tester);
      expect(
        (await tester.runAsync(() => db.products(limit: 1)))!.single.id,
        priorityId,
      );

      await tester.tap(find.text('الرئيسية').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      await tester.tap(find.text('حساب للطلبات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      final visible = find.descendant(
        of: find.byType(ProductPicker),
        matching: find.textContaining('صنف رقم').hitTestable(),
      );
      expect(visible.evaluate().length, greaterThanOrEqualTo(6));
      expect(tester.widget<Text>(visible.first).data, 'صنف رقم 8');

      await tester.binding.handlePopRoute();
      await flush(tester);
      await tester.binding.handlePopRoute();
      await flush(tester);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('reorder_products')));
      await flush(tester);
      expect(tester.widget<ChoiceChip>(manualChip).selected, isTrue);
      await tester.tap(autoChip);
      await flush(tester);
      await tester.tap(save);
      await flush(tester);
      await tester.tap(find.text('الرئيسية').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      await tester.tap(find.text('حساب للطلبات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      expect(tester.widget<Text>(visible.first).data, 'صنف رقم 3');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'starter products populate sale; add another product directly from order',
    (tester) async {
      await tester.runAsync(() async {
        for (final name in starterProductNames) {
          await db.saveProduct(name, 18500);
        }
        await db.saveAccount('طلباتي');
        await store.load();
      });
      await launch(tester);
      await tester.tap(find.text('الحسابات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('طلباتي').hitTestable());
      await flush(tester);
      await tester.tap(find.widgetWithText(FloatingActionButton, 'إضافة طلب'));
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات'));
      await flush(tester);
      expect(find.text(starterProductNames.first), findsOneWidget);
      expect(find.text(starterProductNames.last), findsOneWidget);
      await screenshot(tester, 'product-picker');
      await tester.tap(find.text(starterProductNames.first));
      await confirmProducts(tester);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('order_sale')))
            .controller!
            .text,
        '185.00',
      );
      await tester.tap(find.text(starterProductNames.first));
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('add_product_from_picker')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('product_name')),
        'منتج أضفته من الطلب',
      );
      await tester.enterText(
        find.byKey(const ValueKey('product_price')),
        '225.50',
      );
      final productSave = find.descendant(
        of: find.byType(ProductForm),
        matching: find.byKey(const ValueKey('save_form')),
      );
      await tester.ensureVisible(productSave);
      await tester.pumpAndSettle();
      await tester.tap(productSave);
      await flush(tester);
      expect(find.byType(ProductPicker), findsNothing);
      expect(find.text('منتج أضفته من الطلب'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('order_sale')))
            .controller!
            .text,
        '225.50',
      );
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '100',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(store.report.orders, 1);
      expect(store.report.products, 3);
      expect(store.report.expectedProfit, 12550);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );
  testWidgets(
    'long names and numeric fields remain fully visible on narrow screen',
    (tester) async {
      final longName = List.filled(10, 'منتج طويل').join(' ');
      await tester.runAsync(() async {
        await db.saveProduct(longName, maxMoney);
        await store.load();
      });
      await launch(tester, size: const Size(320, 640), scale: 1.8);
      await tester.tap(find.text('المنتجات').hitTestable());
      await flush(tester);
      final name = find.text(longName);
      expect(name, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(name).didExceedMaxLines,
        isFalse,
      );
      await screenshot(tester, 'long-product-name');
      final menu = find.byTooltip('خيارات المنتج');
      await tester.ensureVisible(menu);
      await tester.pumpAndSettle();
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعديل').hitTestable());
      await flush(tester);
      expect(find.text('سعر البيع الافتراضي'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('product_price')));
      await tester.pumpAndSettle();
      final edit = find.descendant(
        of: find.byKey(const ValueKey('product_price')),
        matching: find.byType(EditableText),
      );
      final editable = tester.state<EditableTextState>(edit).renderEditable;
      expect(editable.maxScrollExtent, lessThanOrEqualTo(1));
      await screenshot(tester, 'full-field-labels');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'email copy, quick recording, total pricing and remembered purchase fit without scrolling',
    (tester) async {
      late int accountId;
      await tester.runAsync(() async {
        accountId = await db.saveAccount('riham@example.com');
        final product = await db.saveProduct(starterProductNames.first, 18500);
        await db.saveOrder(
          accountId: accountId,
          productId: product,
          productName: starterProductNames.first,
          quantity: 1,
          purchase: 12500,
          sale: 18500,
          status: OrderStatus.pending,
        );
        await store.load();
      });
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await launch(tester);
      await tester.tap(find.byKey(ValueKey('copy_account_$accountId')));
      await flush(tester);
      expect(copied, 'riham@example.com');
      expect(find.byType(AccountPage), findsNothing);
      await screenshot(tester, 'home-recording');
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      expect(find.byType(AccountPicker), findsOneWidget);
      await tester.tap(find.text('riham@example.com').hitTestable());
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.text(starterProductNames.first).hitTestable());
      await confirmProducts(tester);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('order_purchase')))
            .controller!
            .text,
        '125.00',
      );
      final scroll = find.descendant(
        of: find.byKey(const ValueKey('order_fields_scroll')),
        matching: find.byType(Scrollable),
      );
      expect(
        tester.state<ScrollableState>(scroll.first).position.maxScrollExtent,
        lessThanOrEqualTo(1),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('save_form'))).bottom,
        lessThanOrEqualTo(844),
      );
      await tester.enterText(find.byKey(const ValueKey('order_quantity')), '٢');
      await tester.tap(find.byKey(const ValueKey('purchase_total_mode')));
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '٣٠٠',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('سعر الوحدة 150 ريال'), findsOneWidget);
      await screenshot(tester, 'order-compact-total');
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      final orders = (await tester.runAsync(() => db.orders(accountId)))!;
      expect(orders.first.quantity, 2);
      expect(orders.first.purchase, 15000);
      expect(orders.first.cost, 30000);
      await tester.tap(find.byKey(ValueKey('account_add_order_$accountId')));
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.text(starterProductNames.first).hitTestable());
      await confirmProducts(tester);
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('order_purchase')))
            .controller!
            .text,
        '150.00',
      );
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'record received profit and open compact refund and receipt journals from report',
    (tester) async {
      await tester.runAsync(() async {
        await seed();
        final account = (await db.accounts()).first;
        for (var i = 0; i < 8; i++) {
          await db.saveOrder(
            accountId: account.id,
            productId: null,
            productName: 'طلب ملغي رقم $i',
            quantity: 2,
            purchase: 17500,
            sale: 20000,
            status: OrderStatus.cancelled,
          );
        }
        await store.load();
      });
      await launch(tester);
      await tester.tap(find.text('التقارير').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('record_received_profit')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('received_profit_amount')),
        '١٠٠٫٢٥',
      );
      await tester.enterText(
        find.byKey(const ValueKey('received_profit_note')),
        'دفعة من المبيعات',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(store.report.realizedProfit, 10025);
      expect(store.report.expectedProfit, 64975);
      await tester.ensureVisible(
        find.byKey(const ValueKey('received_profit_report_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('received_profit_report_card')),
      );
      await flush(tester);
      expect(find.byType(ReceiptHistoryPage), findsOneWidget);
      expect(find.text('دفعة من المبيعات'), findsOneWidget);
      await screenshot(tester, 'received-profit-journal');
      await tester.tap(find.byTooltip('رجوع'));
      await flush(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('refund_report_card')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('refund_report_card')));
      await flush(tester);
      expect(find.byType(RefundHistoryPage), findsOneWidget);
      expect(find.text('طلب ملغي رقم 7'), findsOneWidget);
      final cards = find.descendant(
        of: find.byType(RefundHistoryPage),
        matching: find.byType(SurfaceCard),
      );
      expect(cards.evaluate().length, greaterThanOrEqualTo(6));
      expect(tester.getSize(cards.first).height, lessThanOrEqualTo(85));
      await screenshot(tester, 'refund-journal');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets('add side costs from home, then manage them from reports', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await launch(tester, size: const Size(320, 640), scale: 1.4);

    final addFromHome = find.byKey(const ValueKey('home_add_side_cost'));
    final amount = find.byKey(const ValueKey('side_cost_amount'));
    final note = find.byKey(const ValueKey('side_cost_note'));
    final save = find.byKey(const ValueKey('save_form'));

    await tester.tap(addFromHome);
    await flush(tester);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('أدخلي مبلغًا أكبر من صفر'), findsOneWidget);
    await tester.enterText(amount, '٢٥٫٠٥');
    await tester.tap(save);
    await flush(tester);
    expect(store.report.sideCosts, 2505);
    expect(store.report.spent, 277505);
    expect(store.report.expectedProfit, 72495);

    await tester.tap(find.text('التقارير').hitTestable());
    await flush(tester);
    final journal = find.byKey(const ValueKey('side_costs_report'));
    await tester.ensureVisible(journal);
    await tester.tap(journal);
    await flush(tester);
    expect(find.byType(SideCostsPage), findsOneWidget);
    expect(find.text('تكلفة جانبية'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add_side_cost_from_history')));
    await flush(tester);
    await tester.enterText(amount, '10');
    await tester.enterText(note, 'تغليف');
    await tester.tap(save);
    await flush(tester);
    expect(store.report.sideCosts, 3505);

    await tester.tap(find.text('تغليف'));
    await flush(tester);
    await tester.enterText(amount, '15');
    await tester.tap(save);
    await flush(tester);
    expect(store.report.sideCosts, 4005);

    await tester.tap(find.byTooltip('خيارات المبلغ').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('حذف'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
    await flush(tester);
    expect(find.text('تغليف'), findsNothing);
    expect(store.report.sideCosts, 2505);
    expect(store.report.expectedProfit, 72495);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
  });

  testWidgets(
    'expected profit card lets you set, edit and remove a named share',
    (tester) async {
      await tester.runAsync(seed);
      await launch(tester, size: const Size(320, 640), scale: 1.4);
      await tester.tap(find.text('التقارير').hitTestable());
      await flush(tester);

      final card = find.byKey(const ValueKey('expected_profit_report_card'));
      final name = find.byKey(const ValueKey('profit_share_name'));
      final rate = find.byKey(const ValueKey('profit_share_rate'));
      final save = find.byKey(const ValueKey('save_form'));
      Future<void> tapVisible(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
      }

      await tapVisible(find.text('تحديد حصة طرف ثالث'));
      await flush(tester);
      await tester.enterText(name, 'نور');
      await tester.enterText(rate, '٥٠٫٠١');
      await tapVisible(save);
      await tester.pumpAndSettle();
      expect(find.text('أدخلي نسبة أكبر من صفر وحتى 50٪'), findsOneWidget);

      await tester.enterText(rate, '٥٠');
      await tapVisible(save);
      await flush(tester);
      expect(store.report.expectedProfit, 37500);
      final shown = find.text('حصة نور (50٪): 375 ريال · تعديل');
      expect(shown, findsOneWidget);

      await tapVisible(shown);
      await flush(tester);
      expect(find.text('نور'), findsOneWidget);
      await tester.enterText(rate, '20');
      await tapVisible(save);
      await flush(tester);
      expect(store.report.expectedProfit, 60000);
      expect(
        find.descendant(of: card, matching: find.textContaining('150 ريال')),
        findsOneWidget,
      );

      await tapVisible(find.textContaining('150 ريال'));
      await flush(tester);
      await tapVisible(find.text('إزالة الحصة'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'إزالة'));
      await flush(tester);
      expect(store.report.expectedProfit, 75000);
      expect(find.text('تحديد حصة طرف ثالث'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets(
    'period report opens from Reports and filters by date or accounts',
    (tester) async {
      await tester.runAsync(() async {
        await seed();
        final legacy = await db.saveAccount('حساب قديم');
        final order = await db.saveOrder(
          accountId: legacy,
          productId: null,
          productName: 'صنف قبل 2020',
          quantity: 1,
          purchase: 300,
          sale: 500,
          status: OrderStatus.arrived,
        );
        final date = DateTime(2017, 11, 20).millisecondsSinceEpoch;
        for (final (table, id) in [('accounts', legacy), ('orders', order)]) {
          await db.db.update(
            table,
            {'created_at': date},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        await store.load();
      });
      await launch(tester, size: const Size(320, 640), scale: 1.4);
      await tester.tap(find.text('التقارير').hitTestable());
      await flush(tester);
      await tester.tap(find.byKey(const ValueKey('open_period_report')));
      await flush(tester);
      expect(find.text('تقرير الفترة'), findsOneWidget);
      final start = find.byKey(const ValueKey('period_start'));
      final end = find.byKey(const ValueKey('period_end'));
      final generate = find.byKey(const ValueKey('generate_period_report'));
      final total = find.descendant(
        of: find.byKey(const ValueKey('period_report_panel')),
        matching: find.widgetWithText(MoneyLine, '2,450'),
      );

      await tester.tap(start);
      await tester.pumpAndSettle();
      final dialog = find.byType(DatePickerDialog);
      final locale = MaterialLocalizations.of(tester.element(dialog));
      await tester.tap(find.byTooltip(locale.inputDateModeButtonLabel));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextFormField)),
        locale.formatCompactDate(DateTime.now()),
      );
      await tester.tap(
        find.descendant(of: dialog, matching: find.text(locale.okButtonLabel)),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      await tester.tap(generate);
      await flush(tester);
      expect(find.text('AirPods Pro'), findsOneWidget);
      expect(find.text('حقيبة ليلك'), findsOneWidget);
      expect(find.text('ساعة روز'), findsNothing);
      expect(total, findsOneWidget);
      expect(find.byKey(const ValueKey('save_period_csv')), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, 'الكل'));
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await flush(tester);
      expect(find.text('كامل السجل الحالي'), findsOneWidget);
      final olderProduct = find.text('صنف قبل 2020');
      final panelScroll = find.descendant(
        of: find.byKey(const ValueKey('period_report_panel')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        olderProduct,
        110,
        scrollable: panelScroll,
      );
      expect(olderProduct, findsOneWidget);

      final byAccounts = find.text('بالحسابات');
      tester.state<ScrollableState>(panelScroll).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(byAccounts.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await tester.pumpAndSettle();
      expect(find.text('اختاري حساب البداية وحساب النهاية'), findsOneWidget);
      expect(find.text('AirPods Pro'), findsNothing);
      await tester.tap(start);
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('period_account_search')),
        'أمازون',
      );
      await flush(tester);
      await tester.tap(find.text('دفعة أمازون').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(end);
      await flush(tester);
      await tester.tap(find.text('طلبات سبتمبر').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(generate);
      await flush(tester);
      expect(find.text('الفترة المحددة'), findsOneWidget);
      expect(find.text('من طلبات سبتمبر إلى دفعة أمازون'), findsNothing);
      expect(find.text('AirPods Pro'), findsOneWidget);
      expect(total, findsOneWidget);

      const reportSharing = MethodChannel('haseela/reports');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      MethodCall? shareCall;
      messenger.setMockMethodCallHandler(reportSharing, (call) async {
        shareCall = call;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(reportSharing, null),
      );
      final savePdf = find.byKey(const ValueKey('save_period_pdf'));
      final sharePdf = find.byKey(const ValueKey('share_period_pdf'));
      expect(savePdf, findsOneWidget);
      await tester.ensureVisible(sharePdf);
      await tester.pumpAndSettle();
      expect(sharePdf.hitTestable(), findsOneWidget);
      await tester.tap(sharePdf);
      await flush(tester);
      expect(shareCall?.method, 'sharePdf');
      final arguments = shareCall!.arguments as Map;
      expect(arguments['name'], endsWith('.pdf'));
      final pdf = arguments['bytes'] as Uint8List;
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('إغلاق تقرير الفترة'));
      await tester.pumpAndSettle();
      expect(find.text('تقرير الفترة'), findsNothing);
      expect(find.byKey(const ValueKey('open_period_report')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets('a period can be closed, inspected and restored from Reports', (
    tester,
  ) async {
    await tester.runAsync(seed);
    await launch(tester, size: const Size(320, 640), scale: 1.4);
    await tester.tap(find.text('التقارير').hitTestable());
    await flush(tester);
    await tester.tap(find.byKey(const ValueKey('period_archives')));
    await flush(tester);
    await tester.tap(find.byKey(const ValueKey('close_period')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('period_close_mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حتى تاريخ').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('period_close_boundary')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('period_archive_name')),
      'الفترة الأولى',
    );
    final save = find.byKey(const ValueKey('save_form'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await flush(tester);
    expect(store.report.accounts, 0);
    expect(store.report.orders, 0);
    expect(find.text('تم إنهاء الفترة وحفظها في الأرشيف'), findsOneWidget);
    await tester.tap(find.text('الفترة الأولى').hitTestable());
    await flush(tester);
    expect(find.text('تم إنهاء الفترة وحفظها في الأرشيف'), findsNothing);
    final report = find.byKey(const ValueKey('archived_period_report'));
    await tester.ensureVisible(report);
    await tester.tap(report);
    await flush(tester);
    expect(find.text('AirPods Pro'), findsOneWidget);
    expect(find.text('فترة محفوظة'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('period_report_panel')),
        matching: find.textContaining('الفترة الأولى'),
      ),
      findsNothing,
    );
    expect(find.text('ساعة روز'), findsNothing);
    expect(find.byKey(const ValueKey('save_period_pdf')), findsOneWidget);
    await tester.tap(find.byTooltip('إغلاق تقرير الفترة'));
    await tester.pumpAndSettle();

    final restore = find.byKey(const ValueKey('restore_period'));
    await tester.scrollUntilVisible(restore, 180);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'استعادة'));
    await flush(tester);
    expect(store.report.accounts, 2);
    expect(store.report.orders, 3);
    expect(find.text('لا توجد فترات محفوظة'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
  });

  testWidgets(
    'manual order products save with or without prices without creating catalog entries',
    (tester) async {
      final accountId = (await tester.runAsync(() async {
        final id = await db.saveAccount('حساب الطلبات');
        await store.load();
        return id;
      }))!;
      await launch(tester, size: const Size(320, 640), scale: 1.4);

      await tester.tap(find.text('الحسابات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('حساب الطلبات').hitTestable());
      await flush(tester);
      await tester.tap(find.widgetWithText(FloatingActionButton, 'إضافة طلب'));
      await flush(tester);
      final manual = find.byKey(const ValueKey('order_add_manual_product'));
      final name = find.byKey(const ValueKey('order_manual_name'));
      final prices = find.byKey(const ValueKey('order_manual_prices'));
      final save = find.byKey(const ValueKey('save_form'));
      await tester.tap(manual);
      await tester.pumpAndSettle();
      expect(name, findsOneWidget);
      expect(find.byKey(const ValueKey('order_purchase')), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('اكتبي الاسم أولًا'), findsOneWidget);
      await tester.enterText(name, 'دفتر');
      await tester.tap(save);
      await flush(tester);
      expect(store.report.orders, 1);
      expect(store.report.pieces, 1);
      expect(store.report.spent, 0);
      expect(store.report.expectedSales, 0);
      expect(store.report.products, 0);
      final card = find.byType(OrderTile);
      final title = find.descendant(of: card, matching: find.text('دفتر'));
      expect(
        find.descendant(of: card, matching: find.byType(MoneyLine)),
        findsNothing,
      );

      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      await tester.tap(title);
      await flush(tester);
      expect(tester.widget<TextFormField>(name).controller!.text, 'دفتر');
      expect(tester.widget<FilterChip>(prices).selected, isFalse);
      await tester.tap(manual);
      await tester.pumpAndSettle();
      await tester.enterText(name, 'حقيبة');
      await tester.ensureVisible(prices);
      await tester.pumpAndSettle();
      await tester.tap(prices);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('order_sale')), '30');
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '20',
      );
      await tester.tap(save);
      await flush(tester);

      final order = (await tester.runAsync(() => db.orders(accountId)))!.single;
      expect(order.items.map((item) => item.productName), ['دفتر', 'حقيبة']);
      expect(order.items.map((item) => item.unpriced), [true, false]);
      expect(order.items.every((item) => item.productId == null), isTrue);
      expect(store.report.products, 0);
      expect(store.report.spent, 2000);
      expect(store.report.expectedProfit, 1000);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  for (final separate in [false, true]) {
    testWidgets(
      'multiple products save ${separate ? 'separately' : 'together'} from an account',
      (tester) async {
        await tester.runAsync(() async {
          await db.saveAccount('حساب المنتجات المتعددة');
          await db.saveProduct('منتج أول', 5000);
          await db.saveProduct('منتج ثانٍ', 1101);
          await store.load();
        });
        await launch(tester, size: const Size(320, 640), scale: 1.4);
        await tester.tap(find.text('الحسابات').hitTestable());
        await flush(tester);
        await tester.tap(find.text('حساب المنتجات المتعددة').hitTestable());
        await flush(tester);
        await tester.tap(
          find.widgetWithText(FloatingActionButton, 'إضافة طلب'),
        );
        await flush(tester);
        await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
        await flush(tester);
        await tester.tap(find.text('منتج أول').hitTestable());
        await confirmProducts(tester);
        await tester.enterText(
          find.byKey(const ValueKey('order_quantity')),
          '٣',
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('order_add_product')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('order_add_product')));
        await flush(tester);
        await tester.tap(find.text('منتج ثانٍ').hitTestable());
        await confirmProducts(tester);
        await tester.ensureVisible(
          find.byKey(const ValueKey('order_quantity')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('order_quantity')),
          '٢',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('order_purchase')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('order_purchase')),
          '٧٫٢٥',
        );
        await tester.tap(find.byKey(const ValueKey('save_form')));
        await flush(tester);
        // Validation must also reach the first product, whose editor was hidden.
        expect(store.report.orders, 0);
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('order_quantity')),
              )
              .controller!
              .text,
          '3',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('purchase_total_mode')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('purchase_total_mode')));
        await tester.ensureVisible(
          find.byKey(const ValueKey('order_purchase')),
        );
        await tester.enterText(
          find.byKey(const ValueKey('order_purchase')),
          '١٠٠',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('purchase_unit_mode')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('purchase_unit_mode')));
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('order_purchase')),
              )
              .controller!
              .text,
          '33.33',
        );
        await tester.ensureVisible(find.byKey(const ValueKey('order_item_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('order_item_1')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextFormField>(
                find.byKey(const ValueKey('order_purchase')),
              )
              .controller!
              .text,
          '7.25',
        );
        if (separate) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('orders_separate')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('orders_separate')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('save_form')));
        await flush(tester);
        expect(store.report.orders, separate ? 2 : 1);
        expect(store.report.pieces, 5);
        expect(store.report.spent, 11450);
        expect(store.report.expectedSales, 17202);
        expect(store.report.expectedProfit, 5752);
        final accountId = (await tester.runAsync(
          () => db.accounts(),
        ))!.single.id;
        final orders = (await tester.runAsync(() => db.orders(accountId)))!;
        if (!separate) {
          expect(orders.single.items, hasLength(2));
          final title = find.text('منتج أول + منتج ثانٍ');
          await tester.ensureVisible(title);
          await tester.pumpAndSettle();
          await tester.tap(title);
          await flush(tester);
          expect(find.byKey(const ValueKey('order_item_1')), findsOneWidget);
          await tester.tap(
            find.descendant(
              of: find.byKey(const ValueKey('order_item_1')),
              matching: find.byTooltip('إزالة المنتج من النموذج'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('save_form')));
          await flush(tester);
          expect(store.report.orders, 1);
          expect(store.report.pieces, 3);
          expect(store.report.spent, 10000);
          expect(store.report.expectedSales, 15000);
        } else {
          expect(orders.every((order) => order.items.isEmpty), isTrue);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await flush(tester);
      },
    );
  }

  testWidgets(
    'order product selection survives search and clears Android bottom insets',
    (tester) async {
      await tester.runAsync(() async {
        await db.saveAccount('حساب الاختيار');
        await db.saveProduct('دفتر', 5000);
        await db.saveProduct('قلم', 1101);
        await store.load();
      });
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      tester.view.systemGestureInsets = const FakeViewPadding(bottom: 64);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetSystemGestureInsets);
      addTearDown(tester.view.resetViewInsets);
      await launch(tester, size: const Size(320, 640), scale: 1.4);
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      await tester.tap(find.text('حساب الاختيار').hitTestable());
      await flush(tester);
      final save = find.byKey(const ValueKey('save_form'));
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(640 - 64));
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      final confirm = find.byKey(const ValueKey('confirm_picker_products'));
      expect(tester.getRect(confirm).bottom, lessThanOrEqualTo(640 - 64));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      final search = find.byKey(const ValueKey('product_picker_search'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 245);
      await tester.enterText(search, 'دفتر');
      await flush(tester);
      await tester.tap(
        find
            .descendant(
              of: find.widgetWithText(Pressable, 'دفتر'),
              matching: find.text('دفتر'),
            )
            .hitTestable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('إضافة المحدد (1)'), findsOneWidget);
      await tester.enterText(search, 'قلم');
      await flush(tester);
      await tester.tap(
        find
            .descendant(
              of: find.widgetWithText(Pressable, 'قلم'),
              matching: find.text('قلم'),
            )
            .hitTestable(),
      );
      await tester.pumpAndSettle();
      expect(find.text('إضافة المحدد (2)'), findsOneWidget);
      expect(tester.getRect(confirm).bottom, lessThanOrEqualTo(640 - 245));
      await confirmProducts(tester);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byType(ProductPicker), findsNothing);
      expect(find.widgetWithText(InputChip, 'دفتر'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'قلم'), findsOneWidget);
      expect(tester.getRect(save).bottom, lessThanOrEqualTo(640 - 64));
      final purchase = find.byKey(const ValueKey('order_purchase'));
      await tester.ensureVisible(purchase);
      await tester.enterText(purchase, '25');
      final second = find.widgetWithText(InputChip, 'قلم');
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      await tester.ensureVisible(purchase);
      await tester.enterText(purchase, '3');
      await tester.tap(save);
      await flush(tester);
      expect(store.report.orders, 1);
      expect(store.report.pieces, 2);
      expect(store.report.spent, 2800);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets('failed save preserves fields and shows actionable error', (
    tester,
  ) async {
    await launch(tester);
    final context = tester.element(find.byType(AppShell));
    openSheet(context, ProductForm(store: store));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('product_name')),
      'يبقى محفوظًا',
    );
    await tester.enterText(find.byKey(const ValueKey('product_price')), '100');
    await tester.runAsync(() => db.close());
    await tester.tap(find.byKey(const ValueKey('save_form')));
    await flush(tester);
    expect(find.text('يبقى محفوظًا'), findsOneWidget);
    expect(find.byType(FormErrorText), findsOneWidget);
    expect(find.byType(ProductForm), findsOneWidget);
    expect(store.report.products, 0);
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
    await tester.runAsync(() async {
      db = await AppDatabase.open(
        path: '${dir.path}/ui.db',
        factory: databaseFactoryFfi,
      );
    });
  });

  testWidgets(
    'add multiple new accounts in compact cards and handle picker auto-selection',
    (tester) async {
      await tester.runAsync(() async {
        await db.saveProduct('منتج س', 10000);
        await store.load();
      });
      await launch(tester, size: const Size(320, 640), scale: 1.4);

      await tester.tap(find.text('إضافة حساب').first);
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('account_name')),
        'first@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('add_another_account')),
      );
      await tester.tap(find.byKey(const ValueKey('add_another_account')));
      await tester.pumpAndSettle();
      expect(find.text('حساب 1'), findsOneWidget);
      expect(find.text('حساب 2'), findsOneWidget);
      expect(find.text('حفظ الحسابات (2)'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('add_another_account')),
      );
      await tester.tap(find.byKey(const ValueKey('add_another_account')));
      await tester.pumpAndSettle();
      expect(find.text('حفظ الحسابات (3)'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('remove_account_1')),
      );
      await tester.tap(find.byKey(const ValueKey('remove_account_1')));
      await tester.pumpAndSettle();
      expect(find.text('حفظ الحسابات (2)'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('account_name_1')),
        'closed_batch@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('account_closed_1')),
      );
      await tester.tap(find.byKey(const ValueKey('account_closed_1')));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final firstName = find.byKey(const ValueKey('account_name'));
      await tester.ensureVisible(firstName);
      await tester.enterText(firstName, '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('add_another_account')),
      );
      await tester.pumpAndSettle();
      expect(firstName.hitTestable(), findsNothing);
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await tester.pumpAndSettle();
      expect(store.report.accounts, 0);
      expect(firstName.hitTestable(), findsOneWidget);
      expect(find.text('أدخلي البريد أو اسم الحساب'), findsOneWidget);
      await tester.enterText(firstName, 'first@example.com');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);

      expect(store.report.accounts, 2);
      final homeScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('first@example.com'),
        150,
        scrollable: homeScroll,
      );
      expect(find.text('first@example.com'), findsOneWidget);
      expect(find.text('closed_batch@example.com'), findsNothing);
      final closed = (await tester.runAsync(
        () => db.accounts(filter: AccountFilter.closed),
      ))!;
      expect(closed.single.name, 'closed_batch@example.com');

      // Adding multiple accounts from AccountPicker refreshes and returns to picker;
      // adding 1 open account selects it immediately for the order.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home_new_order')),
        -150,
        scrollable: homeScroll,
      );
      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      expect(find.byType(AccountPicker), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('add_account_from_picker')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('account_name')),
        'picker_one@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('add_another_account')),
      );
      await tester.tap(find.byKey(const ValueKey('add_another_account')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('account_name_1')),
        'picker_two@example.com',
      );
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(find.byType(AccountPicker), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AccountPicker),
          matching: find.text('picker_one@example.com'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AccountPicker),
          matching: find.text('picker_two@example.com'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('add_account_from_picker')));
      await flush(tester);
      await tester.enterText(
        find.byKey(const ValueKey('account_name')),
        'single_auto@example.com',
      );
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);
      expect(find.byType(OrderForm), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );

  testWidgets('dismissing a saving order sheet does not pop the account page', (
    tester,
  ) async {
    final delayedStore = _DelayedSaveStore(db);
    await tester.runAsync(() async {
      await db.saveAccount('حساب المتابعة');
      await db.saveProduct('منتج أ', 10000);
      await delayedStore.load();
    });
    store.dispose();
    store = delayedStore;
    await launch(tester);

    await tester.tap(find.text('حساب المتابعة').hitTestable());
    await flush(tester);
    await tester.tap(find.widgetWithText(FloatingActionButton, 'إضافة طلب'));
    await flush(tester);
    await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
    await flush(tester);
    await tester.tap(find.text('منتج أ').hitTestable());
    await confirmProducts(tester);
    await tester.enterText(find.byKey(const ValueKey('order_purchase')), '60');
    await tester.tap(find.byKey(const ValueKey('save_form')));
    await tester.pump();
    for (var attempt = 0; attempt < 50 && store.busy; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(store.report.orders, 1);
    expect(store.busy, isFalse);

    final sheet = tester.element(find.byType(OrderForm));
    // The bottom sheet's drag dismissal uses Navigator.pop directly.
    Navigator.of(sheet).pop();
    delayedStore.finishSave.complete();
    await flush(tester);

    expect(find.byType(AccountPage), findsOneWidget);
    expect(find.byType(OrderForm), findsNothing);
    expect(find.text('منتج أ'), findsOneWidget);
    expect(store.report.orders, 1);
    await tester.pumpWidget(const SizedBox());
    await flush(tester);
  });

  testWidgets(
    'adding an order stays in AccountPage orders list when opened inside account, and returns to Home from Home',
    (tester) async {
      await tester.runAsync(() async {
        await db.saveAccount('حساب المتابعة');
        await db.saveProduct('منتج أ', 10000);
        await store.load();
      });
      await launch(tester);

      // 1) Open AccountPage from Home -> add order from inside AccountPage -> stay on AccountPage.
      await tester.tap(find.text('حساب المتابعة').hitTestable());
      await flush(tester);
      expect(find.byType(AccountPage), findsOneWidget);
      expect(find.text('تفاصيل الحساب'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'إضافة طلب'));
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('منتج أ').hitTestable());
      await confirmProducts(tester);
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '60',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);

      expect(find.byType(AccountPage), findsOneWidget);
      expect(find.text('تفاصيل الحساب'), findsOneWidget);
      expect(find.text('منتج أ'), findsOneWidget);
      expect(find.text('جاهزة لطلب جديد؟'), findsNothing);

      // Add a second order using AccountPage FAB -> still stays on AccountPage.
      await tester.tap(find.widgetWithText(FloatingActionButton, 'إضافة طلب'));
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('منتج أ').hitTestable());
      await confirmProducts(tester);
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '65',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);

      expect(find.byType(AccountPage), findsOneWidget);
      expect(
        find.text('2 طلب · أُنشئ ${shortDate(store.recent.single.createdAt)}'),
        findsOneWidget,
      );

      // Return to Home -> quickOrder -> stays on Home.
      await tester.tap(find.byType(BackButton));
      await flush(tester);
      expect(find.byType(AccountPage), findsNothing);
      expect(find.text('جاهزة لطلب جديد؟'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home_new_order')));
      await flush(tester);
      await tester.tap(find.text('حساب المتابعة').hitTestable());
      await flush(tester);
      await tester.tap(find.text('اختاري من قائمة المنتجات').hitTestable());
      await flush(tester);
      await tester.tap(find.text('منتج أ').hitTestable());
      await confirmProducts(tester);
      await tester.enterText(
        find.byKey(const ValueKey('order_purchase')),
        '70',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('save_form')));
      await tester.tap(find.byKey(const ValueKey('save_form')));
      await flush(tester);

      expect(find.byType(AccountPage), findsNothing);
      expect(find.text('جاهزة لطلب جديد؟'), findsOneWidget);
      expect(store.report.orders, 3);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await flush(tester);
    },
  );
}
