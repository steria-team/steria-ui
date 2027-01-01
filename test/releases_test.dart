import 'package:crypto/crypto.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/version/release_history_artwork.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/app_version.dart';
import 'package:steriaf/data/releases.dart';
import 'package:steriaf/ui/glass/glass_releases_page.dart';
import 'package:steriaf/ui/pages/releases_page.dart';

import 'launch.dart';
import 'settings_navigation.dart';

/// Whether [versions] go from the newest to the oldest without repeats.
bool newestFirst(List<String> versions) {
  int number(String version) => version
      .split('.')
      .fold(0, (total, part) => total * 1000 + int.parse(part));
  return [
    for (var i = 1; i < versions.length; i++)
      number(versions[i - 1]) > number(versions[i]),
  ].every((ordered) => ordered);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Every release after 5.4.0 has a short text for users', () {
    final recent = releases.takeWhile((r) => r.app != '5.4.0');
    expect(recent, isNotEmpty);
    for (final release in recent) {
      expect(
        release.highlights.length,
        inInclusiveRange(1, 4),
        reason: 'Add 1-4 highlights to ${release.title}, see AGENTS.md',
      );
      expect(release.notes, isNotEmpty, reason: release.title);
      for (final line in release.highlights) {
        expect(line.length, lessThanOrEqualTo(200), reason: line);
      }
    }
  });

  test('5.5.0 explains NYC coverage and current limits before expansion', () {
    final release = releases.singleWhere((r) => r.app == '5.5.0');
    expect(release.server, '0.23.0');
    expect(release.artwork, 'lib/data/release_art/5.5.0.webp');
    expect(release.highlights.join(' '), contains('только Манхэттен'));
    expect(release.highlights.join(' '), contains('рисунки пока недоступны'));
    expect(release.notes.join(' '), contains('45 014'));
    expect(release.notes.join(' '), contains('10 044'));
    expect(
      release.notes.join(' '),
      contains('Текущее назначение не выводится из исторического'),
    );
  });
  test('5.4.0 tells about one card, folded fields and the paid button', () {
    final release = releases.singleWhere((r) => r.app == '5.4.0');
    expect(release.headline, 'Единая карточка');
    final notes = release.notes.join(' ');
    for (final phrase in [
      'одинаковой во всех городах',
      'Пока не знаем',
      'Поле с разночтениями не сворачивается',
      'ничего не запускает',
      'виден только владельцу',
    ]) {
      expect(notes, contains(phrase));
    }
    expect(release.highlights.last, contains('дневной лимит'));
  });
  test(
    '5.3.6 documents compact site-first scope and unchanged physical facts',
    () {
      final release = releases.singleWhere((r) => r.app == '5.3.6');
      expect(release.server, isNull);
      expect(release.headline, 'Место прежде всего');
      expect(release.highlights, hasLength(3));
      final notes = release.notes.join(' ');
      for (final phrase in [
        'Crystal Bay Beach Resort',
        'Phensiri',
        'адрес по-прежнему не утверждается',
        'Место в здании, не данные о здании',
        'О здании · пока нет сведений',
        'противоречивых фактах',
        'Laem Sor',
        'Источниках места',
        'Подпись и данные карты',
        'один прежний запрос чтения',
        'версия сервера остаётся 0.21.3',
      ]) {
        expect(notes, contains(phrase));
      }
    },
  );
  test('5.3.5 records explicit intent and no automatic paid requests', () {
    final release = releases.singleWhere((r) => r.app == '5.3.5');
    expect(release.server, isNull);
    expect(release.headline, 'Осознанный поиск');
    expect(release.highlights, hasLength(3));
    final notes = release.notes.join(' ');
    for (final phrase in [
      'только читают состояние',
      'Найти назначение',
      'Найти биографию',
      'единственной работой',
      'Моих рисунков',
      'переключения вариантов',
      'парная генерация',
      'Сервер 0.21.3',
      'неопределённом ответе',
      'только после свежей проверки',
      'удаление не запускает новое рисование',
      'версия сервера остаётся 0.21.3',
    ])
      expect(notes, contains(phrase));
    final previous = releases.singleWhere((r) => r.app == '5.3.4');
    expect(
      previous.notes.join(' '),
      contains('без подтверждённого явного действия'),
    );
  });
  test('5.3.4 documents site evidence not building and map list restore', () {
    final release = releases.singleWhere((r) => r.app == '5.3.4');
    expect(release.server, '0.21.3');
    expect(release.headline, 'Места острова');
    expect(release.highlights, hasLength(4));
    final notes = release.notes.join(' ');
    for (final phrase in [
      'Crystal Bay',
      'Phensiri',
      'адрес не утверждается',
      'оператор и независимый источник',
      'не государственный реестр',
      'не доказательство тождества отдельного здания',
      'Буддийская пагода-реликварий',
      'Архитектура Шривиджая',
      'год, архитектор и фото неизвестны',
      'рисунок ещё не создавался',
      'изменён масштаб или город',
      'не подтверждают точность 95%',
      'без подтверждённого явного действия',
      'Чтение готового результата и состояния сохраняется',
      'новые обычные платные запросы также отклоняются',
    ]) {
      expect(notes, contains(phrase));
    }
  });
  test('5.3.3 documents only card presentation and accessible evidence', () {
    final release = releases.singleWhere((r) => r.app == '5.3.3');
    expect(release.server, isNull);
    expect(release.headline, 'Чистая карточка');
    expect(release.highlights, hasLength(3));
    final notes = release.notes.join(' ');
    for (final phrase in [
      'Об источниках и данных',
      'полнота базы не подтверждена',
      'разночтения',
      'журнала исследований',
      'Скопировать адрес',
      'сервер остаётся 0.21.2',
      'Никаких новых платных запросов',
    ]) {
      expect(notes, contains(phrase));
    }
  });
  test('5.3.2 records exact source, Commons safeguards and focus changes', () {
    final release = releases.singleWhere((r) => r.app == '5.3.2');
    expect(release.server, '0.21.2');
    expect(release.headline, 'Точный адрес');
    expect(release.highlights, hasLength(4));
    final notes = release.notes.join(' ');
    for (final phrase in [
      'трёх точно сопоставленных',
      'прежний 1917 сохранён',
      'корпуса и строения',
      'бесплатный ручной тест',
      'при серверном разрешении',
      'HTTP 200 не означает успешный поиск',
      'Частичные результаты не кэшируются',
      'Шторка «Что нового?» стала компактнее',
      '96/80',
      'не новое подтверждение точности 95%',
      'новые запросы поставщикам не запускались',
    ]) {
      expect(notes, contains(phrase));
    }
  });
  test('5.3.1 records isolated canary limitations and discovery fixes', () {
    final release = releases.singleWhere((r) => r.app == '5.3.1');
    expect(release.server, '0.21.1');
    expect(release.headline, 'Точный ракурс');
    final notes = release.notes.join(' ');
    for (final phrase in [
      'только владельцу',
      '110 ₽',
      '16 минут',
      'CC BY 4.0',
      'двух запросов анализа Qwen и одного ART',
      'без новой платной попытки',
      'не фактические расходы',
      'классическом дизайне',
      'запоздалый ответ',
      'Местоположение пока неизвестно',
      'не считается заранее подтверждённой',
      'причину (ошибка поставщика или сохранения',
      'статус каждого элемента пакета',
      'явный отказ модели',
      'безопасный домен без ссылки',
      'трассы Москвы и Бангкока доступны после перезапуска сервера',
    ]) {
      expect(notes, contains(phrase));
    }
  });
  test('The current version is described in lib/data/releases.dart', () {
    final described = releases.firstWhere((release) => release.app != null);
    expect(
      described.app,
      appVersion,
      reason: 'Add a Release for $appVersion at the top of releases',
    );
  });

  test('Every new app release has its own bundled artwork', () async {
    final seen = <String>{};
    final checksums = <String>{};
    for (final release in releases.where((r) => r.app != null)) {
      if (newestFirst(['2.21.0', release.app!])) continue;
      final art = release.artwork;
      expect(art, isNotNull, reason: release.title);
      expect(
        seen.add(art!),
        isTrue,
        reason: 'Generate new art for ${release.title}',
      );
      final bytes = await rootBundle.load(art);
      expect(bytes.lengthInBytes, greaterThan(0));
      expect(
        checksums.add(
          sha256
              .convert(
                bytes.buffer.asUint8List(
                  bytes.offsetInBytes,
                  bytes.lengthInBytes,
                ),
              )
              .toString(),
        ),
        isTrue,
        reason: 'Artwork bytes must differ for each new release',
      );
    }
  });

  test(
    'Release history includes user-visible server fixes and limitations',
    () {
      String notes(String app) =>
          releases.firstWhere((r) => r.app == app).notes.join(' ');
      final v360 = notes('3.6.0');
      for (final phrase in [
        'закрыть карточку или браузер',
        'не повторяется автоматически',
        'Qwen',
        'лимиту длины',
        'ещё требуют подтверждения',
      ]) {
        expect(v360, contains(phrase));
      }
      final v361 = notes('3.6.1');
      for (final phrase in [
        'нет дневного лимита',
        'срок обновления лимита',
        'тот же персонаж',
      ]) {
        expect(v361, contains(phrase));
      }
      final v362 = notes('3.6.2');
      for (final phrase in [
        'суффиксами',
        '«Гостиница»',
        'номер адреса',
        'Найдено ИИ · требует проверки',
        'одна новая попытка',
        'лицензии фото не ослаблены',
        'закрыть карточку',
        'перезапуска сервера',
        'без новой платной проверки',
      ]) {
        expect(v362, contains(phrase));
      }
      final server = releases.singleWhere((r) => r.server == '0.16.2');
      expect(server.app, isNull);
      expect(server.notes.join(' '), contains('точному ID'));
    },
  );

  test('Hidden Treasures notes cover the full A/B/site/photo experiment and caveats', () {
    final notes = releases.singleWhere((r) => r.app == '4.0.0').notes.join(' ');
    for (final fact in [
      'выключен по умолчанию',
      '287',
      '263',
      'OpenStreetMap',
      'не запускает платный поиск',
      'отдельно от архитектурной базы',
      'строгая, сбалансированная и расширенная',
      'Wikimedia Commons',
      'Google Maps и Booking',
      'до 10 объектов',
      'успешность реальных запросов не считается заранее подтверждённой',
      'нейтральный полный кадр',
      'Причина прежних HTTP 400 ещё не установлена',
      'UTF-8 BOM',
      'это не подтверждение успешного платного поиска',
    ]) {
      expect(notes, contains(fact));
    }
  });

  test(
    '4.0.0 records the server preflight fix and preceding server release',
    () {
      expect(releases.singleWhere((r) => r.app == '4.0.0').server, '0.17.1');
      expect(releases.singleWhere((r) => r.server == '0.17.0').app, isNull);
    },
  );

  test('Metropolises release describes actual coverage, provenance and no paid use', () {
    final entry = releases.singleWhere((r) => r.app == '5.0.0');
    expect(entry.server, '0.18.0');
    final notes = entry.notes.join(' ');
    for (final feature in [
      'Мегаполисы',
      'ТиНАО и Зеленоград',
      '290 204',
      '41 248 карточек',
      'пять исторических районов',
      '20 803',
      '523 сопоставленных',
      'Wat Lamai',
      'Wat Sila Ngu',
      'одиночные буквы, цифры и обозначения секций',
      'Контур и категория карты сохраняются',
      'платный поиск не запускается',
      '284 подходящих объекта OpenStreetMap вместо 287',
      'сведения о месте не переносятся на здание целиком',
      'трёх поисков и одного извлечения',
      'не весь город',
      'не проверено независимо',
      'Первоначальное и текущее назначение',
      'Исследование и рисунки ИИ не запускаются',
      'Петербург и Самуи',
    ]) {
      expect(notes, contains(feature));
    }
  });

  test('Verified Sources release records separate site evidence and honest benchmark', () {
    final entry = releases.singleWhere((r) => r.app == '5.0.1');
    expect(entry.server, '0.18.1');
    expect(entry.headline, 'Проверенные источники');
    final notes = entry.notes.join(' ');
    for (final phrase in [
      'четыре вручную сопоставленных',
      'ONEP',
      '4U Resort Koh Samui',
      'не доказывает принадлежность конкретного здания',
      'OpenStreetMap не меняются',
      'все 80 объектов',
      '55 из 80',
      '53 из 80',
      'верны 9 (90%)',
      '43 принятых имени',
      'Назначение подтверждено для 10',
      'января 2025 года',
      'ещё не доказаны',
      'остаются бета',
      'не менее 95%',
      'не добавляет платных запросов',
    ]) {
      expect(notes, contains(phrase));
    }
  });

  test('One Interface release records parity and remaining gaps', () {
    final entry = releases.singleWhere((r) => r.app == '5.0.2');
    expect(entry.server, '0.18.2');
    expect(entry.headline, 'Один интерфейс');
    final notes = entry.notes.join(' ');
    for (final phrase in [
      'только по явному запросу после входа',
      'без повторной отправки запроса',
      'подтверждённым соответствием конкретному зданию',
      'ИИ Бета',
      'не все здания имеют фотографии',
      'платная генерация в новых городах ещё не проверялась',
      'карта и список соседних зданий',
      'Подробнее',
      'Сохранённые рисунки и возврат после входа',
      'Дополнительная информация',
      'работы и биографии архитекторов',
      'пока не имеют такой же поддержки',
    ]) {
      expect(notes, contains(phrase));
    }
  });

  test(
    'Architectural Links documents exact credits and verified purpose limits',
    () {
      final entry = releases.singleWhere((r) => r.app == '5.0.3');
      expect(entry.server, '0.18.3');
      expect(entry.headline, 'Архитектурные связи');
      final notes = entry.notes.join(' ');
      for (final phrase in [
        'одна известная работа',
        'не делится на отдельных людей',
        'биография пока недоступна',
        'Найти назначение',
        'не перезаписываются',
        'реальный этап',
        'не более трёх разрешённых статей Wikipedia',
        'не расширение управляемого пилота',
        'Реальные платные проверки ещё не проводились',
        'подтверждённое латинское название',
        'HTTP, сервиса и XML',
        'повторный платный запуск не проводился',
        'полноэкранном просмотре',
        'автора и лицензию',
        'Манежа (Юрий Д.К.)',
        'Главпочтамта Бангкока (Supanut Arunoprayote)',
        'CC BY 4.0',
        'показ фото в приложении и платная генерация по ним ещё не проверены',
        'с 0/12 до 12/12 имён',
        'с 0/13 до 13/13 назначений',
        'не оценка точности модели',
        'остаются бета',
      ]) {
        expect(notes, contains(phrase));
      }
    },
  );

  test('The history goes from new to old and has no empty entries', () {
    expect(newestFirst([for (final r in releases) ?r.app]), isTrue);
    expect(newestFirst([for (final r in releases) ?r.server]), isTrue);
    for (final release in releases) {
      expect(release.notes, isNotEmpty, reason: release.title);
    }
    final dates = [for (final release in releases) release.date];
    expect(dates, [...dates]..sort((a, b) => b.compareTo(a)));
  });

  test('Titles name the app, or the server if only it changed', () {
    const both = Release(
      app: '2.0.0',
      server: '1.0.0',
      date: '2027-01-05',
      notes: ['Да'],
    );
    expect(both.title, 'Версия 2.0.0');
    expect(both.subtitle, '5 января 2027 · сервер 1.0.0');
    const server = Release(server: '1.0.1', date: '2027-01-05', notes: ['Да']);
    expect(server.title, 'Сервер 1.0.1');
    expect(server.subtitle, '5 января 2027');
  });

  for (final design in ['glass', 'classic']) {
    testWidgets('$design: the history opens from the settings and closes', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'appearance.design': design});
      await launch(tester, width: 600);
      await tester.tap(find.text('Настройки').last);
      await tester.pumpAndSettle();
      await openCompactSettingsSection(tester, 'about');
      await tester.ensureVisible(find.text('Что нового?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Что нового?'));
      await tester.pumpAndSettle();
      final page = design == 'glass'
          ? find.byType(GlassReleasesPage)
          : find.byType(ReleasesPage);
      expect(page, findsOneWidget);
      expect(find.text(releases.first.title), findsOneWidget);
      final latest = releases.firstWhere(
        (r) => r.app != null && r.artwork != null,
      );
      final art = find.byKey(ValueKey('release-history-artwork-${latest.app}'));
      expect(art, findsOneWidget);
      final provider = tester.widget<Image>(art).image;
      expect(provider, isA<ResizeImage>());
      final firstArt = (provider as ResizeImage).imageProvider as AssetImage;
      expect(firstArt.assetName, latest.artwork);

      final older = releases.firstWhere((r) => r.app == '2.21.0');
      await tester.scrollUntilVisible(
        find.byKey(ValueKey('release-history-artwork-${older.app}')),
        400,
        // History grows with every release; still insist on reaching the
        // exact historical art, rather than a fixed viewport travel cap.
        maxScrolls: 250,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first,
      );
      expect(
        find.byKey(const ValueKey('release-history-artwork-2.20.0')),
        findsNothing,
      );

      await tester.scrollUntilVisible(
        find.text(releases.last.title),
        400,
        maxScrolls: 150,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first,
      );

      await tester.tap(
        design == 'glass'
            ? find.byIcon(CupertinoIcons.chevron_back)
            : find.byType(BackButton),
      );
      await tester.pumpAndSettle();
      expect(page, findsNothing);
    });
  }
  for (final design in ['glass', 'classic']) {
    testWidgets('$design: the history is short, a button opens everything', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        BlocProvider(
          create: (_) => AppearanceCubit(),
          child: MaterialApp(
            theme: design == 'glass'
                ? glassThemeData(Brightness.dark)
                : ThemeData.light(),
            home: design == 'glass'
                ? const GlassReleasesPage()
                : const ReleasesPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      final release = releases.first;
      final toggle = find.byKey(
        ValueKey('release-history-toggle-${release.title}'),
      );
      await tester.scrollUntilVisible(toggle, 150, scrollable: list);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(find.text(release.highlights.first), findsOneWidget);
      expect(find.text(release.notes.first), findsNothing);
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text(release.highlights.first), findsNothing);
      for (final note in release.notes) {
        expect(find.text(note), findsOneWidget);
      }

      // Far away and back: the opened list is still open.
      await tester.drag(list, const Offset(0, -6000));
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, 9000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(toggle, 150, scrollable: list);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(find.text(release.notes.first), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text(release.notes.first), findsNothing);
      // Expanded and collapsed text have different heights. Scroll the
      // short text into view to prove it remains reachable after collapsing.
      await tester.ensureVisible(find.text(release.highlights.first));
      await tester.pumpAndSettle();
      expect(find.text(release.highlights.first).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  for (final design in ['glass', 'classic']) {
    testWidgets('$design: illustrated history fits a compact viewport', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        BlocProvider(
          create: (_) => AppearanceCubit(),
          child: MaterialApp(
            theme: design == 'glass'
                ? glassThemeData(Brightness.light)
                : ThemeData.light(),
            home: design == 'glass'
                ? const GlassReleasesPage()
                : const ReleasesPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final latest = releases.firstWhere(
        (r) => r.app != null && r.artwork != null,
      );
      final art = find.byKey(ValueKey('release-history-artwork-${latest.app}'));
      // Server-only entries above it can push the lazy card out of view.
      await tester.scrollUntilVisible(
        art,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final size = tester.getSize(art);
      expect(size.width, lessThanOrEqualTo(320));
      expect(size.width / size.height, closeTo(1.6, 0.03));
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Missing art is a non-blocking fallback, old releases stay text-only',
    (tester) async {
      const missing = Release(
        app: '99.0.0',
        date: '2026-12-30',
        notes: ['A'],
        artwork: 'missing.webp',
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReleaseHistoryArtwork(release: missing)),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
      const old = Release(app: '2.20.0', date: '2026-12-30', notes: ['A']);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: ReleaseHistoryArtwork(release: old)),
        ),
      );
      expect(find.byType(Image), findsNothing);
    },
  );
}
