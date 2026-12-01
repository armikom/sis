import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import 'calibrate_page.dart';
import 'checkin_flow_page.dart';
import 'home_page.dart';
import 'token_codec.dart';

/// Public, full screen: the code entry home, the check-in flow and the target of the QR's URL.
final List<RouteBase> checkinRootRoutes = [
  GoRoute(path: '/', builder: (context, state) => const HomePage()),
  GoRoute(
    path: '/c/:code',
    builder: (context, state) {
      final code = state.pathParameters['code'] ?? '';
      // A new code is a new flow (no state carried over from another session).
      return CheckinFlowPage(key: ValueKey(code), code: code);
    },
  ),
  // The rotating QR encodes `<site>/q/<token>`: take the session code out of the token and open the flow.
  GoRoute(
    path: '/q/:token',
    redirect: (context, state) {
      final parsed = parseToken(state.pathParameters['token'] ?? '');
      return parsed != null ? '/c/${parsed.code}' : '/';
    },
  ),
];

/// Staff, inside the navigation frame.
final List<RouteBase> checkinShellRoutes = [
  GoRoute(path: '/t/sessions/:id/calibrate', builder: (context, state) => CalibratePage(sessionId: state.id('id'))),
];
