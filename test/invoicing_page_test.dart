import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lavish_flutter_application_1/main.dart';
import 'package:lavish_flutter_application_1/pages/invoicing_page.dart';
import 'package:lavish_flutter_application_1/services/invoice_pdf_service.dart';
import 'package:lavish_flutter_application_1/services/invoice_storage_service.dart';

void main() {
  test('bundled invoice template renders all current invoice placeholders',
      () async {
    final template = await rootBundle.loadString(InvoiceHtmlTemplate.assetPath);
    final invoice = InvoiceData(
      invoiceNumber: 'LC-20261109-123456',
      invoiceDate: DateTime(2026, 11, 9),
      customerName: 'Customer',
      customerContact: '0300-1234567',
      guestCount: 250,
      eventDate: DateTime(2026, 11, 15),
      items: const [
        InvoiceLineItem(description: 'Catering', unitPrice: 100, quantity: 2),
      ],
      paidAmount: 50,
    );

    final html = InvoiceHtmlTemplate.render(
      template: template,
      invoice: invoice,
    );

    expect(html, contains('data-field="invoice-number">LC-20261109-123456'));
    expect(html, contains('data-field="customer-contact">0300-1234567'));
    expect(html, contains('data-field="guest-count">250'));
    expect(html, contains('data-field="event-date">15 November 2026'));
    expect(html, contains('data-field="item-0-total">Rs. 200'));
    expect(html, contains('data-field="grand-total">Rs. 200'));
    expect(html, contains('data-field="paid-amount">Rs. 50'));
    expect(html, contains('data-field="balance-amount">Rs. 150'));
    expect(html, isNot(contains('{{')));
    expect(html, isNot(contains('document.addEventListener')));
  });

  test('invoice template renders escaped customer data and every item', () {
    const template = '''
      {{invoice-number}}|{{invoice-date}}|{{customer-name}}|{{customer-contact}}|
      {{guest-count}}|{{event-date}}
      <tbody>{{order-items}}</tbody>
      {{grand-total}}|{{paid-amount}}|{{balance-amount}}
    ''';
    final invoice = InvoiceData(
      invoiceNumber: 'LC-20261109-123456',
      invoiceDate: DateTime(2026, 11, 9),
      customerName: '<Ahmed & Sons>',
      customerContact: '0300-1234567',
      guestCount: 250,
      eventDate: DateTime(2026, 11, 15),
      items: const [
        InvoiceLineItem(
          description: 'Dinner <Package>',
          unitPrice: 1250,
          quantity: 2,
        ),
        InvoiceLineItem(
          description: 'Dessert & tea',
          unitPrice: 100.5,
          quantity: 3,
        ),
      ],
      paidAmount: 1000,
    );

    final html = InvoiceHtmlTemplate.render(
      template: template,
      invoice: invoice,
    );

    expect(
      html,
      contains('LC-20261109-123456|09 November 2026'),
    );
    expect(html, contains('250|15 November 2026'));
    expect(html, contains('&lt;Ahmed &amp; Sons&gt;'));
    expect(html,
        contains('data-field="item-0-description">Dinner &lt;Package&gt;'));
    expect(html, contains('data-field="item-1-description">Dessert &amp; tea'));
    expect(
        RegExp(r'<tr data-field="order-item-\d"').allMatches(html).length, 2);
    expect(html, contains('Rs. 2,801.5|Rs. 1,000|Rs. 1,801.5'));
    expect(html, isNot(contains('{{')));
  });

  test('invoice template uses graceful values for empty optional fields', () {
    const template = '{{customer-name}}|{{customer-contact}}|{{guest-count}}|'
        '{{event-date}}|{{order-items}}|{{grand-total}}|{{paid-amount}}|'
        '{{balance-amount}}|{{invoice-number}}|{{invoice-date}}';
    final invoice = InvoiceData(
      invoiceNumber: 'LC-1',
      invoiceDate: DateTime(2026, 1, 2),
      customerName: '',
      customerContact: '  ',
      items: const [],
      paidAmount: 0,
    );

    final html = InvoiceHtmlTemplate.render(
      template: template,
      invoice: invoice,
    );

    expect(html, startsWith('—|—|—|—|'));
    expect(html, contains('No order items'));
    expect(html, contains('Rs. 0|Rs. 0|Rs. 0'));
  });

  test('invoice balance is total amount minus paid amount', () {
    final invoice = InvoiceData(
      invoiceNumber: 'LC-1',
      invoiceDate: DateTime(2026, 1, 2),
      customerName: 'Customer',
      customerContact: '',
      items: const [
        InvoiceLineItem(description: 'Catering', unitPrice: 80000, quantity: 1),
      ],
      paidAmount: 2000,
    );

    expect(invoice.balanceAmount, 78000);
    expect(
      InvoiceHtmlTemplate.render(
        template: '{{invoice-number}}|{{invoice-date}}|{{customer-name}}|'
            '{{customer-contact}}|{{guest-count}}|{{event-date}}|'
            '{{order-items}}|{{grand-total}}|'
            '{{paid-amount}}|{{balance-amount}}',
        invoice: invoice,
      ),
      endsWith('Rs. 80,000|Rs. 2,000|Rs. 78,000'),
    );
  });

  test('invoice filename includes the guest count', () {
    final invoice = InvoiceData(
      invoiceNumber: 'LC-1',
      invoiceDate: DateTime(2026, 1, 2),
      customerName: '',
      customerContact: '',
      guestCount: 250,
      items: const [],
      paidAmount: 0,
    );

    expect(invoice.pdfFileName, 'Lavish Caterers Invoice - 250.pdf');
  });

  test('invoice JSON round trip preserves dates, optional values and items',
      () {
    final invoice = InvoiceData(
      invoiceNumber: 'LC-1',
      invoiceDate: DateTime(2026, 12, 20),
      customerName: 'Customer',
      customerContact: '0300-1234567',
      guestCount: 45,
      eventDate: DateTime(2026, 12, 25),
      items: const [
        InvoiceLineItem(description: 'Dinner', unitPrice: 125.5, quantity: 2),
      ],
      paidAmount: 100,
    );

    final decoded = InvoiceData.fromJson(invoice.toJson());

    expect(decoded.invoiceNumber, invoice.invoiceNumber);
    expect(decoded.invoiceDate, invoice.invoiceDate);
    expect(decoded.customerName, invoice.customerName);
    expect(decoded.customerContact, invoice.customerContact);
    expect(decoded.guestCount, invoice.guestCount);
    expect(decoded.eventDate, invoice.eventDate);
    expect(decoded.items.single.description, 'Dinner');
    expect(decoded.items.single.unitPrice, 125.5);
    expect(decoded.items.single.quantity, 2);
    expect(decoded.paidAmount, 100);
  });

  test('named invoices are saved as JSON and same-name saves replace', () async {
    final documentsDirectory =
        await Directory.systemTemp.createTemp('invoice-storage-test-');
    addTearDown(() => documentsDirectory.delete(recursive: true));
    final storage = InvoiceStorageService(
      documentsDirectory: documentsDirectory,
    );
    final invoice = InvoiceData(
      invoiceNumber: 'LC-1',
      invoiceDate: DateTime(2026, 12, 20),
      customerName: 'First Customer',
      customerContact: '',
      items: const [],
      paidAmount: 0,
    );

    await storage.saveInvoice('Wedding', invoice);
    await storage.saveInvoice(
      'wedding',
      InvoiceData(
        invoiceNumber: 'LC-2',
        invoiceDate: DateTime(2026, 12, 21),
        customerName: 'Updated Customer',
        customerContact: '',
        items: const [],
        paidAmount: 0,
      ),
    );

    final savedInvoices = await storage.getSavedInvoices();
    expect(savedInvoices, hasLength(1));
    expect(savedInvoices.single.name, 'wedding');
    expect(savedInvoices.single.invoice.customerName, 'Updated Customer');
    expect(await savedInvoices.single.file.readAsString(), contains('"invoice"'));
  });

  testWidgets('invoice PNG renderer creates a PNG image', (tester) async {
    final pngBytes = await tester.runAsync(
      () => const InvoicePdfService().createPng(
        InvoiceData(
          invoiceNumber: 'LC-1',
          invoiceDate: DateTime(2026, 1, 2),
          customerName: 'Customer',
          customerContact: '0300-1234567',
          items: const [
            InvoiceLineItem(
              description: 'Catering',
              unitPrice: 80000,
              quantity: 1,
            ),
          ],
          paidAmount: 2000,
        ),
      ),
    );
    expect(pngBytes, isNotNull);

    expect(
      pngBytes!.take(8).toList(),
      [137, 80, 78, 71, 13, 10, 26, 10],
    );
  });

  testWidgets('invoice totals update from decimal item and payment values',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: InvoicingPage()),
    );

    await tester.enterText(
      find.byKey(const ValueKey('item-unit-price-0')),
      '12.5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('item-quantity-0')),
      '2.5',
    );
    await tester.pump();

    expect(find.text('Item Total: Rs. 31.25'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Grand Total'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Rs. 31.25'), findsNWidgets(2));

    await tester.ensureVisible(find.byKey(const ValueKey('paid-amount')));
    await tester.enterText(
      find.byKey(const ValueKey('paid-amount')),
      '10.5',
    );
    await tester.pump();

    await tester.ensureVisible(find.text('Balance Amount'));
    await tester.pumpAndSettle();
    expect(find.text('Rs. 20.75'), findsOneWidget);
  });

  testWidgets('invoice items can be added and removed', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: InvoicingPage()),
    );

    await tester.ensureVisible(find.text('Add Item'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Item'));
    await tester.pump();
    expect(find.text('Item 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('remove-item-0')));
    await tester.pump();
    expect(find.text('Item 1'), findsOneWidget);
    expect(find.text('Item 2'), findsNothing);
  });

  testWidgets('invoice items can be reordered', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: InvoicingPage()),
    );

    await tester.enterText(
      find.byKey(const ValueKey('item-description-0')),
      'First item',
    );
    await tester.tap(find.text('Add Item'));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('item-description-1')),
      'Second item',
    );

    await tester.drag(
      find.byKey(const ValueKey('reorder-item-0')),
      const Offset(0, 220),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('item-description-0')),
          )
          .controller!
          .text,
      'Second item',
    );
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('item-description-1')),
          )
          .controller!
          .text,
      'First item',
    );
  });

  testWidgets('named invoice can be saved and loaded back for editing',
      (tester) async {
    final storage = _FakeInvoiceStorageService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvoicingPage(invoiceStorageService: storage),
        ),
      ),
    );

    await tester.ensureVisible(find.byKey(const ValueKey('customer-name')));
    await tester.enterText(
      find.byKey(const ValueKey('customer-name')),
      'Original Customer',
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('save-invoice')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('save-invoice')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('saved-invoice-name')),
      'Customer Wedding',
    );
    await tester.tap(find.byKey(const ValueKey('confirm-save-invoice')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('customer-name')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byKey(const ValueKey('customer-name')),
      'Changed Customer',
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('load-saved-invoice')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('load-saved-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Customer Wedding'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextFormField>(find.byKey(const ValueKey('customer-name')))
          .controller!
          .text,
      'Original Customer',
    );
  });

  testWidgets('Invoicing is available from the navigation drawer',
      (tester) async {
    await tester.pumpWidget(FoodCalculatorApp());
    expect(find.text('Create Invoice'), findsOneWidget);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Invoicing'));
    await tester.pumpAndSettle();

    expect(find.text('Create Invoice'), findsOneWidget);
  });

  testWidgets('share action uses the latest invoice form values',
      (tester) async {
    final service = _FakeInvoicePdfService();
    await tester.pumpWidget(
      MaterialApp(home: InvoicingPage(invoicePdfService: service)),
    );

    await tester.enterText(
      find.byKey(const ValueKey('item-description-0')),
      'Wedding dinner',
    );
    await tester.enterText(
      find.byKey(const ValueKey('item-unit-price-0')),
      '150.5',
    );
    await tester.enterText(
      find.byKey(const ValueKey('item-quantity-0')),
      '2',
    );
    await tester.enterText(find.byKey(const ValueKey('guest-count')), '250');
    await tester.ensureVisible(find.byKey(const ValueKey('event-date')));
    await tester.tap(find.byKey(const ValueKey('event-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-invoice')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('share-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-invoice')));
    await tester.pumpAndSettle();
    expect(find.text('Share as PDF'), findsOneWidget);
    expect(find.text('Share as PNG'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('share-invoice-pdf')));
    await tester.pumpAndSettle();

    expect(service.sharedInvoice, isNotNull);
    expect(service.sharedFormat, 'pdf');
    expect(service.sharedInvoice!.customerName, '');
    expect(service.sharedInvoice!.items.single.description, 'Wedding dinner');
    expect(service.sharedInvoice!.items.single.total, 301);
    expect(service.sharedInvoice!.grandTotal, 301);
    expect(service.sharedInvoice!.guestCount, 250);
    expect(service.sharedInvoice!.eventDate, isNotNull);
    expect(service.sharedInvoice!.paidAmount, 0);
  });

  testWidgets('invoice can be shared as PNG', (tester) async {
    final service = _FakeInvoicePdfService();
    await tester.pumpWidget(
      MaterialApp(home: InvoicingPage(invoicePdfService: service)),
    );

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('share-invoice')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('share-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-invoice-png')));
    await tester.pumpAndSettle();

    expect(service.sharedFormat, 'png');
    expect(service.sharedInvoice, isNotNull);
  });
}

class _FakeInvoicePdfService extends InvoicePdfService {
  InvoiceData? sharedInvoice;
  String? sharedFormat;

  @override
  Future<void> generateAndShare(InvoiceData invoice) async {
    sharedInvoice = invoice;
    sharedFormat = 'pdf';
  }

  @override
  Future<void> generateAndSharePng(InvoiceData invoice) async {
    sharedInvoice = invoice;
    sharedFormat = 'png';
  }
}

class _FakeInvoiceStorageService extends InvoiceStorageService {
  final List<SavedInvoice> _savedInvoices = [];

  @override
  Future<List<SavedInvoice>> getSavedInvoices() async =>
      List.of(_savedInvoices);

  @override
  Future<SavedInvoice> saveInvoice(String name, InvoiceData invoice) async {
    _savedInvoices.removeWhere(
      (savedInvoice) =>
          savedInvoice.name.toLowerCase() == name.trim().toLowerCase(),
    );
    final savedInvoice = SavedInvoice(
      name: name.trim(),
      invoice: invoice,
      file: File('test-invoice.json'),
    );
    _savedInvoices.add(savedInvoice);
    return savedInvoice;
  }
}
