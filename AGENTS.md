# Steria — instructions for coding agents

These are product and release requirements provided by the project owner on 30 December 2026. Apply them to future changes, preserve existing behavior unless a request explicitly changes it, and update this file when the owner changes a decision.

## Product feedback and acceptance criteria

- Steria is one application for multiple cities. Saint Petersburg and Koh Samui must provide the same building-card experience. Peter's existing historical database remains intact; Samui builds its own cache/catalog progressively.
- City selection is shared between search and map. Map belongs in the bottom navigation bar; the user can tap available building contours to open a card. Settings can disable the new city/map mode and restore the original Saint Petersburg logic. Preserve classic design as an alternative.
- Show already researched Samui buildings on its search/home page using the ordinary building cards. Only use real example objects when the cache is confirmed empty. Distinguish offline/error from empty; refresh after research.
- For Samui, look for building identity using name, address and location, then current/original purpose, construction year, architect/style when verifiable, and a photo suitable for generation. Prefer attributable authoritative sources (e.g. official hotel site, legitimate catalog links). Never fabricate facts, dates, addresses, photos, or identities. Google/Booking may help discover sources only where authorized; do not automate restricted sites or copy unlicensed photos. Use licensed or user-authorized images for generation, record source/license/credit and exact-subject evidence. If no verified photo or year is found, state that honestly.
- Do not silently spend AI credits: explicit authorized requests, quotas, single-flight, cached results, retry safeguards; existing classic output stays available independently of beta. Keep old and experimental prompt algorithms separately selectable as Photo / AI / AI Beta. Keep provenance per finding. AI-found but not independently verified facts may be shown with an adjacent clear «Найдено ИИ · требует проверки» label and source; never present them as verified. Do not relax photo licensing. Avoid reconstructing missing material from guesses.
- Save generation failures persistently, securely and with useful typed diagnostic categories and timestamps; exclude secrets/raw provider responses, protect access and monitor recurring failures. Preserve existing image/results caches; only retry eligible transient failures, never automatically retry moderation refusals.
- For Samui building research, the owner-only read-only trace may expose the bounded, server-sanitized initial Yandex answer and exact recorded decisions/timestamps, including rejected candidates and sources. Never expose tokens, headers, raw prompts, private generation responses, or fabricate confidence/step completion. Authorization must be checked by the server; opening or polling a trace must not start paid research. The server owns the entire research job lifecycle from accepted/queued through terminal state, even when the client closes; the UI only reads/polls the actual persisted state and never advances or restarts the job from view.
- A single-project architect must still have a biography when trustworthy information exists (the Lakhta Center/RMJM case is a regression example). Negative cache must not break future correction.

## UI and design

- For new UI, preserve the existing Apple-inspired Liquid Glass design system in both light and dark themes; classic remains available. Use the established GlassSurface/controls and avoid arbitrary blur on scrolling content, many map markers or dense text. Keep contrast and readability.
- A version-available notice is a rounded floating card at the top, above navigation, dialogs and sheets; it does not push content down. Use safe-area insets and compact responsive max width, accessible update/retry action.
- Onboarding uses live, reused production UI components, not static screenshots or hand-made imitations. Local demo interactions must never call AI or navigate away by accident.
- Sheets should feel like iOS sheets: drag handle, downward swipe dismissal when appropriate, moving feedback, horizontal swipes for paginated tours, and scroll versus gesture arbitration for compact layouts. Provide explicit close/skip/next buttons, keyboard/focus behavior and accessible semantics. Do not make users depend only on a gesture.
- Building-card transitions from the search/feed: photo rises/morphs from its corresponding card; glass name/year strip expands into the detail card; title smoothly moves to its permanent heading; reverse transition should remain coherent. Stable identity is city plus building/feature ID, not list index.
- Use purposeful, bounded animations rather than decoration. The user can disable new animations in settings, and OS Reduce Motion always takes priority. No stuck animation or overlay, no hidden or duplicated text, no artificial progress percentages.
- AI information search should display a charming cat-and-newspapers progress illustration akin to the existing construction cat, with the actual current backend step and accessible status. A no-match is a legitimate partial result, not a fictitious success.
- After an application update, show a once-per-version illustrated `Что нового` sheet. Every new app release gets a unique, relevant original illustration; reuse that same artwork in the `Что нового?` history entry. Keep historical release notes and their existing art. No generic repeated cover art.

