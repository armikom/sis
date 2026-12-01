/// MCP client configuration snippets for the AI agent page (port of the web client's `agent/agent-snippets.ts`).
/// The server name in every client is "sis".
library;

import 'dart:convert';

const mcpServerName = 'sis';
const mcpTokenEnv = 'SIS_TOKEN';

/// Placeholder shown in the snippets until a token was created on this screen.
const tokenPlaceholder = 'YOUR_TOKEN';

/// (id, label) of the supported clients, in display order.
const mcpClients = <(String, String)>[
  ('claude-code', 'Claude Code'),
  ('claude-desktop', 'Claude Desktop'),
  ('vscode', 'VS Code (Copilot)'),
  ('cursor', 'Cursor'),
  ('codex', 'Codex CLI'),
  ('gemini', 'Gemini CLI'),
];

const _json = JsonEncoder.withIndent('  ');

/// Where the text goes and the text itself, for one client.
({String where, String text}) agentSnippet(String client, String url, String token) {
  const name = mcpServerName;
  final auth = 'Bearer $token';
  switch (client) {
    case 'claude-code':
      return (
        where: 'Run in a terminal / Terminalde çalıştır:',
        text: 'claude mcp add --transport http --scope user $name $url \\\n  --header "Authorization: $auth"',
      );
    case 'claude-desktop':
      return (
        where: 'Settings → Developer → Edit Config (claude_desktop_config.json). Needs Node.js. / Node.js gerekir.',
        text: _json.convert({
          'mcpServers': {
            name: {
              'command': 'npx',
              'args': ['-y', 'mcp-remote', url, '--header', r'Authorization:${AUTH_HEADER}'],
              'env': {'AUTH_HEADER': auth},
            },
          },
        }),
      );
    case 'vscode':
      return (
        where: '.vscode/mcp.json (or "MCP: Open User Configuration"):',
        text: _json.convert({
          'servers': {
            name: {
              'type': 'http',
              'url': url,
              'headers': {'Authorization': auth},
            },
          },
        }),
      );
    case 'cursor':
      return (
        where: '~/.cursor/mcp.json:',
        text: _json.convert({
          'mcpServers': {
            name: {
              'url': url,
              'headers': {'Authorization': auth},
            },
          },
        }),
      );
    case 'codex':
      return (
        where: '~/.codex/config.toml, then set the variable $mcpTokenEnv / sonra $mcpTokenEnv değişkenini tanımla:',
        text: '[mcp_servers.$name]\nurl = "$url"\nbearer_token_env_var = "$mcpTokenEnv"\n\n# shell:\nexport $mcpTokenEnv="$token"',
      );
    default:
      return (
        where: '~/.gemini/settings.json:',
        text: _json.convert({
          'mcpServers': {
            name: {
              'httpUrl': url,
              'headers': {'Authorization': auth},
            },
          },
        }),
      );
  }
}
