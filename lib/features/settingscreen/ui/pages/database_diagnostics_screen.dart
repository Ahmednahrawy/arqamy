import 'dart:async';
import 'dart:io';

import 'package:arqamy/app/widgets/arqamy_app_bar.dart';
import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/core/services/full_database_backup_service.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class DatabaseDiagnosticsScreen extends StatefulWidget {
  const DatabaseDiagnosticsScreen({
    super.key,
    this.backupService,
    this.backupSourceDirectory,
  });

  final FullDatabaseBackupService? backupService;
  final Directory? backupSourceDirectory;

  @override
  State<DatabaseDiagnosticsScreen> createState() =>
      _DatabaseDiagnosticsScreenState();
}

class _DatabaseDiagnosticsScreenState extends State<DatabaseDiagnosticsScreen> {
  DatabaseSessionHost? _host;
  FullDatabaseBackupService? _backupService;
  List<DatabaseBackupCatalogEntry> _catalogEntries =
      const <DatabaseBackupCatalogEntry>[];
  final Map<String, DatabaseRestoreCandidateValidationResult>
  _restoreEligibility = {};
  bool _catalogLoading = false;
  bool _creatingBackup = false;
  int _catalogLoadToken = 0;
  _BackupSuccessDetails? _successDetails;
  String? _creationError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = context.read<DatabaseSessionHost>();
    if (identical(_host, host)) return;
    _host?.removeListener(_handleHostChanged);
    _host = host;
    _host!.addListener(_handleHostChanged);
    _resolveBackupService();
  }

  @override
  void dispose() {
    _catalogLoadToken++;
    _host?.removeListener(_handleHostChanged);
    super.dispose();
  }

  void _handleHostChanged() {
    if (!mounted) return;
    setState(() {
      _resolveBackupService();
      if (_host?.state != DatabaseSessionState.ready) {
        _creatingBackup = false;
        _catalogLoading = false;
        _catalogLoadToken++;
      }
    });
  }

  void _resolveBackupService() {
    final host = _host;
    if (host == null) return;
    if (widget.backupService != null) {
      _backupService = widget.backupService;
    } else if (host.state == DatabaseSessionState.ready) {
      _backupService = host.session.backupService;
    } else {
      _backupService = null;
    }

    if (host.state == DatabaseSessionState.ready &&
        !_catalogLoading &&
        _catalogEntries.isEmpty) {
      unawaited(_loadCatalog());
    }
  }

  Future<void> _loadCatalog() async {
    final host = _host;
    final service = _backupService;
    if (host == null ||
        service == null ||
        host.state != DatabaseSessionState.ready) {
      return;
    }

    final token = ++_catalogLoadToken;
    if (mounted) {
      setState(() {
        _catalogLoading = true;
      });
    }

    try {
      final entries = await service.listBackups(
        sourceDirectory: widget.backupSourceDirectory,
      );
      final eligibility = <String, DatabaseRestoreCandidateValidationResult>{};
      for (final entry in entries) {
        if (!entry.isVerified) continue;
        final result = await service.validateRestoreCandidate(entry.backupFile);
        eligibility[entry.backupFile.path] = result;
      }

      if (!mounted ||
          token != _catalogLoadToken ||
          !identical(_host, host) ||
          host.state != DatabaseSessionState.ready) {
        return;
      }
      setState(() {
        final sortedEntries = List<DatabaseBackupCatalogEntry>.from(entries);
        sortedEntries.sort((left, right) {
          final leftDate = left.createdAt;
          final rightDate = right.createdAt;
          if (leftDate == null && rightDate != null) return 1;
          if (leftDate != null && rightDate == null) return -1;
          if (leftDate != null && rightDate != null) {
            final byDate = rightDate.compareTo(leftDate);
            if (byDate != 0) return byDate;
          }
          return right.backupFile.path.compareTo(left.backupFile.path);
        });
        _catalogEntries = List.unmodifiable(sortedEntries);
        _restoreEligibility
          ..clear()
          ..addAll(eligibility);
        _catalogLoading = false;
      });
    } catch (error) {
      if (!mounted ||
          token != _catalogLoadToken ||
          !identical(_host, host) ||
          host.state != DatabaseSessionState.ready) {
        return;
      }
      setState(() {
        _catalogEntries = const <DatabaseBackupCatalogEntry>[];
        _restoreEligibility.clear();
        _catalogLoading = false;
        _creationError = 'Could not load backup catalog: $error';
      });
    }
  }

  Future<void> _createBackup() async {
    final host = _host;
    final service = _backupService;
    if (!mounted ||
        host == null ||
        service == null ||
        host.state != DatabaseSessionState.ready ||
        !host.coordinator.isAcceptingOperations ||
        _creatingBackup) {
      return;
    }

    final stopwatch = Stopwatch()..start();
    setState(() {
      _creatingBackup = true;
      _successDetails = null;
      _creationError = null;
    });

    try {
      final file = await host.coordinator.run(() => service.createBackup());
      stopwatch.stop();
      final fileSize = await file.length();
      if (!mounted ||
          !identical(_host, host) ||
          host.state != DatabaseSessionState.ready) {
        return;
      }

      setState(() {
        _creatingBackup = false;
        _successDetails = _BackupSuccessDetails(
          file: file,
          manifestFile: FullDatabaseBackupService.manifestFileFor(file),
          fileSizeBytes: fileSize,
          duration: stopwatch.elapsed,
        );
      });
      await _loadCatalog();
    } catch (error) {
      stopwatch.stop();
      if (!mounted || !identical(_host, host)) return;
      setState(() {
        _creatingBackup = false;
        _creationError = 'Database backup failed: $error';
      });
    }
  }

  String _stateLabel(S strings, DatabaseSessionState state) {
    return switch (state) {
      DatabaseSessionState.ready => strings.database_diagnostics_state_ready,
      DatabaseSessionState.recovering =>
        strings.database_diagnostics_state_recovering,
      DatabaseSessionState.failed => strings.database_diagnostics_state_failed,
      DatabaseSessionState.closed => strings.database_diagnostics_state_closed,
    };
  }

  String _filename(File file) =>
      file.uri.pathSegments.isEmpty ? file.path : file.uri.pathSegments.last;

  String _formatFileSize(S strings, int bytes) {
    if (bytes < 1024) return '$bytes ${strings.database_diagnostics_bytes}';
    if (bytes < 1024 * 1024) {
      final kilobytes = (bytes / 1024).toStringAsFixed(1);
      return '$kilobytes ${strings.database_diagnostics_kilobytes}';
    }
    final megabytes = (bytes / (1024 * 1024)).toStringAsFixed(1);
    return '$megabytes ${strings.database_diagnostics_megabytes}';
  }

  String _formatTimestamp(DateTime timestamp) {
    final local = timestamp.toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${twoDigits(local.month)}-${twoDigits(local.day)} '
        '${twoDigits(local.hour)}:${twoDigits(local.minute)}:${twoDigits(local.second)}';
  }

  Widget _catalogStatusRow({
    required S strings,
    required String label,
    required bool isPositive,
    required String status,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isPositive ? Icons.check_circle_outline : Icons.error_outline,
            size: 16,
            color: isPositive ? colors.primary : colors.error,
          ),
          const SizedBox(width: 6),
          Expanded(child: Text('$label: $status')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();

    final host = context.read<DatabaseSessionHost>();
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final strings = S.of(context);
        final coordinator = host.coordinator;
        return Scaffold(
          appBar: ArqamyAppBar(
            title: strings.database_diagnostics_title,
            showDrawerButton: false,
            leading: const SizedBox.shrink(),
          ),
          body: ListView(
            children: [
              ListTile(
                title: Text(strings.database_diagnostics_state),
                subtitle: Text(_stateLabel(strings, host.state)),
              ),
              ListTile(
                title: Text(strings.database_diagnostics_path),
                subtitle: SelectableText(
                  host.databasePath,
                  textDirection: TextDirection.ltr,
                ),
              ),
              ListTile(
                title: Text(strings.database_diagnostics_generation),
                subtitle: Text('${host.generation}'),
              ),
              ListTile(
                title: Text(strings.database_diagnostics_active_operations),
                subtitle: Text('${coordinator.activeOperations}'),
              ),
              ListTile(
                title: Text(strings.database_diagnostics_accepting_operations),
                subtitle: Text(
                  coordinator.isAcceptingOperations ? strings.yes : strings.no,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('database-diagnostics-create-backup'),
                      onPressed:
                          host.state == DatabaseSessionState.ready &&
                              coordinator.isAcceptingOperations &&
                              !_creatingBackup
                          ? _createBackup
                          : null,
                      icon: _creatingBackup
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.backup_outlined),
                      label: Text(
                        _creatingBackup
                            ? strings.database_diagnostics_creating_backup
                            : strings.database_diagnostics_create_backup,
                      ),
                    ),
                    if (_successDetails != null) ...[
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                strings.database_diagnostics_backup_created,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                '${strings.database_diagnostics_filename}: '
                                '${_filename(_successDetails!.file)}',
                              ),
                              SelectableText(
                                '${strings.database_diagnostics_backup_path}: '
                                '${_successDetails!.file.path}',
                              ),
                              SelectableText(
                                '${strings.database_diagnostics_manifest_path}: '
                                '${_successDetails!.manifestFile.path}',
                              ),
                              Text(
                                '${strings.database_diagnostics_file_size}: '
                                '${_formatFileSize(strings, _successDetails!.fileSizeBytes)}',
                              ),
                              Text(
                                '${strings.database_diagnostics_creation_duration}: '
                                '${_successDetails!.duration.inMilliseconds} ms',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_creationError != null) ...[
                      const SizedBox(height: 8),
                      Card(
                        color: Theme.of(context).colorScheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            _creationError!,
                            style: TextStyle(
                              color: Theme.of(
                                context,
                              ).colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  strings.database_diagnostics_backup_catalog,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (_catalogLoading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_catalogEntries.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    strings.database_diagnostics_empty_catalog,
                    textAlign: TextAlign.center,
                  ),
                )
              else
                for (final entry in _catalogEntries)
                  Builder(
                    builder: (context) {
                      final verification = entry.verification;
                      final eligibility =
                          _restoreEligibility[entry.backupFile.path];
                      final isRestoreEligible = eligibility?.isValid ?? false;
                      final restoreFailure =
                          eligibility?.failureReason ??
                          (!entry.isVerified
                              ? verification.failureReason
                              : null);
                      final sizeBytes =
                          entry.fileSizeBytes ??
                          verification.fileSizeBytes ??
                          0;
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SelectableText(
                                _filename(entry.backupFile),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${strings.database_diagnostics_created_at}: '
                                '${entry.createdAt == null ? strings.database_diagnostics_unknown : _formatTimestamp(entry.createdAt!)}',
                              ),
                              Text(
                                '${strings.database_diagnostics_file_size}: '
                                '${_formatFileSize(strings, sizeBytes)}',
                              ),
                              Text(
                                '${strings.database_diagnostics_schema_version}: '
                                '${entry.databaseSchemaVersion?.toString() ?? strings.database_diagnostics_unknown}',
                              ),
                              _catalogStatusRow(
                                strings: strings,
                                label: strings
                                    .database_diagnostics_checksum_status,
                                isPositive: entry.isVerified,
                                status: entry.isVerified
                                    ? strings.database_diagnostics_verified
                                    : strings.database_diagnostics_not_verified,
                              ),
                              _catalogStatusRow(
                                strings: strings,
                                label:
                                    strings.database_diagnostics_restore_status,
                                isPositive: isRestoreEligible,
                                status: isRestoreEligible
                                    ? strings
                                          .database_diagnostics_restore_eligible
                                    : strings
                                          .database_diagnostics_not_restore_eligible,
                              ),
                              if (!entry.isVerified || !isRestoreEligible)
                                Text(
                                  '${strings.database_diagnostics_failure_reason}: '
                                  '${restoreFailure ?? verification.failureReason ?? strings.database_diagnostics_unknown}',
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
            ],
          ),
        );
      },
    );
  }
}

class _BackupSuccessDetails {
  const _BackupSuccessDetails({
    required this.file,
    required this.manifestFile,
    required this.fileSizeBytes,
    required this.duration,
  });

  final File file;
  final File manifestFile;
  final int fileSizeBytes;
  final Duration duration;
}
