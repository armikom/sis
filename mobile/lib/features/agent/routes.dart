import 'package:go_router/go_router.dart';

import 'agent_help_page.dart';
import 'agent_page.dart';

/// The AI-agent (MCP) pages, which are not tied to one course: the personal token and the guide.
final List<RouteBase> agentShellRoutes = [
  GoRoute(path: '/agent/help', builder: (context, state) => const AgentHelpPage()),
  GoRoute(path: '/agent', builder: (context, state) => const AgentPage()),
];
