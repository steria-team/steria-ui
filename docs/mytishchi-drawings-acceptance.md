# Рисунки в Мытищах: независимая приёмка

Дата: 1 января 2027. Изменение: приложение 7.22.0, сервер 0.45.0.
Проверяющий: отдельный QA-агент, не менявший production-код интерфейса и сервера.
Проверенный серверный commit: `103679b` (0.45.0). Точный UI commit, CI и состояние публикации дополняются координатором перед выпуском.

## Исходное требование и границы

Владелец: «сделай чтобы рисунки стали доступны точно также как и для москвы», «в мытищах».
Проверены применимые решения из обоих AGENTS.md: общие три алгоритма рисунка; отсутствие фотографии не запрещает запуск; город и точное здание не подменяются; сохраняются права владельца/гостя, лимиты, single-flight, готовые результаты и защита неизвестного исхода. Действующее исключение для автоматического рисунка по физическому контуру остаётся в общем owner card-entry механизме с общим дневным бюджетом 200 ₽; обычный GET не запускает его.
Новых визуальных макетов для этого изменения нет: рисунки используют существующие production `HousePicture` и выбор вида рисунка.

## Независимые UI-регрессии

`test/mytishchi_drawings_parity_test.dart`: **12/12 passed**.
Все HTTP выполнены только через `MockClient`. Включены полноценные маршруты приложения и настоящий `OwnerAccessGate` для гостя.

| Критерий | Проверка | Результат |
| --- | --- | --- |
| Точное здание Мытищ без опубликованного фото | Full card, `city=msk`, точный `feature_id`, `district_id=mytishchi`, обе оболочки | Доступны ИИ, ИИ Бета и ИИ по описанию |
| Открытие карточки при `entry_available=false` и отмена выбора | Проверены все отправленные HTTP, закрытие chooser без выбора | Только GET; отдельный разрешённый automatic entry проверен серверными тестами ниже |
| Явный запуск каждого вида | Отдельные сценарии classic/beta/approximate в Glass и Classic | Один POST с точными city/feature, сессией и `X-Steria-Intent: explicit-search` |
| Потерянный ответ запуска | POST завершается исключением; реальный маршрут закрывается и открывается при том же AccountCubit; сервер отвечает GET 204 | Повторный запуск выбранного вида запрещён; для ИИ/ИИ Бета запрещён дубль всей пары |
| Восстановление готового результата | Следующее открытие получает сохранённые bytes | Все три варианта видны, число POST остаётся 1 |
| Гостевой доступ к готовому | Настоящий gate: owner 403 + явно объявленный `guest_read_only`, GET 200 | Переключаются все три готовых варианта с честными подписями; нет create/story/research |
| Гостевой доступ к отсутствующему | Реальный серверный контракт GET 404 | Нет запуска и polling |
| Защита от устаревших owner flags | Гостю намеренно подаются owner/search/entry/auto flags и GET 202 | Ни POST, ни polling, ни owner-кнопок |
| Малый экран и оформление | Glass dark 320×844, Classic light 390×844, motion off и системный disableAnimations | Нет исключений и переполнения в пройденных сценариях |

Focused `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings test/mytishchi_drawings_parity_test.dart`: exit 0. Один информационный diagnostic о существующей в проекте миграции `flutter/material.dart`; ошибок и предупреждений нет.

## Независимое серверное review

Проверены production diff и новые тесты в `internal/{houses,citymap,pictures,httpapi}/mytishchi_drawings_test.go`, а также связанные существующие admission, photo, approximate и queue пути.

- `CanGenerateIllustration` больше не содержит отдельного запрета Мытищ; остальные условия совпадают с Москвой.
- `ApproximateCandidate` сначала проверяет city/feature, связывает точный физический контур и использует существующий `mytishchiIdentity`. Полный адрес Мытищ проверяется по каталогу; московский адрес с тем же номером не подтверждает здание Мытищ.
- `drawingCity` меняет только имя города и строку поиска на Мытищи. Московский стиль, `look`/`lookBeta`, study/review и промпты рисования остаются общими. Существующая фотография необязательна.
- Самостоятельный фото-поиск сохраняет своё ограничение; внутренний поиск фото рисунка идёт через общий drawing worker с Мытищами в запросе.
- Очередь хранит исходные city/feature/cache ID. Resume продолжает только ещё не начатую работу; persisted InFlight с неизвестным исходом не воспроизводится. Проверены тесты classic/beta, готового cache и сохранения локальности при восстановлении.
- Серверные HTTP-тесты сравнивают Москву/Мытищи: owner explicit POST; отказ без intent, без сессии, гостю и при несовпадающей identity; guest GET/HEAD готовых рисунков.

