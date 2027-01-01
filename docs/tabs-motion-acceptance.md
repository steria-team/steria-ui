# Навигация «Живой штрих»: проверка 1 января 2027

Область: три иконки нижнего бара, общий горизонтальный переход страниц и ползунка, прерывание жестов, жизненный цикл карты. Проверка выполнена в изолированном `codex/living-stroke-tabs` поверх актуального UI 7.17.0 (`4a1a1ac`), после интеграции загрузки контуров фиксированными квадратами. Это локальные результаты до проверки точного финального commit в CI; они не объявляют выпуск принятым или развёрнутым.

Выбранный владельцем источник — вариант `quiet`, «Живой штрих», в локальном [интерактивном макете](/Users/vpelipenko/.o3-cli/o3_plugin_agent/codex/visualizations/2027/01/01/01a2d20b-5338-7401-aefb-3635a24105c6/steria-tab-motion.html). Исходный макет не копируется в репозиторий. Автор независимых регрессионных тестов не менял реализацию и отдельно просмотрел все пять снимков собранного приложения.

## Проверки поведения

| Критерий | Полученное доказательство |
| --- | --- |
| Короткий жест лупы, складывание створок карты, поворот восьмизубой шестерёнки | Painter сверён с SVG макета: сетка 28, толщины 2.1/1.8/1.9, шарниры карты 10/18, fold 1→.86→1.04→1, поворот 0→20→49→45°, 360 мс. `steria_tab_icon_test.dart`: реальные растры, точная конечная поза, повтор, отмена, отсутствие idle animation, размеры 25/45; 17/17 тестов. |
| Страницы и ползунок идут одним сдвигом, без отдельного fade | `steria_tab_pages_test.dart` сравнивает фактические трансформации страниц и координату ползунка с одним дробным значением, проверяет отсутствие перестройки содержимого на кадрах. Интеграция обеих оболочек использует один `SteriaTabMotionController`, settle 260 мс, easeOutCubic. |
| Быстрая смена направления, прямое ведение, отмена и подтверждение | `steria_tab_motion_test.dart`: перехват движения без скачка, velocity release, оба края, вертикальная отмена, второй pointer, Escape, keyboard после отмены, неподтверждённый drag не меняет destination. Финальный review выявил и исправил Escape без предварительного Tab-focus: отмена теперь работает во время удержанного pointer независимо от focus; отдельный reviewer подтвердил исправление, focused motion+pages suite **31/31**. Отключение карты во время реального Glass drag и Classic slide отдельно проверено новым тестом. |
| Сохраняются Search/Settings, повторное нажатие возвращает наверх, карта сохраняет город/камеру/фильтр | `motion_response_phase1_test.dart`, `map_tab_test.dart`; отдельный тест сохраняет Settings destination ID при смене порядка visual slots `[Search, Map, Settings]` на `[Search, Settings]` и обратно. |
| Проходящая в переходе карта не начинает чтение объектов | `steria_tab_pages_test.dart`: Search→Settings в обеих оболочках и удержанный 700 мс Glass preview дают ноль `/v1/map/features`; outgoing Map остаётся тем же State только пока видна, затем удаляется. |
| Поздний ответ не меняет уходящую/повторно открытую карту | `map_tab_transition_race_test.dart`: весь первый parallel batch удержан. Success и HTTP 503 завершаются как во время неактивного видимого состояния, так и после новых принятых ответов при возврате раньше 260 мс. Старый контур не рисуется, ошибка не появляется, завершение старого batch не запускает следующую очередь. Новый scope загружает больше квадратов, чем удержанный batch: наличие очереди подтверждено. По два дизайна. |
| Отложенные arrivals не переживают уход | Дополнительный тест в обоих дизайнах удерживает pointer карты и принимает ответ, ожидающий 150 мс пакетной отрисовки. После ухода этот контур не появляется, другие поздние ответы не запускают чтение, pointer cancel не возобновляет запросы. Быстрый возврат сохраняет State карты, но получает новый read scope. |
| Ревизии фактов и точный detail read не переживают неверный scope | Две committed revisions через быстрый уход/возврат не дублируют загрузку квадратов нового scope; следующая ревизия обновляет ровно один квадрат с данным зданием. Fixture возвращает контур только в пересекающем его bbox. Подтверждённый уход закрывает building session; поздний exact detail GET не открывает шторку и не восстанавливает selection. |
| Настройка анимаций и OS Reduce Motion | Icon tests проверяют реальный AppearanceCubit и OS policy; controller/bar tests останавливают auto motion и сохраняют прямой drag. Автор браузерного прогона дополнительно проверил выключение анимаций через настоящий UI и fixture `motion=off`. |
| Pointer, focus, semantics не проходят в неактивную страницу | `SteriaTabPages` совместно отключает pointer/focus/semantics/ticker до selected+settled; page tests проверяют реальную hit-test недоступность во время движения. Bar tests проверяют keyboard/Escape и восстановление после отмены. Это не проверка VoiceOver на физическом устройстве. |

