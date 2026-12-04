import 'dart:convert';
import 'dart:io';

import 'package:arqamy/core/services/legacy_invoice_snapshot_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'arqamy_legacy_snapshot_test_',
    );
  });

  tearDown(() async {
    await temporaryDirectory.delete(recursive: true);
  });

  test('preserves the exact raw preference and verifies its SHA-256', () async {
    const raw = ' [ { "id" : "legacy", "unknown": true } ] \n';
    final service = LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: temporaryDirectory,
      clock: () => DateTime.utc(2026, 11, 25, 12),
    );

    final snapshot = await service.capture();

    expect(await snapshot.rawFile.readAsString(), raw);
    expect(snapshot.sourceExists, isTrue);
    expect(snapshot.byteLength, utf8.encode(raw).length);
    expect(snapshot.sha256, sha256.convert(utf8.encode(raw)).toString());
    expect(snapshot.capturedAt, DateTime.utc(2026, 11, 25, 12));

    final manifest =
        jsonDecode(await snapshot.manifestFile.readAsString())
            as Map<String, dynamic>;
    expect(manifest['sourceKey'], 'saved_invoices');
    expect(manifest['sourceExists'], isTrue);
    expect(manifest['sha256'], snapshot.sha256);
    expect(manifest['byteLength'], snapshot.byteLength);
  });

  test('distinguishes a missing preference from an empty preference', () async {
    final missing = await LegacyInvoiceSnapshotService(
      readSource: () async => null,
      directory: temporaryDirectory,
    ).capture();
    final empty = await LegacyInvoiceSnapshotService(
      readSource: () async => '',
      directory: temporaryDirectory,
    ).capture();

    expect(missing.sourceExists, isFalse);
    expect(empty.sourceExists, isTrue);
    expect(missing.sha256, empty.sha256);
    expect(missing.manifestFile.path, isNot(empty.manifestFile.path));
    expect(await missing.rawFile.readAsBytes(), isEmpty);
    expect(await empty.rawFile.readAsBytes(), isEmpty);

    final missingManifest =
        jsonDecode(await missing.manifestFile.readAsString())
            as Map<String, dynamic>;
    final emptyManifest =
        jsonDecode(await empty.manifestFile.readAsString())
            as Map<String, dynamic>;
    expect(missingManifest['sourceExists'], isFalse);
    expect(emptyManifest['sourceExists'], isTrue);
  });

  test('reuses a verified content-addressed raw snapshot', () async {
    const raw = '[{"id":"same"}]';
    final service = LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: temporaryDirectory,
    );

    final first = await service.capture();
    final second = await service.capture();

    expect(second.rawFile.path, first.rawFile.path);
    expect(await second.rawFile.readAsString(), raw);
  });

  test('fails rather than trusting a corrupt existing snapshot', () async {
    const raw = '[{"id":"source"}]';
    final digest = sha256.convert(utf8.encode(raw)).toString();
    final existing = File(
      '${temporaryDirectory.path}/saved-invoices-$digest.raw',
    );
    await existing.writeAsString('corrupt');

    final service = LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: temporaryDirectory,
    );

    await expectLater(service.capture(), throwsStateError);
  });

  test('does not create a snapshot if reading the source fails', () async {
    final service = LegacyInvoiceSnapshotService(
      readSource: () async => throw StateError('read failed'),
      directory: temporaryDirectory,
    );

    await expectLater(service.capture(), throwsStateError);
    expect(await temporaryDirectory.list().toList(), isEmpty);
  });

  test(
    'exports and restores exact bytes without changing the source',
    () async {
      const raw = ' \n[ { "id": "one", "extra": [1, 2] } ] \t';
      final service = LegacyInvoiceSnapshotService(
        readSource: () async => raw,
        directory: Directory('${temporaryDirectory.path}/private'),
        clock: () => DateTime.utc(2026, 12, 1, 8),
      );
      final snapshot = await service.capture();
      final sourceBefore = await snapshot.rawFile.readAsBytes();

      final exported = await service.exportSnapshot(
        snapshot: snapshot,
        destinationDirectory: Directory('${temporaryDirectory.path}/external'),
      );
      final restored = await service.restoreExport(
        manifestFile: exported.manifestFile,
        stagingDirectory: Directory('${temporaryDirectory.path}/staging'),
      );

      expect(await exported.rawFile.readAsBytes(), sourceBefore);
      expect(await restored.rawFile.readAsBytes(), sourceBefore);
      expect(await restored.rawFile.readAsString(), raw);
      expect(restored.sha256, snapshot.sha256);
      expect(restored.byteLength, snapshot.byteLength);
      expect(restored.sourceExists, isTrue);
      expect(restored.capturedAt, snapshot.capturedAt);
      expect(snapshot.rawFile.path, isNot(restored.rawFile.path));
      expect(await snapshot.rawFile.readAsBytes(), sourceBefore);
    },
  );

  test(
    'export and restore preserve missing versus empty source state',
    () async {
      final missing = await LegacyInvoiceSnapshotService(
        readSource: () async => null,
        directory: Directory('${temporaryDirectory.path}/missing-private'),
      ).capture();
      final empty = await LegacyInvoiceSnapshotService(
        readSource: () async => '',
        directory: Directory('${temporaryDirectory.path}/empty-private'),
      ).capture();

      final missingExport = await LegacyInvoiceSnapshotService().exportSnapshot(
        snapshot: missing,
        destinationDirectory: Directory('${temporaryDirectory.path}/external'),
      );
      final emptyExport = await LegacyInvoiceSnapshotService().exportSnapshot(
        snapshot: empty,
        destinationDirectory: Directory('${temporaryDirectory.path}/external'),
      );

      expect(missingExport.sourceExists, isFalse);
      expect(emptyExport.sourceExists, isTrue);
      expect(missingExport.sha256, emptyExport.sha256);
      expect(
        missingExport.manifestFile.path,
        isNot(emptyExport.manifestFile.path),
      );

      final missingRestore = await LegacyInvoiceSnapshotService().restoreExport(
        manifestFile: missingExport.manifestFile,
        stagingDirectory: Directory('${temporaryDirectory.path}/restore'),
      );
      final emptyRestore = await LegacyInvoiceSnapshotService().restoreExport(
        manifestFile: emptyExport.manifestFile,
        stagingDirectory: Directory('${temporaryDirectory.path}/restore'),
      );
      expect(missingRestore.sourceExists, isFalse);
      expect(emptyRestore.sourceExists, isTrue);
    },
  );

  test(
    'repeated export and restore reuse verified immutable packages',
    () async {
      const raw = '[{"id":"repeat"}]';
      final service = LegacyInvoiceSnapshotService(
        readSource: () async => raw,
        directory: Directory('${temporaryDirectory.path}/private'),
      );
      final snapshot = await service.capture();
      final exportDirectory = Directory('${temporaryDirectory.path}/external');
      final firstExport = await service.exportSnapshot(
        snapshot: snapshot,
        destinationDirectory: exportDirectory,
      );
      final secondExport = await service.exportSnapshot(
        snapshot: snapshot,
        destinationDirectory: exportDirectory,
      );

      expect(secondExport.rawFile.path, firstExport.rawFile.path);
      expect(await exportDirectory.list().length, 1);

      final stagingDirectory = Directory('${temporaryDirectory.path}/staging');
      final firstRestore = await service.restoreExport(
        manifestFile: firstExport.manifestFile,
        stagingDirectory: stagingDirectory,
      );
      final secondRestore = await service.restoreExport(
        manifestFile: firstExport.manifestFile,
        stagingDirectory: stagingDirectory,
      );
      expect(secondRestore.rawFile.path, firstRestore.rawFile.path);
      expect(await stagingDirectory.list().length, 1);
    },
  );

  test('rejects a corrupt exported raw file without restoring it', () async {
    const raw = '[{"id":"tamper"}]';
    final service = LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: Directory('${temporaryDirectory.path}/private'),
    );
    final snapshot = await service.capture();
    final exported = await service.exportSnapshot(
      snapshot: snapshot,
      destinationDirectory: Directory('${temporaryDirectory.path}/external'),
    );
    await exported.rawFile.writeAsString('truncated');

    final staging = Directory('${temporaryDirectory.path}/staging');
    await expectLater(
      service.restoreExport(
        manifestFile: exported.manifestFile,
        stagingDirectory: staging,
      ),
      throwsStateError,
    );
    expect(await staging.exists(), isFalse);
  });

  test('rejects a manifest whose digest metadata was altered', () async {
    const raw = '[{"id":"manifest"}]';
    final service = LegacyInvoiceSnapshotService(
      readSource: () async => raw,
      directory: Directory('${temporaryDirectory.path}/private'),
    );
    final snapshot = await service.capture();
    final altered =
        jsonDecode(await snapshot.manifestFile.readAsString())
            as Map<String, dynamic>;
    altered['byteLength'] = snapshot.byteLength + 1;
    await snapshot.manifestFile.writeAsString(jsonEncode(altered));

    await expectLater(
      service.exportSnapshot(
        snapshot: snapshot,
        destinationDirectory: Directory('${temporaryDirectory.path}/external'),
      ),
      throwsStateError,
    );
    expect(
      await Directory('${temporaryDirectory.path}/external').exists(),
      isFalse,
    );
  });

  test(
    'rejects an existing corrupt package instead of overwriting it',
    () async {
      const raw = '[{"id":"collision"}]';
      final service = LegacyInvoiceSnapshotService(
        readSource: () async => raw,
        directory: Directory('${temporaryDirectory.path}/private'),
      );
      final snapshot = await service.capture();
      final destination = Directory('${temporaryDirectory.path}/external');
      final package = Directory(
        '${destination.path}/saved-invoices-${snapshot.sha256}-present',
      );
      await package.create(recursive: true);
      await File(
        '${package.path}/saved-invoices-${snapshot.sha256}-present.json',
      ).writeAsString('{}');

      await expectLater(
        service.exportSnapshot(
          snapshot: snapshot,
          destinationDirectory: destination,
        ),
        throwsStateError,
      );
      expect(
        await File(
          '${package.path}/saved-invoices-${snapshot.sha256}-present.json',
        ).readAsString(),
        '{}',
      );
    },
  );

  test('rejects a truncated or malformed manifest', () async {
    final manifest = File('${temporaryDirectory.path}/broken.json');
    await manifest.writeAsString('{not-json');

    await expectLater(
      LegacyInvoiceSnapshotService().restoreExport(
        manifestFile: manifest,
        stagingDirectory: Directory('${temporaryDirectory.path}/staging'),
      ),
      throwsStateError,
    );
  });
}
