import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A byte-for-byte snapshot of the legacy SharedPreferences invoice value.
///
/// This service deliberately reads the raw preference directly. It does not
/// load or serialize [InvoiceProvider] models, so malformed records and the
/// original JSON representation remain recoverable.
class LegacyInvoiceSnapshot {
  const LegacyInvoiceSnapshot({
    required this.sourceKey,
    required this.sourceExists,
    required this.sha256,
    required this.byteLength,
    required this.capturedAt,
    required this.rawFile,
    required this.manifestFile,
  });

  final String sourceKey;
  final bool sourceExists;
  final String sha256;
  final int byteLength;
  final DateTime capturedAt;
  final File rawFile;
  final File manifestFile;
}

/// Captures, exports, restores, and verifies raw legacy invoice snapshots.
///
/// Exported and restored snapshots are stored as immutable package directories
/// containing the original content-addressed raw file and its JSON manifest.
/// Restore always targets a caller-selected staging directory; it never
/// writes to SharedPreferences or to the app's active snapshot directory.
class LegacyInvoiceSnapshotService {
  LegacyInvoiceSnapshotService({
    Future<String?> Function()? readSource,
    Directory? directory,
    DateTime Function()? clock,
  }) : _readSource = readSource,
       _directory = directory,
       _clock = clock ?? DateTime.now;

  static const sourceKey = 'saved_invoices';
  static const _manifestFormatVersion = 1;

  final Future<String?> Function()? _readSource;
  final Directory? _directory;
  final DateTime Function() _clock;

  Future<LegacyInvoiceSnapshot> capture() async {
    final raw = await (_readSource ?? _readSharedPreference)();
    final bytes = utf8.encode(raw ?? '');
    final digest = sha256.convert(bytes).toString();
    final capturedAt = _clock().toUtc();
    final folder = _directory ?? await _defaultDirectory();
    await folder.create(recursive: true);

    final rawFile = File(p.join(folder.path, 'saved-invoices-$digest.raw'));
    final manifestFile = File(
      p.join(
        folder.path,
        "saved-invoices-$digest-${raw == null ? 'missing' : 'present'}.json",
      ),
    );

    await _writeAndVerifyRawFile(rawFile, bytes, digest);

    if (await manifestFile.exists()) {
      final existing = await _readPackage(manifestFile);
      if (existing.sha256 != digest ||
          existing.byteLength != bytes.length ||
          existing.sourceExists != (raw != null)) {
        throw StateError(
          'An existing snapshot manifest failed integrity checks.',
        );
      }
      return existing;
    }

    final manifest = <String, Object>{
      'formatVersion': _manifestFormatVersion,
      'sourceKey': sourceKey,
      'sourceExists': raw != null,
      'sha256': digest,
      'byteLength': bytes.length,
      'capturedAt': capturedAt.toIso8601String(),
      'rawFileName': p.basename(rawFile.path),
    };
    final manifestText = const JsonEncoder.withIndent('  ').convert(manifest);
    final manifestBytes = utf8.encode(manifestText);
    await _writeImmutableFile(manifestFile, manifestBytes);

    return LegacyInvoiceSnapshot(
      sourceKey: sourceKey,
      sourceExists: raw != null,
      sha256: digest,
      byteLength: bytes.length,
      capturedAt: capturedAt,
      rawFile: rawFile,
      manifestFile: manifestFile,
    );
  }

  /// Exports a verified snapshot as an immutable directory package.
  ///
  /// An existing identical package is safely reused. A partial or corrupt
  /// package is rejected and is never overwritten.
  Future<LegacyInvoiceSnapshot> exportSnapshot({
    required LegacyInvoiceSnapshot snapshot,
    required Directory destinationDirectory,
  }) async {
    final source = await _readPackage(snapshot.manifestFile);
    if (source.rawFile.absolute.path != snapshot.rawFile.absolute.path ||
        source.sourceKey != snapshot.sourceKey ||
        source.sha256 != snapshot.sha256 ||
        source.byteLength != snapshot.byteLength ||
        source.sourceExists != snapshot.sourceExists ||
        source.capturedAt != snapshot.capturedAt) {
      throw StateError(
        'The supplied snapshot metadata does not match its files.',
      );
    }

    return _copyPackage(
      source: source,
      destinationDirectory: destinationDirectory,
    );
  }

  /// Restores an exported package into an isolated staging directory.
  ///
  /// The manifest and raw bytes are validated before any destination package
  /// is accepted. This method never accesses or modifies SharedPreferences.
  Future<LegacyInvoiceSnapshot> restoreExport({
    required File manifestFile,
    required Directory stagingDirectory,
  }) async {
    final source = await _readPackage(manifestFile);
    if (p.equals(
      p.normalize(manifestFile.parent.absolute.path),
      p.normalize(stagingDirectory.absolute.path),
    )) {
      throw ArgumentError('Restore requires a separate staging directory.');
    }
    return _copyPackage(source: source, destinationDirectory: stagingDirectory);
  }

