import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

/// A call an agent made that waits for the person.
class AgentRequest {
  const AgentRequest({
    required this.id,
    required this.tool,
    required this.project,
    required this.summary,
    required this.client,
  });

  factory AgentRequest.fromJson(Map<String, Object?> json) => AgentRequest(
    id: (json['id'] as num).toInt(),
    tool: '${json['tool']}',
    project: json['project'] as String?,
    summary: '${json['summary'] ?? ''}',
    client: '${json['client'] ?? 'an agent'}',
  );

  final int id;
  final String tool;
  final String? project;
  final String summary;
  final String client;
}

/// One thing an agent asked for, as the log keeps it.
class AgentCall {
  const AgentCall({
    required this.at,
    required this.tool,
    required this.client,
    required this.outcome,
  });

  factory AgentCall.fromJson(Map<String, Object?> json) => AgentCall(
    at: DateTime.fromMillisecondsSinceEpoch((json['at'] as num).toInt()),
    tool: '${json['tool']}',
    client: '${json['client']}',
    outcome: '${json['outcome']}',
  );

  final DateTime at;
  final String tool;
  final String client;

  /// `read`, `allowed`, `denied`, `error` or `invalid`.
  final String outcome;
}

/// What the person allowed for good: a tool in a project.
typedef AgentGrant = ({String project, String tool});

class AgentsStatus {
  const AgentsStatus({
    this.enabled = false,
    this.url,
    this.token = '',
    this.dataDir = '',
    this.problem,
    this.clients = const [],
    this.pending = const [],
    this.always = const [],
    this.log = const [],
  });

  factory AgentsStatus.fromJson(Map<String, Object?> json) => AgentsStatus(
    enabled: json['enabled'] == true,
    url: json['url'] as String?,
    token: '${json['token'] ?? ''}',
    dataDir: '${json['dataDir'] ?? ''}',
    problem: json['problem'] as String?,
    clients: [
      for (final c in (json['clients'] as List? ?? const []))
        '${(c as Map)['name']}',
    ],
    pending: [
      for (final r in (json['pending'] as List? ?? const []))
        AgentRequest.fromJson((r as Map).cast<String, Object?>()),
    ],
    always: [
      for (final g in (json['always'] as List? ?? const []))
        (project: '${(g as Map)['project']}', tool: '${g['tool']}'),
    ],
    log: [
      for (final l in (json['log'] as List? ?? const []))
        AgentCall.fromJson((l as Map).cast<String, Object?>()),
    ],
  );

  final bool enabled;
  final String? url;
  final String token;
  final String dataDir;
  final String? problem;
  final List<String> clients;
  final List<AgentRequest> pending;
  final List<AgentGrant> always;
  final List<AgentCall> log;
}

enum AgentDecision { deny, once, session, always }

/// What the Agents page needs from the host, so tests can fake it.
abstract interface class AgentsBackend {
  Future<AgentsStatus> status();
  Future<AgentsStatus> setEnabled(bool enabled);
  Future<AgentsStatus> rotateToken();
  Future<AgentsStatus> answer(int id, AgentDecision decision);
  Future<AgentsStatus> revoke(String project, String tool);

  /// The status again, each time something changes (a client connects, a question comes, a call is made).
  Stream<AgentsStatus> changes();
}

/// The agents' server of the host (`crates/studio-mcp`): the `mcp_*` commands and the `mcp://changed` event.
class HostAgentsBackend implements AgentsBackend {
  HostAgentsBackend(this.host);

  final HostClient host;

  Future<AgentsStatus> _call(
    String command, [
    Map<String, Object?> args = const {},
  ]) async => AgentsStatus.fromJson(
    ((await host.call(command, args)) as Map).cast<String, Object?>(),
  );

  @override
  Future<AgentsStatus> status() => _call('mcp_status');

  @override
  Future<AgentsStatus> setEnabled(bool enabled) =>
      _call('mcp_set', {'enabled': enabled});

  @override
  Future<AgentsStatus> rotateToken() => _call('mcp_token_rotate');

  @override
  Future<AgentsStatus> answer(int id, AgentDecision decision) =>
      _call('mcp_answer', {'id': id, 'decision': decision.name});

  @override
  Future<AgentsStatus> revoke(String project, String tool) =>
      _call('mcp_revoke', {'project': project, 'tool': tool});

  @override
  Stream<AgentsStatus> changes() => host.events
      .where((e) => e.name == 'mcp://changed')
      .map((e) => AgentsStatus.fromJson((e.payload as Map).cast()));
}

/// The state of the agents' server for the screen: whether it is on, who is connected, what waits for an answer.
class AgentsController extends ChangeNotifier {
  AgentsController(this._backend) {
    _sub = _backend.changes().listen(_set);
  }

  final AgentsBackend _backend;
  StreamSubscription<AgentsStatus>? _sub;
  AgentsStatus status = const AgentsStatus();

  /// What went wrong the last time, in words for a person.
  String? error;
  var _disposed = false;

  void _set(AgentsStatus next) {
    if (_disposed) return;
    status = next;
    error = null;
    notifyListeners();
  }

  Future<void> _do(Future<AgentsStatus> Function() action) async {
    try {
      _set(await action());
    } on HostError catch (e) {
      error = e.message;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> load() => _do(_backend.status);
  Future<void> setEnabled(bool on) => _do(() => _backend.setEnabled(on));
  Future<void> rotateToken() => _do(_backend.rotateToken);
  Future<void> answer(AgentRequest request, AgentDecision decision) =>
      _do(() => _backend.answer(request.id, decision));
  Future<void> revoke(AgentGrant grant) =>
      _do(() => _backend.revoke(grant.project, grant.tool));

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    super.dispose();
  }
}
