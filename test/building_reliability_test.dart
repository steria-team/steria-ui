import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:steriaf/bloc/appearance/appearance.dart';
import 'package:steriaf/bloc/city/city.dart';
import 'package:steriaf/bloc/house/building_fact.dart';
import 'package:steriaf/bloc/house/house_data.dart';
import 'package:steriaf/ui/glass/glass_theme.dart';
import 'package:steriaf/ui/widgets/building_card_facts.dart';
import 'package:steriaf/ui/widgets/building_reliability.dart';
import 'package:steriaf/ui/widgets/fact_accuracy_badge.dart';

void main() {
  test('the summary reports heterogeneous evidence, never a confidence score', () {
    final fields = [
      const ReliabilityField(field: 'name', title: 'Название',
          fact: BuildingFact(value: 'Дом', confidence: BuildingFactConfidence.mapDerived)),
      const ReliabilityField(field: 'years', title: 'Год',
          fact: BuildingFact(value: '1900', confidence: BuildingFactConfidence.verified)),
      const ReliabilityField(field: 'style', title: 'Стиль',
          fact: BuildingFact(), filtered: true),
    ];
    final summary = BuildingReliabilitySummary(fields: fields);
    expect(summary.statusLabel, 'Сведения разной надёжности');
    expect(summary.mood, BuildingFactConfidence.sourceReported);
    expect(fields.last.label, 'Скрыто точностью');
    final legacy = reliabilityFact('Старый каталог', null, null);
    expect(legacy.displayConfidence, BuildingFactConfidence.unknown);
    expect(legacy.sources, isEmpty);
    expect(const BuildingReliabilitySummary(fields: []).statusLabel,
        'Сведения пока неизвестны');
  });

  testWidgets('photo provenance is explicit and old photos stay compatible', (tester) async {
    final photo = HousePhoto.fromJson({
      'url': '/v1/photo/example',
      'page': 'https://commons.wikimedia.org/wiki/File:Example.jpg',
      'author': 'Автор',
      'license': 'CC BY-SA 4.0',
      'license_url': 'https://creativecommons.org/licenses/by-sa/4.0/',
      'usage': 'display_only',
      'generation_eligible': false,
      'capture_date': '1990-05-12',
      'visual_scope': 'Историческое фото: здание в процессе строительства.',
      'current_appearance_verified': false,
    });
    expect(photo.captureDate, '1990-05-12');
    expect(photo.visualScope, 'Историческое фото: здание в процессе строительства.');
    expect(photo.currentAppearanceVerified, isFalse);
    const old = HousePhoto(asset: 'old.jpg', file: 'Old.jpg',
        author: 'Автор', license: 'CC0');
    expect(old.captureDate, isNull);
    expect(old.visualScope, isNull);
    expect(old.currentAppearanceVerified, isNull);
    await tester.pumpWidget(BlocProvider(
      create: (_) => AppearanceCubit(),
      child: MaterialApp(home: Scaffold(body: Center(
        child: BuildingReliabilitySummary(fields: const [], photo: photo),
      ))),
    ));
    await tester.tap(find.byKey(const ValueKey('building-reliability-summary')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('reliability-photo')));
    expect(find.text('Дата съёмки по источнику: 1990-05-12'), findsOneWidget);
    expect(find.byKey(const ValueKey('photo-visual-scope')), findsOneWidget);
    expect(find.text('Историческое фото: здание в процессе строительства.'), findsOneWidget);
    expect(find.text('Текущий внешний вид не подтверждён.'), findsOneWidget);
    expect(find.text('Условия лицензии'), findsOneWidget);
    expect(find.textContaining('Генерация ИИ выключена'), findsNothing);
    expect(find.text('Текущий вид подтверждён по данным источника.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final glass in [true, false]) {
    for (final theme in [Brightness.light, Brightness.dark]) {
      for (final width in [320.0, 390.0]) {
        testWidgets('one accessible reliability button at large text: $glass $theme $width', (tester) async {
          tester.view.physicalSize = Size(width, 740);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final semantics = tester.ensureSemantics();
          final source = BuildingFactSource(
            value: '1900 — 1905', title: 'Официальный архитектурный реестр',
            url: Uri.parse('https://example.org/record'),
            confidence: BuildingFactConfidence.sourceReported,
            snapshot: DateTime(2026, 12, 30),
          );
          final fields = [
            ReliabilityField(field: 'years', title: 'Год постройки',
                fact: BuildingFact(value: source.value,
                    confidence: source.confidence, sources: [source])),
            const ReliabilityField(field: 'architect', title: 'Архитектор',
                fact: BuildingFact(confidence: BuildingFactConfidence.conflict, conflict: true)),
            const ReliabilityField(field: 'style', title: 'Стиль',
                fact: BuildingFact(), filtered: true),
          ];
          await tester.pumpWidget(BlocProvider(
            create: (_) => AppearanceCubit(),
            child: MaterialApp(
              theme: glass ? glassThemeData(theme)
                  : ThemeData(brightness: theme),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(body: Center(child: Padding(
                padding: const EdgeInsets.all(12),
                child: BuildingReliabilitySummary(fields: fields,
                    mode: ResearchAccuracy.strict),
              ))),
            ),
          ));
          final button = find.byKey(const ValueKey('building-reliability-summary'));
          expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
          expect(find.bySemanticsLabel(RegExp('Надёжность сведений: Есть разночтения')),
              findsOneWidget);
          expect(find.byType(EvidenceCat), findsOneWidget);
          expect(find.byType(FactAccuracyBadge), findsNothing);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
          expect(find.text('Точность сведений: Строгая'), findsOneWidget);
          final field = find.byKey(const ValueKey('reliability-field-years'));
          await tester.ensureVisible(field);
          await tester.tap(field);
          await tester.pumpAndSettle();
          expect(find.text('Официальный архитектурный реестр'), findsWidgets);
          expect(find.text('Область: здание, не организация внутри него.'), findsOneWidget);
          Navigator.of(tester.element(find.text('Область: здание, не организация внутри него.'))).pop();
          await tester.pumpAndSettle();
          final hidden = find.byKey(const ValueKey('reliability-field-style'));
          await tester.ensureVisible(hidden);
          expect(find.text('Скрыто точностью'), findsOneWidget);
          expect(tester.takeException(), isNull);
          semantics.dispose();
        });
      }
    }
  }
}
