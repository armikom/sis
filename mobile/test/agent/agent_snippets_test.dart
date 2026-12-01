import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_mobile/features/agent/agent_snippets.dart';

void main() {
  const url = 'https://sis.example.edu/mcp';
  const token = 'qp_example';

  test('Claude Code: one command with the bearer header', () {
    final s = agentSnippet('claude-code', url, token);
    expect(s.text, 'claude mcp add --transport http --scope user sis $url \\\n  --header "Authorization: Bearer qp_example"');
  });

  test('Claude Desktop goes through mcp-remote with the header in the environment', () {
    final j = jsonDecode(agentSnippet('claude-desktop', url, token).text) as Map<String, dynamic>;
    final sis = (j['mcpServers'] as Map)['sis'] as Map;
    expect(sis['command'], 'npx');
    expect(sis['args'], ['-y', 'mcp-remote', url, '--header', r'Authorization:${AUTH_HEADER}']);
    expect(sis['env'], {'AUTH_HEADER': 'Bearer qp_example'});
  });

  test('JSON clients are valid, two-space indented JSON with the server named sis', () {
    final vscode = agentSnippet('vscode', url, token).text;
    expect(vscode, startsWith('{\n  "servers": {\n    "sis": {'));
    expect(jsonDecode(vscode), {
      'servers': {
        'sis': {
          'type': 'http',
          'url': url,
          'headers': {'Authorization': 'Bearer qp_example'},
        },
      },
    });
    expect(((jsonDecode(agentSnippet('cursor', url, token).text) as Map)['mcpServers'] as Map)['sis'], {
      'url': url,
      'headers': {'Authorization': 'Bearer qp_example'},
    });
    expect(((jsonDecode(agentSnippet('gemini', url, token).text) as Map)['mcpServers'] as Map)['sis'], {
      'httpUrl': url,
      'headers': {'Authorization': 'Bearer qp_example'},
    });
  });

  test('Codex reads the token from an environment variable', () {
    final s = agentSnippet('codex', url, tokenPlaceholder);
    expect(s.text, '[mcp_servers.sis]\nurl = "$url"\nbearer_token_env_var = "SIS_TOKEN"\n\n# shell:\nexport SIS_TOKEN="YOUR_TOKEN"');
    expect(s.where, contains('SIS_TOKEN'));
  });

  test('every listed client has a snippet with a place to put it', () {
    for (final (id, label) in mcpClients) {
      final s = agentSnippet(id, url, token);
      expect(s.where, isNotEmpty, reason: label);
      expect(s.text, contains(url), reason: label);
    }
  });
}