## Независимая визуальная сверка

Повторно просмотрены все пять сохранённых изображений реального release web build после интеграции 7.18.0. Отдельно визуально сопоставлен приватный reference capture выбранного HTML (`/tmp/steria-tab-mock-quiet-390.jpg`, исходный телефон 390×612) со свежими экранами приложения 390×844. При сравнении учитывались нижний бар и иконки, а не демонстрационное содержимое макета:

| Снимок | Проверено |
| --- | --- |
| [Glass, светлый, 390×844](qa/tab-motion/glass-light-390.jpg) | Три равных слота, контурные иконки, подписи под ними, pill вокруг выбранного Поиска; бар не пересекает поисковую строку. |
| [Glass, тёмный, 320×844](qa/tab-motion/glass-dark-320.jpg) | Все три подписи читаются и помещаются; иконки не обрезаны; выбранный слот различим на тёмном фоне. |
| [Classic, светлый, 320×844](qa/tab-motion/classic-light-320.jpg) | Сохранён обычный нижний бар, крупные иконки и прежняя палитра; все три названия видимы. |
| [Classic, тёмный, 390×844](qa/tab-motion/classic-dark-390.jpg) | Контурные иконки и подписи без наложений; выбранный Поиск выделен цветом. |
| [Glass, карта, 390×844](qa/tab-motion/glass-map-390.jpg) | Активная Карта совпадает с центральным pill; zoom и OpenStreetMap attribution находятся выше бара. Карта в этом снимке синтетическая. |

Геометрия Glass совпадает с главным нижним баром макета: высота 64, иконки 25, gap 2, текст 11, равные трети, внутренний отступ pill 4 и радиус 28. В reference capture и приложении видны те же контуры лупы, три створки карты с пунктиром и восьмизубая шестерёнка; положение иконок относительно подписей совпадает по композиции. Сетка и пути иконок также сверены по исходному SVG. Полный экран приложения не повторяет демонстрационный каталог макета: используются существующие настоящие страницы.

Сохранённые отличия оболочки: при 320 px приложение оставляет боковые поля 20, тогда как макет сокращает их до 14; нижний отступ определяется настоящим `SafeArea` с minimum 14, а не нарисованным в макете home indicator и отступом 28. Приложение использует существующий прозрачный GlassSurface с его обводкой и оттенком поверх фотографий; макет показывает более белую демонстрационную поверхность. Classic сохраняет свою высоту 100 и размер иконок 45. Эти различия зафиксированы явно; пиксельная идентичность полного экрана не заявляется.

