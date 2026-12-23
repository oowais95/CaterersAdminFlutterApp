import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'invoice_pdf_service.dart';

class SavedInvoice {
  const SavedInvoice({
    required this.name,
    required this.invoice,
    required this.file,
  });

  final String name;
  final InvoiceData invoice;
  final File file;
}

class InvoiceStorageService {
  const InvoiceStorageService({this.documentsDirectory});

  final Directory? documentsDirectory;

  static const _directoryName = 'saved_invoices';
  static const _formatVersion = 1;

  Future<List<SavedInvoice>> getSavedInvoices() async {
    final directory = await _getStorageDirectory();
    if (!await directory.exists()) return [];

    final savedInvoices = <SavedInvoice>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.json')) {
        continue;
      }

      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map) {
          throw const FormatException('Saved invoice must be a JSON object.');
        }
        final json = Map<String, dynamic>.from(decoded);
        if (json['version'] != _formatVersion || json['name'] is! String) {
          throw const FormatException('Unsupported saved invoice format.');
        }
        final rawInvoice = json['invoice'];
        if (rawInvoice is! Map) {
          throw const FormatException('Saved invoice data is missing.');
        }

        savedInvoices.add(
          SavedInvoice(
            name: json['name'] as String,
            invoice: InvoiceData.fromJson(
              Map<String, dynamic>.from(rawInvoice),
            ),
            file: entity,
          ),
        );
      } on FormatException catch (error) {
        throw FormatException(
          'Could not read saved invoice at ${entity.path}: $error',
        );
      }
    }

    savedInvoices.sort(
      (first, second) =>
          first.name.toLowerCase().compareTo(second.name.toLowerCase()),
    );
    return savedInvoices;
  }

  Future<SavedInvoice> saveInvoice(String name, InvoiceData invoice) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.runes.length > 60) {
      throw ArgumentError.value(name, 'name', 'Must be 1 to 60 characters.');
    }

    final directory = await _getStorageDirectory();
    await directory.create(recursive: true);
    final existingInvoices = await getSavedInvoices();
    SavedInvoice? existingInvoice;
    for (final savedInvoice in existingInvoices) {
      if (savedInvoice.name.toLowerCase() == trimmedName.toLowerCase()) {
        existingInvoice = savedInvoice;
        break;
      }
    }
    final File file;
    if (existingInvoice != null) {
      file = existingInvoice.file;
    } else {
      final stem = _fileStem(trimmedName);
      final timestamp = DateTime.now().microsecondsSinceEpoch;
      var candidate = File(
        '${directory.path}${Platform.pathSeparator}${stem}_$timestamp.json',
      );
      var collisionIndex = 1;
      while (await candidate.exists()) {
        candidate = File(
          '${directory.path}${Platform.pathSeparator}'
          '${stem}_${timestamp}_$collisionIndex.json',
        );
        collisionIndex++;
      }
      file = candidate;
    }
    final savedInvoice = SavedInvoice(
      name: trimmedName,
      invoice: invoice,
      file: file,
    );

    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'version': _formatVersion,
        'name': savedInvoice.name,
        'invoice': savedInvoice.invoice.toJson(),
      }),
      flush: true,
    );
    return savedInvoice;
  }

  Future<Directory> _getStorageDirectory() async {
    final root = documentsDirectory ?? await getApplicationDocumentsDirectory();
    return Directory('${root.path}${Platform.pathSeparator}$_directoryName');
  }

  String _fileStem(String name) {
    final stem = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return stem.isEmpty ? 'invoice' : stem;
  }
}
