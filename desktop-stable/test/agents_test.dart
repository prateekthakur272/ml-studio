import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ml_studio_desktop/app/app.dart';
import 'package:ml_studio_desktop/app/window_manager.dart';
import 'package:ml_studio_desktop/features/agents/agents_controller.dart';
import 'package:ml_studio_desktop/features/agents/agents_page.dart';
import 'package:ml_studio_desktop/features/models/models_controller.dart';
import 'package:ml_studio_desktop/features/projects/projects_controller.dart';
import 'package:ml_studio_desktop/features/settings/runtime_view.dart';
import 'package:ml_studio_desktop/features/tasks/tasks_controller.dart';
import 'package:ml_studio_desktop/theme/theme.dart';
import 'package:ml_studio_ipc/ml_studio_ipc.dart';

import 'support.dart';

/// The host's server, in memory: what the page and the question do to it.
class _Backend implements AgentsBackend {
  var _status = const AgentsStatus(token: 'tok-1', dataDir: '/data');
  final _changes = StreamController<AgentsStatus>.broadcast();
  final answers = <(int, AgentDecision)>[];
  final revoked = <String>[];
  var tokens = 1;

  void push(AgentsStatus next) {
    _status = next;
    _changes.add(next);
  }

  AgentsStatus _on(List<AgentGrant> always) => AgentsStatus(
    enabled: true,
    url: 'http://127.0.0.1:47619/mcp',
    token: 'tok-$tokens',
    dataDir: '/data',
    always: always,
  );

  @override
  Future<AgentsStatus> status() async => _status;

  @override
  Future<AgentsStatus> setEnabled(bool enabled) async => _status = enabled
      ? _on(_status.always)
      : const AgentsStatus(token: 'tok-1');

  @override
  Future<AgentsStatus> rotateToken() async {
    tokens++;
    return _status = _on(_status.always);
  }

  @override
  Future<AgentsStatus> answer(int id, AgentDecision decision) async {
    answers.add((id, decision));
    return _status = AgentsStatus(
      enabled: true,
      url: _status.url,
      token: _status.token,
      dataDir: '/data',
      always: decision == AgentDecision.always
          ? [(project: '/p/demo', tool: 'files_write')]
          : _status.always,
    );
  }

  @override
  Future<AgentsStatus> revoke(String project, String tool) async {
    revoked.add('$tool@$project');
    return _status = _on(const []);
  }

  @override
  Stream<AgentsStatus> changes() => _changes.stream;
}

AgentsStatus _asking() => const AgentsStatus(
  enabled: true,
  url: 'http://127.0.0.1:47619/mcp',
  token: 'tok-1',
  dataDir: '/data',
  pending: [
    AgentRequest(
      id: 7,
      tool: 'files_write',
      project: '/p/demo',
      summary: '{"path":"train.py"}',
      client: 'claude-code',
    ),
  ],
);