Glass при ширине 320 и `textScale: 2` дополнительно проверен widget-тестами в обеих темах. Classic теперь также проверен отдельным `classic_tab_layout_test.dart`: настоящий `SteriaBottomAppBar`, реальные Classic light/dark themes, ширина 320 и внешний `textScale: 2`; **2/2**. Тест загружает Roboto Regular/Medium из стандартного Flutter SDK вместо Ahem. Все три подписи полностью помещаются (`didExceedMaxLines == false`), остаются hit-test доступны до и после выбора Настроек/Карты, все три области нажатия не меньше 44×44, destination mapping правильный, ошибок layout и HTTP-запросов нет. Стандартный `material_ui` BottomNavigationBar уже ограничивает масштаб своих подписей до 1.0; эта существующая политика сохранена, production-код ради этой проверки не менялся.

Независимо просмотрены два дополнительных widget-растра 320×100: `/tmp/steria-classic-tabs-before-light.png` и `/tmp/steria-classic-tabs-before-dark.png`. Они подтверждают полные подписи и отсутствие обрезания; это widget capture с Roboto, не браузер и не физическое устройство. Первоначальное падение проверки на Ahem не воспроизвелось с реальным шрифтом; оно не считается дефектом приложения. Пять браузерных снимков выше по-прежнему относятся к обычному масштабу текста.

## Исполнение и измерения

- Независимый post-rebase прогон `flutter test test/map_tab_transition_race_test.dart --coverage --coverage-path=coverage/map-tab-races.lcov.info`: **14/14**, все HTTP через `MockClient`, все записанные запросы GET.
- Изменённые исполняемые строки `city_map_page.dart` по пересечению свежего LCOV и `git diff HEAD --unified=0`: **21/21 (100%)**. Непокрытых измеряемых изменённых строк нет. LCOV не содержит `BRDA`; branch coverage и покрытие всего файла этим числом не объявляются.
- Итоговое объединённое покрытие по актуальной базе 7.18.0, включая исправление Escape: **527/535 (98.50%)** raw changed lines. Для новой/изменённой логики — **527/527 (100%)** после исключения семи перенесённых без изменения строк старых `onOpen` callbacks и одной строки старой тёмной палитры, изменившей только форматирование. Raw число сохраняет все восемь строк; подробные строки, причины, хэши исходников и входные LCOV перечислены в [coverage.json](qa/tab-motion/coverage.json). Branch coverage не измерена.
- Анализ нового теста с CI flags `--no-fatal-infos --no-fatal-warnings` завершён с кодом 0; остаётся информационный SDK deprecation `package:flutter/material.dart`, как в существующих Material-тестах проекта.
- Итоговый полный локальный Flutter-прогон 7.19.0 после объединения с компактными настройками 7.18.0: **1073/1073**; JS **5/5**, CI-mode analyze, production и fixture web builds завершились с кодом 0. Дополнительно повторены **65/65** release/history/version/announcement tests. Точный финальный commit проверяется полным CI перед разрешённым владельцем merge.
- Браузерный автор проверил настоящий production entry/owner gate/SteriaApp через `tool/perf/tab_motion_browser.dart`, клики, переключения, возврат фокуса, настройку motion и Glass drag. После интеграции 7.18.0 он повторил четыре сочетания дизайна/темы и переснял все пять экранов; Search→Settings в Glass и Classic даёт ноль feature GET, явная Карта читает fixed-square bbox, console errors отсутствуют. Второй reviewer независимо повторно просмотрел все снимки, reference capture и исходники/тесты, но не повторял эти browser actions.

Независимый review интеграции карты 7.17.0: `_wantTiles` проверяет `active` и закрывает прямой путь `onPositionChanged`; `_onTiles` также проверяет `active`. Уход отменяет debounce/fact/arrival timers и удаляет старый MapTileStore; его `dispose` закрывает success/error/finally, дальнейший pump и busy-retry timers. Сохранённые `_page`/`_drawn` остаются для визуального ухода, камера и фильтр сохраняются. Быстрый возврат создаёт свежий tile read scope. Нового endpoint `/v1/map/tiles` нет: backend по-прежнему получает `/v1/map/features` для фиксированных bbox. Блокирующих замечаний по этим путям не найдено.

Fixture использует зарезервированный backend `https://steria-fixture.invalid`, фиктивную сессию и локальный `MockClient`, включая синтетические tiles. Иной API URL, неизвестный host и mutation отклоняются. Настоящий провайдер, production account и платные действия не вызывались.