Дополнительный независимый review автоматического геометрического рисунка на `103679b` также завершён без блокирующих замечаний:

- В существующую ветку неподдерживаемого фото-поиска допущен только подтверждённый `msk/mytishchi` с `unsupported_locality`, после проверки физического fingerprint, готового фото, поиска и ошибки.
- Прежняя попытка фото не становится новым разрешением: статус, фото, failure timestamp, attempt count, checked timestamp, failure code, auto/Yandex/completed markers запрещают автоматическую генерацию. Просмотрены все 12 негативных состояний в `TestMytishchiAutomaticSketchRequiresFreshUnsupportedContour`.
- `TestMytishchiAutomaticSketchOnlyOnFreshOwnerCardEntry` использует настоящий `aiauto` guard и моковый renderer. GET, гостевой POST и POST без intent не запускают рисунок. Разрешённый owner `card-open` запускает один; reopen и сохранённые completed/failed/unknown не повторяют. Проверяется один общий reservation, ImageCount=1, FactsCount=0; сохранённый год не вызывает платный поиск фактов.
- Mytishchi добавлен в общий worker test одной ART-операции. Готовое фото и отсутствие geometry не допускают запуск; остановка до dispatch не разрешает replay. Алгоритм геометрического рисунка не изменён.

Go MCP не предоставил целевой worktree: подключён только посторонний проект quote-lab. Review выполнен по read-only git diff и конкретным исходникам целевого checkout; успешная семантическая IDE-проверка не заявляется.

## Браузерная проверка

Среда: собранный Flutter Web fixture `tool/perf/mytishchi_drawings_browser.dart`, локальный HTTP-сервер 127.0.0.1:8874, встроенный браузер. Настоящие production компоненты; синтетическое изображение, полностью моковый HTTP, никаких платных provider-вызовов.

Итог: независимая браузерная проверка пройдена. Glass 320×844 и Classic 390×844, светлая/тёмная темы, motion off/on. Дополнительно просмотрен Classic chooser на широком 1280×720.

- Начало: GET 4 / POST 0 / blocked 0; три вида рисунка в chooser, подписи читаемы на 320 px.
- Escape закрывает chooser: GET 4 / POST 0.
- Выбор ИИ Бета: POST 1; потерянный ответ показывает «Проверить состояние».
- Проверка состояния: GET 5 / POST 1. Повторное открытие: GET 8 / POST 1.
- После повторного открытия chooser содержит только независимый рисунок по описанию; ни ИИ, ни ИИ Бета повторно не предлагаются.
- Моковый сервер переводится в ready, затем reopen: GET 11 / POST 1; все три варианта доступны, рисунок и подпись видны. Переключение темы не отправило запросов.
- Снимки реального браузера просмотрены: светлая пустая карточка, chooser на 320 px и готовый рисунок в тёмной теме.

После восстановления локального fixture-сервера отдельно проверены:

| Сценарий | Наблюдаемый результат |
| --- | --- |
| Classic dark 390 px, animations on, явный ИИ | GET 4 / POST 1; unknown state с кнопкой проверки |
| Classic check state + reopen + light theme | GET 8 / POST 1; chooser содержит только независимое описание, пара ИИ/Бета не предлагается повторно |
| Guest cached, Classic light/dark | Все три варианта переключаются, подписи меняются правильно; GET 4 / POST 0, нет запуска, промпта или status action |
| Guest cached, Glass dark/light 320 px | Все три варианта доступны; после reopen GET 7 / POST 0, переключение темы/варианта не создаёт запросов |
| Guest running 202, Glass dark → Classic light | «Рисунка пока нет», нет действий владельца и polling; счётчик остался GET 4 / POST 0 после проверки другого сценария и смены оформления |
| Server blocked, Glass light 320 px | «Рисунки по описанию пока недоступны», кнопки запуска нет; GET 1 / POST 0 (только mock auth) |

