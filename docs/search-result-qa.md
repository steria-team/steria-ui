# ТЗ3: checklist after exact release
The original eight-page owner specification governs this task. No production
provider actions are permitted for QA. Use the exact shared route (card entry
disabled) of the already searched example, not a new card or live retry.
For the other states use deterministic Chrome fixtures and record them as
mocked, not actual provider outcomes.

- [ ] Server and UI exact production manifests, green PR + push CI; 0.40.0 optional persisted completion date and older missing date correctly understood.
- [ ] Example «2-я Квесисская улица, 24 к3»: one always-expanded missing list with year in correct order, one result, completed date (if actually present), one-attempt reason. No «Не нашлись» or «нет поддерживаемого открытого источника». No repeat button. Separate photo line last if relevant. Actual production result may have changed independently; record observed fields/status without forcing a paid search.
- [ ] None unknown/hidden: no missing-fields panel; same authorized history row standalone. No false claims for address-only/no-facts.
- [ ] Matrix: active vs errors; disconnected; unknown/entryWait; failed vs not_found; hidden only (singular/plural); partial + hidden; partial with empty found; completed date current/other year/absent; identity ambiguities; quota/reset; busy; unavailable; sign-in; available. Each state and overlapping precedence mocked, titles/actions/strings verified.
- [ ] Owner, unknown year only: conditionally mention future search algorithm improvement; no promise for visitor/known or hidden year. No additional admission/retry. Paid search is explicit only when existing guard permits. Mock request counts opening, check, accuracy switch, re-open and trace.
- [ ] Photo pending retains check; failure/not-found last; existing photo suppresses photo notice. Actual Mytishchi current server fact availability distinct from photo/drawing; old unavailable reason preserved.
- [ ] Both Chrome designs, light/dark, 320 and 390 with large text; wrap, contrast, 44-point actions, header and live region, no duplicate/inactive text, fade cat-to-summary (zero motion when disabled).
- [ ] History only existing owner-authenticated supported cities, no increased trace checks; no new source links or paid requests.
- [ ] New logic LCOV line+branch actual counts, full tests, analyze, build; report excluded/unmeasured branches. Fix observed bugs and re-run exact tests/browser scenario.

- [ ] 7.11.1 follow-up: the exact production example's live-region label uses natural sentence boundaries (no repeated punctuation), remains one live region and preserves all terminal, quota and titleless photo text. Confirm again in live Chrome; no physical VoiceOver claim.

- [ ] 7.11.2 follow-up: actual production «Ход поиска» had a 36 px hit-box at desktop adaptive compact density despite minimumSize 44. Re-measure the real semantic button in both designs (≥44 px), and fixture-test actual compact app palettes, Find/Check/provider and re-sign-in buttons, their effective semantics and near-edge hit areas. The exact card and GET-only history are unchanged.