  Future<LegacyInvoiceSnapshot> _copyPackage({
    required LegacyInvoiceSnapshot source,
    required Directory destinationDirectory,
  }) async {
    await destinationDirectory.create(recursive: true);
    final packageName = _packageName(source);
    final destination = Directory(
      p.join(destinationDirectory.path, packageName),
    );

    if (await destination.exists()) {
      final existingManifest = File(
        p.join(destination.path, p.basename(source.manifestFile.path)),
      );
      final existing = await _readPackage(existingManifest);
      if (existing.sha256 != source.sha256 ||
          existing.byteLength != source.byteLength ||
          existing.sourceExists != source.sourceExists ||
          existing.capturedAt != source.capturedAt) {
        throw StateError(
          'An existing snapshot package failed integrity checks.',
        );
      }
      return existing;
    }

    final temporary = await destinationDirectory.createTemp(
      '.$packageName.tmp-',
    );
    try {
      final rawBytes = await source.rawFile.readAsBytes();
      final manifestBytes = await source.manifestFile.readAsBytes();
      final temporaryRaw = File(
        p.join(temporary.path, p.basename(source.rawFile.path)),
      );
      final temporaryManifest = File(
        p.join(temporary.path, p.basename(source.manifestFile.path)),
      );
      await temporaryRaw.writeAsBytes(rawBytes, flush: true);
      await temporaryManifest.writeAsBytes(manifestBytes, flush: true);

      final verified = await _readPackage(temporaryManifest);
      if (verified.sha256 != source.sha256 ||
          verified.byteLength != source.byteLength ||
          verified.sourceExists != source.sourceExists) {
        throw StateError('The copied snapshot package failed verification.');
      }

      // Directory rename keeps the raw file and manifest together. The
      // destination is checked first and is never intentionally replaced.
      if (await destination.exists()) {
        throw StateError('The snapshot destination already exists.');
      }
      await temporary.rename(destination.path);
      return await _readPackage(
        File(p.join(destination.path, p.basename(source.manifestFile.path))),
      );
    } finally {
      if (await temporary.exists()) {
        await temporary.delete(recursive: true);
      }
    }
  }

  Future<LegacyInvoiceSnapshot> _readPackage(File manifestFile) async {
    if (!await manifestFile.exists()) {
      throw StateError('The snapshot manifest does not exist.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(await manifestFile.readAsString());
    } on FormatException {
      throw StateError('The snapshot manifest is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw StateError('The snapshot manifest has an invalid structure.');
    }

    final manifest = decoded;
    final formatVersion = manifest['formatVersion'];
    final manifestSourceKey = manifest['sourceKey'];
    final sourceExists = manifest['sourceExists'];
    final digest = manifest['sha256'];
    final byteLength = manifest['byteLength'];
    final capturedAtText = manifest['capturedAt'];
    final rawFileName = manifest['rawFileName'];

    if (formatVersion != _manifestFormatVersion ||
        manifestSourceKey != sourceKey ||
        sourceExists is! bool ||
        digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        byteLength is! int ||
        byteLength < 0 ||
        capturedAtText is! String ||
        rawFileName != 'saved-invoices-$digest.raw') {
      throw StateError('The snapshot manifest failed validation.');
    }

    final capturedAt = DateTime.tryParse(capturedAtText);
    if (capturedAt == null) {
      throw StateError('The snapshot capture timestamp is invalid.');
    }

    final rawFile = File(p.join(manifestFile.parent.path, rawFileName));
    if (!await rawFile.exists()) {
      throw StateError('The raw snapshot file does not exist.');
    }
    final rawBytes = await rawFile.readAsBytes();
    if (rawBytes.length != byteLength ||
        sha256.convert(rawBytes).toString() != digest) {
      throw StateError('The raw invoice snapshot failed integrity checks.');
    }

    return LegacyInvoiceSnapshot(
      sourceKey: sourceKey,
      sourceExists: sourceExists,
      sha256: digest,
      byteLength: byteLength,
      capturedAt: capturedAt.toUtc(),
      rawFile: rawFile,
      manifestFile: manifestFile,
    );
  }

  String _packageName(LegacyInvoiceSnapshot snapshot) =>
      'saved-invoices-${snapshot.sha256}-${snapshot.sourceExists ? 'present' : 'missing'}';

  Future<String?> _readSharedPreference() async {
    return (await SharedPreferences.getInstance()).getString(sourceKey);
  }

  Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'migration-snapshots'));
  }

  Future<void> _writeImmutableFile(File file, List<int> bytes) async {
    if (await file.exists()) {
      final existing = await file.readAsBytes();
      if (_bytesEqual(existing, bytes)) return;
      throw StateError('An existing snapshot manifest cannot be overwritten.');
    }

    final temporary = File('${file.path}.tmp');
    try {
      if (await temporary.exists()) {
        throw StateError('A previous incomplete snapshot write exists.');
      }
      await temporary.writeAsBytes(bytes, flush: true);
      final written = await temporary.readAsBytes();
      if (!_bytesEqual(written, bytes)) {
        throw StateError('The snapshot manifest failed verification.');
      }
      if (await file.exists()) {
        throw StateError('The snapshot manifest destination already exists.');
      }
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) {
        await temporary.delete();
      }
    }
  }

  Future<void> _writeAndVerifyRawFile(
    File file,
    List<int> bytes,
    String expectedDigest,
  ) async {
    if (await file.exists()) {
      final existingBytes = await file.readAsBytes();
      if (sha256.convert(existingBytes).toString() == expectedDigest &&
          existingBytes.length == bytes.length) {
        return;
      }
      throw StateError('An existing snapshot file failed integrity checks.');
    }

    final temporary = File('${file.path}.tmp');
    try {
      if (await temporary.exists()) {
        throw StateError('A previous incomplete snapshot write exists.');
      }
      await temporary.writeAsBytes(bytes, flush: true);
      final writtenBytes = await temporary.readAsBytes();
      if (writtenBytes.length != bytes.length ||
          sha256.convert(writtenBytes).toString() != expectedDigest) {
        throw StateError('The raw invoice snapshot failed verification.');
      }
      if (await file.exists()) {
        throw StateError('The raw snapshot destination already exists.');
      }
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) {
        await temporary.delete();
      }
    }
  }
}

/// Compares byte lists without relying on object identity.
bool _bytesEqual(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}
