import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_html_to_pdf/flutter_native_html_to_pdf.dart';
import 'package:path_provider/path_provider.dart';
import 'package:screenshot/screenshot.dart';
import 'package:share_plus/share_plus.dart';

class InvoiceData {
  InvoiceData({
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.customerName,
    required this.customerContact,
    this.guestCount,
    this.eventDate,
    required List<InvoiceLineItem> items,
    required double paidAmount,
  })  : items = List.unmodifiable(items),
        paidAmount = _roundToCents(paidAmount);

  final String invoiceNumber;
  final DateTime invoiceDate;
  final String customerName;
  final String customerContact;
  final int? guestCount;
  final DateTime? eventDate;
  final List<InvoiceLineItem> items;
  final double paidAmount;

  double get grandTotal =>
      _roundToCents(items.fold(0, (total, item) => total + item.total));

  double get balanceAmount => _roundToCents(grandTotal - paidAmount);

  String get pdfFileName =>
      'Lavish Caterers Invoice - ${guestCount ?? 'Unknown'}.pdf';

  Map<String, Object?> toJson() => {
        'invoiceNumber': invoiceNumber,
        'invoiceDate': invoiceDate.toIso8601String(),
        'customerName': customerName,
        'customerContact': customerContact,
        'guestCount': guestCount,
        'eventDate': eventDate?.toIso8601String(),
        'items': items.map((item) => item.toJson()).toList(),
        'paidAmount': paidAmount,
      };

  factory InvoiceData.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Invoice items must be a list.');
    }

    return InvoiceData(
      invoiceNumber: _jsonString(json, 'invoiceNumber'),
      invoiceDate: _jsonDate(json, 'invoiceDate')!,
      customerName: _jsonString(json, 'customerName'),
      customerContact: _jsonString(json, 'customerContact'),
      guestCount: _jsonOptionalInt(json, 'guestCount'),
      eventDate: _jsonDate(json, 'eventDate', optional: true),
      items: rawItems.map((item) {
        if (item is! Map) {
          throw const FormatException('Invoice item must be an object.');
        }
        return InvoiceLineItem.fromJson(Map<String, dynamic>.from(item));
      }).toList(),
      paidAmount: _jsonNumber(json, 'paidAmount'),
    );
  }
}

class InvoiceLineItem {
  const InvoiceLineItem({
    required this.description,
    required this.unitPrice,
    required this.quantity,
  });

  final String description;
  final double unitPrice;
  final double quantity;

  double get total => _roundToCents(unitPrice * quantity);

  Map<String, Object?> toJson() => {
        'description': description,
        'unitPrice': unitPrice,
        'quantity': quantity,
      };

  factory InvoiceLineItem.fromJson(Map<String, dynamic> json) =>
      InvoiceLineItem(
        description: _jsonString(json, 'description'),
        unitPrice: _jsonNumber(json, 'unitPrice'),
        quantity: _jsonNumber(json, 'quantity'),
      );
}

double _roundToCents(double amount) => (amount * 100).round() / 100;

String _jsonString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Invoice field "$key" must be a string.');
  }
  return value;
}

double _jsonNumber(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num || !value.isFinite) {
    throw FormatException('Invoice field "$key" must be a finite number.');
  }
  return value.toDouble();
}

int? _jsonOptionalInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! int) {
    throw FormatException('Invoice field "$key" must be an integer or null.');
  }
  return value;
}

DateTime? _jsonDate(
  Map<String, dynamic> json,
  String key, {
  bool optional = false,
}) {
  final value = json[key];
  if (value == null && optional) return null;
  if (value is! String) {
    throw FormatException('Invoice field "$key" must be a date string.');
  }
  final date = DateTime.tryParse(value);
  if (date == null) {
    throw FormatException('Invoice field "$key" is not a valid date.');
  }
  return date;
}

class InvoiceHtmlTemplate {
  static const assetPath = 'htmlTemplate/LavishInvoice.html';