void main() {
  testWidgets(
    'the Agents page is off until switched on, then shows how to connect',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = _Backend();
      final agents = AgentsController(backend);
      final fake = FakeServices(agents: agents);
      await tester.pumpWidget(
        withServices(
          fake,
          RuntimeView(
            worker: WorkerManager(null),
            themeController: ThemeController(ThemeMode.light),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('settings-agents')));
      await tester.pumpAndSettle();
      expect(find.text('Let an agent use ML Studio'), findsOneWidget);
      expect(find.text('Off'), findsOneWidget);
      expect(find.byKey(const ValueKey('copy-claude-code')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('agents-enabled')));
      await tester.pumpAndSettle();
      expect(find.text('On'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('copy-claude-code')));
      expect(
        fake.copied.single,
        'claude mcp add --transport http mlstudio http://127.0.0.1:47619/mcp '
        '--header "Authorization: Bearer tok-1"',
      );
      await tester.tap(find.byKey(const ValueKey('copy-stdio')));
      expect(fake.copied.last, contains('"args": ["--data-dir", "/data"]'));
      await tester.tap(find.byKey(const ValueKey('copy-token')));
      expect(fake.copied.last, 'tok-1');

      await tester.ensureVisible(find.byKey(const ValueKey('rotate-token')));
      await tester.tap(find.byKey(const ValueKey('rotate-token')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('copy-token')));
      expect(
        fake.copied.last,
        'tok-2',
        reason: 'the old token is not shown again',
      );

      await tester.tap(find.byKey(const ValueKey('agents-enabled')));
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
    },
  );

  testWidgets('what was allowed for good is listed and can be taken back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final backend = _Backend();
    final agents = AgentsController(backend);
    final fake = FakeServices(agents: agents);
    await tester.pumpWidget(
      withServices(
        fake,
        RuntimeView(
          worker: WorkerManager(null),
          themeController: ThemeController(ThemeMode.light),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('settings-agents')));
    await tester.pumpAndSettle();
    backend.push(
      AgentsStatus.fromJson({
        'enabled': true,
        'url': 'http://127.0.0.1:1/mcp',
        'token': 'x',
        'always': [
          {'project': '/p/demo', 'tool': 'files_write'},
        ],
        'clients': [
          {'name': 'claude-code'},
        ],
        'log': [
          {
            'at': 0,
            'tool': 'files_read',
            'client': 'claude-code',
            'outcome': 'read',
          },
          {
            'at': 1,
            'tool': 'run_start',
            'client': 'claude-code',
            'outcome': 'denied',
          },
        ],
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('files_write in /p/demo'), findsOneWidget);
    expect(find.text('Connected: claude-code'), findsOneWidget);
    expect(find.text('denied'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('revoke-files_write')),
    );
    await tester.tap(find.byKey(const ValueKey('revoke-files_write')));
    await tester.pumpAndSettle();
    expect(backend.revoked, ['files_write@/p/demo']);
    expect(find.text('files_write in /p/demo'), findsNothing);
  });

  testWidgets(
    'a call that needs the person opens a question over the app, and the answer goes back',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = _Backend();
      final agents = AgentsController(backend);
      final fake = FakeServices(agents: agents);
      final log = quietLog();
      final worker = WorkerManager(null);
      final projects = ProjectsController(MemoryProjects(), log);
      await projects.load();
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work',
          models: ModelsController(MemoryArtifacts(), worker, log),
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
          services: fake.services,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('An agent asks to act'), findsNothing);

      backend.push(_asking());
      await tester.pumpAndSettle();
      expect(find.text('An agent asks to act'), findsOneWidget);
      expect(
        find.text('claude-code wants to write a file in the project.'),
        findsOneWidget,
      );
      expect(find.text('{"path":"train.py"}'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('agent-always')));
      await tester.pumpAndSettle();
      expect(backend.answers, [(7, AgentDecision.always)]);
      expect(find.text('An agent asks to act'), findsNothing);
    },
  );

  testWidgets(
    'a question that was answered or timed out elsewhere goes away by itself',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = _Backend();
      final agents = AgentsController(backend);
      final fake = FakeServices(agents: agents);
      final log = quietLog();
      final worker = WorkerManager(null);
      final projects = ProjectsController(MemoryProjects(), log);
      await projects.load();
      await tester.pumpWidget(
        MlStudioApp(
          projects: projects,
          tasks: TasksController(MemoryTasks(), worker, log),
          log: log,
          pickDirectory: () async => '/work',
          models: ModelsController(MemoryArtifacts(), worker, log),
          pickModelFile: () async => null,
          windowController: const DesktopWindowController(nativeChrome: false),
          services: fake.services,
        ),
      );
      await tester.pumpAndSettle();
      backend.push(_asking());
      await tester.pumpAndSettle();
      expect(find.text('An agent asks to act'), findsOneWidget);
      backend.push(const AgentsStatus(enabled: true, token: 'tok-1'));
      await tester.pumpAndSettle();
      expect(find.text('An agent asks to act'), findsNothing);
      expect(
        backend.answers,
        isEmpty,
        reason: 'nothing was answered for the person',
      );
    },
  );

  test('the host status is read as the page needs it', () {
    final s = AgentsStatus.fromJson({
      'enabled': true,
      'url': 'http://127.0.0.1:47619/mcp',
      'token': 't',
      'dataDir': '/d',
      'problem': null,
      'clients': [
        {'name': 'a', 'lastSeen': 1},
      ],
      'pending': [
        {
          'id': 3,
          'tool': 'run_start',
          'project': null,
          'summary': '{}',
          'client': 'a',
          'createdAt': 1,
        },
      ],
      'always': [],
      'log': [],
    });
    expect(s.pending.single.id, 3);
    expect(s.pending.single.project, isNull);
    expect(s.clients, ['a']);
    expect(claudeCodeCommand(s), contains('Bearer t'));
  });
}
