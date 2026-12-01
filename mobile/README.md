# SIS mobile / web app (Flutter)

One Flutter code base for Android, iOS and the web. It talks to the same server API as the Angular client
(`../frontend`) and offers the same functions for students and course staff. The web build is served by the SIS
server itself under `/app/` (same origin, so the session cookie and CSRF protection work unchanged).

## Layout

```
lib/
  main.dart, app.dart
  core/      api.dart (JSON client `api`, ApiException, errorText)   auth.dart (Auth, Me, MyCourse; global `auth`)
             json.dart (JsonRead: j.str/integer/flag/date/list/obj)   sse.dart (SseSubscription)
             store.dart (Store: device key-value store)   config.dart (apiBase, serverUrl)
             platform*.dart (cookies, SSE, saveFile, openInBrowserTab: web vs native)
             question_labels.dart (exam numbering and option labels)   router.dart (all routes; `state.id('x')`)
  ui/        theme.dart (context.sis colours, context.text, context.isCompact, mono())
             widgets.dart (PageScaffold, AsyncView, SectionCard, ListCard, RowTile, Pill, Notice, StatTile,
                           AutoGrid, BusyButton, EmptyView, Eyebrow, showToast, guard, confirmDialog, promptDialog,
                           showAdaptiveSheet, copyToClipboard, fmtDate/fmtDateTime/fmtNum/fmtPercent)
             html.dart (HtmlView, MarkdownView, PlainQuestionText, sanitizeHtml, hasRichContent, richSummary, slug)
             topics.dart (Topic, TopicChips, TopicPicker, showTopicPreview, preferredLang)
             shell.dart (AppShell navigation frame, BrandMark)
  features/  auth/  checkin/  student/  teacher/  exam/  pool/  agent/   — each exports its routes in routes.dart
```

## Conventions

- Paths are the same as the web client's (`frontend/src/app/app.routes.ts`, `pool/pool.routes.ts`): staff under
  `/t`, signed-in students under `/courses`, the pool under `/courses/:courseId/pool`, check-in public.
- Import Material from `package:material_ui/material_ui.dart` (Flutter 3.50; not `flutter/material.dart`).
- Server answers are read as `Map<String, dynamic>` with the `JsonRead` helpers; add a small class only where it
  pays off. The pool endpoints use snake_case field names, everything else camelCase (`docs/API-POOL.md`).
- Every screen is a `PageScaffold` (give `backTo` so the back arrow works after a reload on the web). Load data
  with `AsyncView` or your own state; report failures with `errorText(e)` / `guard(context, …)`.
- Works on a phone (`context.isCompact`) and on a wide browser window: no fixed widths, tables scroll or collapse
  into rows on phones.
- User-facing text is Turkish (pool screens may be bilingual like the web client); identifiers and comments English.
- Colours only from `context.sis` / the theme; codes, student numbers and scores in `mono(context)`.
  No emoji in the UI (the bundled fonts have none); use `Icons.*`.
- Nothing is loaded from a CDN: the server's Content-Security-Policy is `default-src 'self'`. A JavaScript library a
  plugin needs on the web is vendored into `web/` and loaded from the same origin.
- Navigation: `context.go('/t/courses/3')` between areas, `context.push(...)` to drill in and come back.
- The rules of the repository's `AGENTS.md` apply (students never see flags, latencies or other students' names;
  no client wall clock in measurements; public repository: no real data in code or tests).

## Commands

```bash
export PATH=$HOME/.local/opt/flutter/bin:$PATH
flutter analyze && flutter test
flutter build web --release --base-href /app/ --no-web-resources-cdn   # what the Dockerfile runs
flutter build apk --release                                           # API_BASE defaults to https://sis.armikom.com
```