  static String render({
    required String template,
    required InvoiceData invoice,
  }) {
    var html = template;
    final replacements = <String, String>{
      '{{invoice-number}}': _escapeHtml(invoice.invoiceNumber),
      '{{invoice-date}}': _formatDate(invoice.invoiceDate),
      '{{customer-name}}': _optionalText(invoice.customerName),
      '{{customer-contact}}': _optionalText(invoice.customerContact),
      '{{guest-count}}': _optionalText(invoice.guestCount?.toString() ?? ''),
      '{{event-date}}':
          invoice.eventDate == null ? '—' : _formatDate(invoice.eventDate!),
      '{{order-items}}': _renderItems(invoice.items),
      '{{grand-total}}': _formatCurrency(invoice.grandTotal),
      '{{paid-amount}}': _formatCurrency(invoice.paidAmount),
      '{{balance-amount}}': _formatCurrency(invoice.balanceAmount),
    };

    for (final entry in replacements.entries) {
      if (!html.contains(entry.key)) {
        throw FormatException('Invoice template is missing ${entry.key}.');
      }
      html = html.replaceAll(entry.key, entry.value);
    }

    return html;
  }

  static String _renderItems(List<InvoiceLineItem> items) {
    if (items.isEmpty) {
      return '<tr><td colspan="4" style="text-align:center;color:#707070">No order items</td></tr>';
    }

    return List.generate(items.length, (index) {
      final item = items[index];
      final unitPrice = item.unitPrice.toString();
      final quantity = item.quantity.toString();
      return '<tr data-field="order-item-$index" '
          'data-unit-price="$unitPrice" data-quantity="$quantity">'
          '<td data-field="item-$index-description">${_optionalText(item.description)}</td>'
          '<td class="unit-price" data-field="item-$index-unit-price">${_formatCurrency(item.unitPrice)}</td>'
          '<td data-field="item-$index-quantity">${_formatNumber(item.quantity)}</td>'
          '<td class="line-total" data-field="item-$index-total">${_formatCurrency(item.total)}</td>'
          '</tr>';
    }).join();
  }

  static String _optionalText(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? '—' : _escapeHtml(trimmed);
  }

  static String _escapeHtml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _formatDate(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${date.day.toString().padLeft(2, '0')} '
        '${months[date.month - 1]} ${date.year}';
  }

  static String _formatCurrency(double amount) =>
      'Rs. ${_formatNumber(amount)}';

  static String _formatNumber(double amount) {
    final isNegative = amount < 0;
    final fixed = amount.abs().toStringAsFixed(2).split('.');
    final integer = fixed.first.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final fraction = fixed.last.replaceFirst(RegExp(r'0+$'), '');
    final decimal = fraction.isEmpty ? '' : '.$fraction';
    return '${isNegative ? '-' : ''}$integer$decimal';
  }
}

class InvoicePdfService {
  const InvoicePdfService();

  Future<void> generateAndShare(InvoiceData invoice) async {
    _ensureSupportedPlatform();

    final template = await rootBundle.loadString(InvoiceHtmlTemplate.assetPath);
    final html = InvoiceHtmlTemplate.render(
      template: template,
      invoice: invoice,
    );
    final directory = await getTemporaryDirectory();
    final pdfFile = await HtmlToPdfConverter().convertHtmlToPdf(
      html: html,
      targetDirectory: directory.path,
      targetName: invoice.pdfFileName.replaceFirst(RegExp(r'\.pdf$'), ''),
      pageSize: PdfPageSize.a4,
    );

    if (!await pdfFile.exists() || await pdfFile.length() == 0) {
      throw FileSystemException('Invoice PDF was not created.', pdfFile.path);
    }

    await Share.shareXFiles(
      [XFile(pdfFile.path, mimeType: 'application/pdf')],
      subject: 'Invoice ${invoice.invoiceNumber}',
      text: 'Please find attached invoice ${invoice.invoiceNumber}.',
    );
  }

  Future<void> generateAndSharePng(InvoiceData invoice) async {
    _ensureSupportedPlatform();
    final pngBytes = await createPng(invoice);
    final directory = await getTemporaryDirectory();
    final safeInvoiceNumber =
        invoice.invoiceNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final pngFile = File(
      '${directory.path}${Platform.pathSeparator}invoice_$safeInvoiceNumber.png',
    );
    await pngFile.writeAsBytes(pngBytes, flush: true);

    if (!await pngFile.exists() || await pngFile.length() == 0) {
      throw FileSystemException('Invoice PNG was not created.', pngFile.path);
    }

    await Share.shareXFiles(
      [XFile(pngFile.path, mimeType: 'image/png')],
      subject: 'Invoice ${invoice.invoiceNumber}',
      text: 'Please find attached invoice ${invoice.invoiceNumber}.',
    );
  }

