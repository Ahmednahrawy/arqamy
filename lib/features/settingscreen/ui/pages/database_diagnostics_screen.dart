import 'package:arqamy/core/database/database_operation_coordinator.dart';
import 'package:arqamy/core/database/database_session_host.dart';
import 'package:arqamy/generated/l10n.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class DatabaseDiagnosticsScreen extends StatelessWidget {
  const DatabaseDiagnosticsScreen({super.key});

  String _stateLabel(S strings, DatabaseSessionState state) {
    return switch (state) {
      DatabaseSessionState.ready => strings.database_diagnostics_state_ready,
      DatabaseSessionState.recovering =>
        strings.database_diagnostics_state_recovering,
      DatabaseSessionState.failed => strings.database_diagnostics_state_failed,
      DatabaseSessionState.closed => strings.database_diagnostics_state_closed,
    };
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
          appBar: AppBar(title: Text(strings.database_diagnostics_title)),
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
            ],
          ),
        );
      },
    );
  }
}