- The backend-verified owner/admin is exempt from daily research quotas; ordinary signed-in visitors retain their personal/global daily quotas. Preserve the shared concurrent-search safety limit for everyone. Read quota via authenticated, read-only API; show actual remaining/reset, distinguish daily exhaustion from concurrent busy, and never infer admin privilege locally or automatically retry paid work.
- Research and drawing progress use the same reusable cat character painter (same proportions, colors, expression, vest and helmet); only workplace and task props differ. Respect the motion switch and system Reduce Motion in both scenes.
- Every long-running operation must have an immediately visible, informative loader rather than a blank/frozen screen. Use the existing drawing loader as the design reference and share the cat character where appropriate. Display only actual backend stages; use honest indeterminate progress if the server cannot provide a precise stage or percentage. Support loading, pause/resume, error/timeout, and completion in glass/classic and light/dark designs, accessible labels, small screens, app motion preference and system Reduce Motion.
- All AI drawing and research work runs on the backend. The UI starts only explicitly authorized jobs, reads status, and resumes status checking when a card/app is reopened, without restarting or duplicating work. Never call an AI provider directly from the client. Preserve identity isolation and show the latest known server state if connection is interrupted.

## Release and QA workflow

1. Inspect existing code and tests first; use small, well-scoped PRs. Avoid races between simultaneous releases; keep unrelated changes and pre-existing user work intact.
2. Every behavioral/product change requires an automated regression test for the changed path before merge. For visual-only work, cover layout/interaction or a deterministic visual check as appropriate. Add regression tests for reported user paths and state transitions; exercise light/dark/classic, small viewports, input focus, tap and swipe/drag, scrolling, keyboard, real controls, safe areas and z-order. For new animations test app toggle and system Reduce Motion.
3. For new data flows test real-shaped/verified read-only fixtures and mocks for AI requests, single-flight/retry/partial/no-match/restart, source validation and backward compatibility. Do not make paid production AI calls merely to test without separate authorization.
4. Run project tests, analysis/lint and build; merge PR only when the relevant GitHub CI is green for the exact head. Bump app and/or server version for actual releases, describe user-visible changes, verify deployed version and the reported user interaction scenarios in a real browser after every UI release (pointer and accessibility actions when applicable). Use read-only production API for backend-only scenarios; never use paid AI calls without separate user authorization. Do not claim deployed when only merged, or claim live AI success from mocks.
5. Before publishing, compare the full release diff since the last published version across both steria and steria-ui, including server-only changes and every user-visible bug fix, behavior change and limitation. Check that the app «Что нового?» history and current release sheet accurately and completely describe them in ordinary user language, with correct versions and no claims of real paid success based only on tests or mocks. Document previously omitted changes in the correct historical entry and explicit server-only releases as appropriate.
6. When work is parallel, tell the owner approximately every ten minutes what is done, what remains, and a grounded estimate. Report failed checks, unresolved limitations and confirmed next steps clearly.

These are requirements, not claims that every feature is already implemented. When a requested behavior conflicts with existing implementation, use these acceptance criteria and verify the result.

## steria-ui implementation notes

- Flutter: use existing reusable widgets and state management; pass stable city/feature identity through search, map, card, auth resume, and progress polling; avoid sending Samui identity to Petersburg-only endpoints. Reuse the same card app screens for both cities.
- In a release update, keep `lib/app_version.dart`, `pubspec.yaml`, `lib/data/releases.dart` and unique art under `lib/data/release_art/` consistent; tests enforce the release history. Agent-facing UI audit: `docs/liquid-glass-audit.md`.
- Validate `flutter test`, `flutter analyze` and actual Web build. Keep custom graphics and animation respectful of display and motion settings.

## Последние комментарии владельца (сохранены по смыслу без личной переписки)

- «Если тесты пройдут мр вливай, поменяй версию и опиши что нового в приложении».
- Старый алгоритм генерации сохранить, новый пока в бете: генерировать оба и переключаться между вариантами.
- «Не забывай для новых элементов сохранять стиль жидкого стекла от apple»; новые анимации должны отключаться.
- Новое обновление «Новые горизонты»: Петербург и Самуи, карта зданий, в настройках возврат к старой логике.
- На Самуи должны быть такие же карточки, как в Петербурге: назначение, год постройки, источник и фото для генерации. Базу собирать постепенно; на поиске показывать уже исследованные здания, примеры только пока нет данных.
- Во время исследования: котик с газетами и актуальный шаг, как при генерации рисунка.
- Шторки должны поддерживать свайпы и закрытие вниз; для следующих элементов это проверять заранее. В онбординге — настоящие интерактивные компоненты приложения, не подделки иллюстраций.
- Обновление: плавающее закруглённое уведомление поверх слоёв вверху экрана; после обновления — шторка с основными новинками и новой красивой картинкой для каждой версии. Обложки также в истории «Что нового?».
- Анимация карточки из поиска: фото поднимается, плашка года/названия преобразуется в карточку данных, название плавно переезжает наверх и остаётся.
- Карту перенести в нижний бар; сохранять общую логику городов и возможность возврата к прежнему режиму.