Просмотрены реальные браузерные снимки chooser/unknown/cached/guest/blocked состояний. На проверенных размерах названия, предупреждение о лимите и подписи рисунка помещаются; ошибочной фразы о запрете всех рисунков Мытищ нет. В журналах проверенных вкладок `error`/`warn` — пусто. Временный viewport сброшен, проверочные вкладки закрыты. Скриншоты доступны в протоколе инструментальной проверки этого чата; отдельные файлы изображений в репозиторий не добавлялись.

## Ограничения доказательств

- Моки проверяют доступность, HTTP-контракт, жизненный цикл и права. Они не доказывают качество реального изображения либо наличие подходящих исходных фото конкретного дома.
- Сетевые вызовы платного провайдера и новые production-рисунки не выполнялись.
- Браузерный fixture проверяет production media component; полные маршруты и настоящий guest gate отдельно проверены widget-тестами.
- Автоматический card-entry проверен на серверном HTTP-контракте с настоящим guard и моковым renderer, а не новым платным рисунком из браузера. Физический iPhone не проверялся.
- Независимые тесты не заявляют общий процент покрытия проекта. Измеренные coverage, полные suite/build, CI exact head и post-release read-only проверки добавляются координатором отдельно.

## Полные локальные проверки и измеренное покрытие

Проверен release diff от опубликованных UI `1fa4d43` (7.21.0) и backend `4b477d2` (0.44.0). Серверный release head: `103679bfdfab748b905eb743df05c4dc86ef384c`, PR https://github.com/steria-team/steria/pull/128. UI head и итог CI фиксируются в связанном PR, чтобы документ не ссылался на собственный будущий commit.

- Полный Flutter suite: 1124 passed. Дополнительный release suite после обновления notes: 36 passed.
- Focused Flutter coverage: 47 passed; изменённый getter сообщений доступности имеет 6/6 исполняемых строк и 5/5 зарегистрированных branch counters. Удалённые два locality-specific case не имеют исполняемых строк в новом коде; все причины и паритет городов проверены явно.
- `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings`: exit 0, 334 существующих diagnostics проекта; переход на новые Flutter UI packages не входит в релиз.
- `flutter build web --no-pub --release --no-wasm-dry-run --base-href /steria-ui/`: успешно; локальный browser fixture собран отдельно.
- `node --test test/update_bootstrap_test.js`: 5/5.
- Backend: полный `go test ./...` с coverage, `go vet ./...`, `go build ./...` и targeted `go test -race` для houses/citymap/pictures/httpapi — успешно. OpenAPI: 60 paths, 25 schemas, 70 resolved refs.
- Backend changed executable statements: 12/12. Малые изменённые helpers: drawingCity 6/6, CanGenerateIllustration 1/1, ApproximateCandidate 11/11. Полный AutomaticApproximateCandidate: 80.6%; непокрытые старые ветки вне diff, все изменённые операторы покрыты. Go не предоставляет инструментальный branch counter: исходы новых условий проверены таблицами сценариев, а не заявлены как измеренный процент ветвей.
- Независимый release reviewer проверил оба полных diff, версии, notes, бюджет автоматического скетча и artwork. Блокирующих замечаний после исправления описания автоматического пути нет.
- До выпуска read-only production endpoints показывали UI 7.21.0 и backend 0.44.0. Merge разрешён только после зелёного CI точного head; итоговые checks и post-release version evidence фиксируются в PR.

## Иллюстрация обновления

Оригинальная декоративная иллюстрация создана встроенным `image_gen`, затем сохранена в `lib/data/release_art/7.22.0.webp` (1536×1024, 383914 bytes). Она не является результатом реального платного рисования здания в Steria. Исходный PNG сохранён отдельно; старые release assets не менялись.

Prompt: "Use case: illustration-story. Asset type: original release announcement artwork for the Steria architecture app, a friendly editorial illustration about drawings now available for Mytishchi. Create a wide landscape illustration, 3:2 composition, no words or letters. A small charming grey-lilac cat in a yellow construction helmet and orange safety vest is at a drawing table outdoors, holding a pencil and sketching a modest residential building from the Moscow region. On the easel paper the building is partly an ink architectural sketch, partly warm watercolor. A few simple apartment blocks and birch trees are soft background silhouettes, not recognizable real buildings. Rounded dark charcoal ink lines, warm ivory paper texture, sky blue, sage green, muted lilac and restrained orange. Calm, elegant, uncluttered storybook/editorial style matching a friendly architecture app. Clear focal point centered, generous breathing room, no title, no logo, no watermark. This is a decorative release illustration, not a claim of an actual generated Mytishchi building."