  Future<Uint8List> createPng(InvoiceData invoice) async {
    final template = await rootBundle.loadString(InvoiceHtmlTemplate.assetPath);
    final embeddedImages = RegExp(
      r'data:image/png;base64,([A-Za-z0-9+/=]+)',
    ).allMatches(template).toList();
    if (embeddedImages.length < 2) {
      throw const FormatException(
        'Invoice template is missing its logo or watermark image.',
      );
    }

    return ScreenshotController().captureFromLongWidget(
      _InvoicePngDocument(
        invoice: invoice,
        watermarkBytes: base64Decode(embeddedImages[0].group(1)!),
        logoBytes: base64Decode(embeddedImages[1].group(1)!),
      ),
      pixelRatio: 2,
      constraints: const BoxConstraints(maxWidth: 820),
    );
  }

  void _ensureSupportedPlatform() {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) {
      throw UnsupportedError(
        'Invoice sharing is currently supported on Android and iOS.',
      );
    }
  }
}

class _InvoicePngDocument extends StatelessWidget {
  const _InvoicePngDocument({
    required this.invoice,
    required this.watermarkBytes,
    required this.logoBytes,
  });

  final InvoiceData invoice;
  final Uint8List watermarkBytes;
  final Uint8List logoBytes;

  static const _brand = Color(0xFFA91618);
  static const _ink = Color(0xFF292929);
  static const _muted = Color(0xFF707070);
  static const _line = Color(0xFFE9E3E1);
  static const _soft = Color(0xFFFBF7F6);

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle(
      style: const TextStyle(
        color: _ink,
        fontFamily: 'Arial',
        fontSize: 14,
      ),
      child: Container(
        width: 820,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFEEE9E7)),
        ),
        child: ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: Align(
                  alignment: const Alignment(0, -0.04),
                  child: Opacity(
                    opacity: 0.075,
                    child: Image.memory(
                      watermarkBytes,
                      width: 470,
                      height: 470,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 5, child: ColoredBox(color: _brand)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 30, 44, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(),
                        const SizedBox(height: 25),
                        _customerDetails(),
                        const SizedBox(height: 2),
                        const Text(
                          'ORDER PARTICULARS',
                          style: TextStyle(
                            color: _ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _itemsTable(),
                        const SizedBox(height: 24),
                        _summary(),
                        const SizedBox(height: 29),
                        const Center(
                          child: Text(
                            'Thank you for choosing Lavish Caterers!',
                            style: TextStyle(
                              color: _brand,
                              fontFamily: 'Georgia',
                              fontSize: 19,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        const Divider(color: _line, height: 1),
                        const SizedBox(height: 19),
                        _footer(),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Row(
                children: [
                  Image.memory(logoBytes, width: 112, height: 112),
                  const SizedBox(width: 15),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lavish Caterers',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _brand,
                            fontFamily: 'Georgia',
                            fontSize: 29,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        SizedBox(height: 5),
                        Text(
                          'CATERING SERVICES',
                          style: TextStyle(
                            color: Color(0xFF666666),
                            fontSize: 11,
                            letterSpacing: 2.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'INVOICE',
                  style: TextStyle(
                    color: _brand,
                    fontSize: 27,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Date: ${InvoiceHtmlTemplate._formatDate(invoice.invoiceDate)}',
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Divider(color: _line, height: 1),
      ],
    );
  }

  Widget _customerDetails() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 27),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _eyebrow('BILLED TO'),
              Text(
                invoice.customerName.trim().isEmpty
                    ? '—'
                    : invoice.customerName.trim(),
                style: const TextStyle(
                  color: _ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (invoice.customerContact.trim().isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  invoice.customerContact.trim(),
                  style: const TextStyle(color: _muted, fontSize: 13),
                ),
              ],
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _eyebrow('INVOICE NUMBER'),
              Text(
                invoice.invoiceNumber,
                style: const TextStyle(color: _muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Text(
                'Guest Count: ${invoice.guestCount ?? '—'}',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 4),
              Text(
                'Event Date: ${invoice.eventDate == null ? '—' : InvoiceHtmlTemplate._formatDate(invoice.eventDate!)}',
                style: const TextStyle(color: _muted, fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _eyebrow(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: _brand,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.5,
        ),
      ),
    );
  }

  Widget _itemsTable() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
          decoration: BoxDecoration(
            color: _brand,
            borderRadius: BorderRadius.circular(5),
          ),
          child: const Row(
            children: [
              Expanded(
                flex: 40,
                child: Text(
                  'ITEM DESCRIPTION',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.45,
                  ),
                ),
              ),
              Expanded(
                flex: 20,
                child: Text(
                  'UNIT PRICE',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.45,
                  ),
                ),
              ),
              Expanded(
                flex: 17,
                child: Text(
                  'QTY',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.45,
                  ),
                ),
              ),
              Expanded(
                flex: 23,
                child: Text(
                  'TOTAL AMOUNT',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.45,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (invoice.items.isEmpty)
          _itemRow(0, 'No order items', '', '', '')
        else
          ...invoice.items.indexed.map(
            (entry) {
              final item = entry.$2;
              return _itemRow(
                entry.$1,
                item.description.trim().isEmpty ? '—' : item.description,
                InvoiceHtmlTemplate._formatCurrency(item.unitPrice),
                InvoiceHtmlTemplate._formatNumber(item.quantity),
                InvoiceHtmlTemplate._formatCurrency(item.total),
              );
            },
          ),
      ],
    );
  }

  Widget _itemRow(
    int index,
    String description,
    String price,
    String quantity,
    String total,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
      decoration: BoxDecoration(
        color: index.isOdd ? _soft.withValues(alpha: 0.78) : null,
        border: const Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          Expanded(flex: 40, child: _itemText(description)),
          Expanded(
            flex: 20,
            child: _itemText(price, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 17,
            child: _itemText(quantity, textAlign: TextAlign.center),
          ),
          Expanded(
            flex: 23,
            child: _itemText(total, textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }

  Widget _itemText(String text, {TextAlign textAlign = TextAlign.left}) {
    return Text(
      text,
      textAlign: textAlign,
      style: const TextStyle(
        color: _ink,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        height: 1.45,
      ),
    );
  }

  Widget _summary() {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        width: 310,
        padding: const EdgeInsets.fromLTRB(19, 17, 19, 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Column(
          children: [
            _amountRow('Grand Total', invoice.grandTotal, grand: true),
            _amountRow('Paid Amount', invoice.paidAmount),
            _amountRow('Balance Due', invoice.balanceAmount, emphasize: true),
          ],
        ),
      ),
    );
  }

  Widget _amountRow(
    String label,
    double amount, {
    bool grand = false,
    bool emphasize = false,
  }) {
    final color = emphasize ? const Color(0xFF861012) : _ink;
    final row = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: grand
                  ? 15
                  : emphasize
                      ? 14
                      : 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Text(
          InvoiceHtmlTemplate._formatCurrency(amount),
          textAlign: TextAlign.right,
          style: TextStyle(
            color: color,
            fontSize: emphasize
                ? 16
                : grand
                    ? 15
                    : 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    if (emphasize) {
      return Container(
        margin: const EdgeInsets.only(top: 9),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF1F0),
          borderRadius: BorderRadius.circular(5),
        ),
        child: row,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: row,
    );
  }

  Widget _footer() {
    return const Column(
      children: [
        Text(
          '0300-8292033  |  0315-2497674',
          style: TextStyle(
              color: Color(0xFF454545),
              fontSize: 12,
              fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 8),
        Text(
          'Federal B Area, Block 16, Shop No. LS36, Karachi',
          textAlign: TextAlign.center,
          style: TextStyle(color: _muted, fontSize: 10.5, height: 1.7),
        ),
        SizedBox(height: 5),
        Text(
          'lavishcaterers.com.pk  |  Instagram: lavishcateringservices  |  Facebook',
          textAlign: TextAlign.center,
          style: TextStyle(color: _brand, fontSize: 10.5, height: 1.7),
        ),
        SizedBox(height: 11),
        Text(
          'PROUDLY SERVING SINCE 1995',
          style: TextStyle(
              color: Color(0xFF999999), fontSize: 9, letterSpacing: 2),
        ),
      ],
    );
  }
}