## Оставшиеся границы проверки

Для финальной приёмки требуется green CI точного финального commit. Публикация и проверка после развёртывания не проводились. Мобильный viewport desktop-браузера не доказывает поведение Safari/PWA, физического drag карты, VoiceOver, frame p95 или нагрев iPhone. Попытка pan карты в CUA открыла attribution через семантическую цель; физический pan этим прогоном не подтверждён. Нет нового сравнительного ABBA/CPU/GPU измерения; тест отсутствия idle ticker и пересборки содержимого не заменяет его.

Browser surfaces у независимого subagent отсутствовали, поэтому браузерные действия выполнял автор интеграции. Независимая визуальная сверка использовала сохранённый reference capture и все пять свежих снимков собранного приложения. Reference capture остаётся приватным вне репозитория.

## Иллюстрация выпуска

Новая обложка [7.19.0.webp](../lib/data/release_art/7.19.0.webp) создана встроенным `imagegen`, без внешнего API/CLI. Исходник сохранён отдельно; в приложение добавлена WebP-копия без изменения композиции, 1587×991, 169360 байт. Та же иллюстрация используется в текущем объявлении и истории выпуска.

Промпт генерации:

> Use case: illustration-story. Create one original release-cover illustration for the private architecture app Steria, release 'Living stroke' animated bottom navigation. Landscape aspect ratio 8:5, intended to display at 960 by 600. A friendly small grey-lilac cat with simple oval dark eyes, tiny smiling mouth, dark rounded outlines and an orange vest gently guides a luminous rounded bottom navigation rail. On that rail exactly three clearly distinct hand-drawn outline symbols: a magnifying glass, a folded paper city map, and an eight-tooth settings gear. A translucent pale blue selection capsule is sliding along the rail; a few short motion strokes suggest the icons just came alive. Behind it three overlapping architectural page cards slide horizontally together: pastel Petersburg building facades, a simple map, and a clean abstract controls card. Keep the layout spacious and the focus on the cat and the three symbols, no UI text, no lettering, no numbers, no logos, no watermark. Charming flat editorial vector-like illustration with gentle paper texture, confident soft dark slate outlines, warm cream background, muted aqua and lilac, small orange accents. All essential objects in central safe area, generous margins, calm cohesive composition that remains readable as a small app illustration.

## Аудит состава выпуска 7.19.0

Перед публикацией интегрированы параллельные UI 7.16.1, 7.17.0 и 7.18.0; итоговая база — `9678211` (компактные настройки 7.18.0). Полный diff относительно неё содержит только нашу навигацию, её проверки и материалы выпуска 7.19.0. Запись и иллюстрация 7.18.0 сохранены побайтно. Независимый reviewer проверил серверный репозиторий только для чтения: сервер остаётся 0.42.0, уже описанным в 7.17.0; нового server-only выпуска здесь нет. Старые записи истории сохранены.

История 7.19.0 и переключатель «Все изменения» проверены в настоящем браузере; [снимок](qa/tab-motion/release-history-390.jpg). Платные действия в fixture заблокированы.

Объявление 7.19.0 проверено на 320×844: [снимок](qa/tab-motion/release-sheet-320.jpg). Иллюстрация загружается, три highlights читаются, «Все изменения» раскрывает полные notes, закреплённая кнопка «Отлично» остаётся доступна; после закрытия обычный переход к Настройкам работает. Console errors отсутствуют. Для этого fixture собирается с `STERIA_QA_RELEASE=true` и открывается без query: production намеренно откладывает объявления во время query-driven flows.

Финальная браузерная сверка 7.19.0 после интеграции 7.18.0 повторяет все семь сохранённых снимков. Дополнительно проверены новые Настройки → Оформление → «Анимации интерфейса» (выключение и возврат), Помощь → история 7.19.0/7.18.0. История предыдущего выпуска и новые разделы сохранены.
