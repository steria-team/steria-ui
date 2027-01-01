import 'dart:convert';
import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:steriaf/bloc/account/account.dart';

import 'launch.dart';

const _providers = '{"providers":["yandex","unknown"]}';

/// Accepts the ticket «good» with the secret that belongs to [challenge].
http.Client _backend(String? Function() challenge) => MockClient((request) async {
      if (request.url.path == '/v1/auth') return http.Response(_providers, 200);
      final body = json.decode(request.body) as Map<String, dynamic>;
      final sum = sha256.convert(utf8.encode(body['verifier'] as String)).bytes;
      final proven = base64Url.encode(sum).replaceAll('=', '') == challenge();
      return body['ticket'] == 'good' && proven
          ? http.Response('{"session":"s1"}', 200)
          : http.Response('{}', 403);
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<AccountCubit> open(
    List<Uri> left, {
    List<Uri>? shown,
  }) async =>
      AccountCubit(
        prefs: await SharedPreferences.getInstance(),
        leave: left.add,
        replaceAddress: (shown ?? []).add,
      );

  final site = Uri.parse('https://app.example/steria-ui/');

  test('public capability newest response wins across delayed refresh and signout', () async {
    final replies=<Completer<http.Response>>[];
    await http.runWithClient(() async {
      final account=await open([]);
      for (final current in [false,true]) {
        final old=account.refreshAccess(),next=account.refreshAccess();
        await Future<void>.delayed(Duration.zero);
        expect(replies.length,greaterThanOrEqualTo(2));
        final a=replies[replies.length-2],b=replies.last;
        b.complete(http.Response(json.encode({'providers':['yandex'],'public_read_only':current}),200));
        expect(await next,current);
        a.complete(http.Response(json.encode({'providers':['yandex'],'public_read_only':!current}),200));
        expect(await old,current);
        expect(account.state.publicReadOnly,current);
      }
      final failedOld=account.refreshAccess(),fresh=account.refreshAccess();
      await Future<void>.delayed(Duration.zero);
      replies.last.complete(http.Response('{"providers":["yandex"],"public_read_only":true}',200));
      expect(await fresh,isTrue);
      replies[replies.length-2].complete(http.Response('',503));
      expect(await failedOld,isTrue);
      expect(account.state.publicReadOnly,isTrue);
      final held=account.refreshAccess();await Future<void>.delayed(Duration.zero);
      final stale=replies.last;await account.signOut();
      stale.complete(http.Response('{"providers":["yandex"],"public_read_only":true}',200));
      expect(await held,isFalse);expect(account.state.publicReadOnly,isFalse);
      await account.close();
    },()=>MockClient((r){final q=Completer<http.Response>();replies.add(q);return q.future;}));
  });

  test('delayed OAuth startup offer cannot reopen public mode after signout and new denied refresh', () async {
    SharedPreferences.setMockInitialValues({'account.verifier':'fixture-verifier','account.provider':'yandex'});
    final offers=<Completer<http.Response>>[];
    await http.runWithClient(() async {
      final account=await open([]);
      await account.start(site.replace(queryParameters:{'signin':'fixture-ticket'}));
      expect(account.state.session,'fixture-owner');
      expect(offers,hasLength(1));
      await account.signOut();expect(account.state.publicReadOnly,isFalse);
      final latest=account.refreshAccess();await Future<void>.delayed(Duration.zero);
      expect(offers,hasLength(2));
      offers.last.complete(http.Response('{"providers":["yandex"]}',200));
      expect(await latest,isFalse);
      offers.first.complete(http.Response('{"providers":["yandex"],"public_read_only":true}',200));
      await Future<void>.delayed(Duration.zero);
      expect(account.state.session,isNull);
      expect(account.state.publicReadOnly,isFalse);
      await account.close();
    },()=>MockClient((r) async {
      if(r.url.path=='/v1/auth/session')return http.Response('{"session":"fixture-owner"}',200);
      final q=Completer<http.Response>();offers.add(q);return q.future;
    }));
  });

  test('Signs in, returns to the house and remembers it', () async {
    final left = <Uri>[];
    final shown = <Uri>[];
    await http.runWithClient(() async {
      final before = await open(left);
      expect(await before.start(site), null);
      expect(before.state.providers, [SignInProvider.yandex]);
      expect(before.state.signedIn, false);
      await before.signIn(SignInProvider.yandex, house: 'Невский, 28');
      expect(left.single.path, '/v1/auth/start');
      expect(left.single.queryParameters['provider'], 'yandex');

      final after = await open(left, shown: shown);
      final back = Uri.parse('$site?signin=good#/settings');
      expect(await after.start(back), 'Невский, 28');
      expect(after.state.session, 's1');
      expect(after.state.provider, SignInProvider.yandex);
      // The ticket does not stay in the address.
      expect('${shown.single}', '$site#/settings');

      // Coming here by the same link again changes nothing.
      final later = await open(left);
      expect(later.state.session, 's1');
      expect(await later.start(back), null);
      expect(later.state.session, 's1');

      await later.signOut();
      expect((await open(left)).state.signedIn, false);
    }, () => _backend(() => left.single.queryParameters['challenge']));
  });

  test('Says when the sign-in did not work', () async {
    for (final (query, problem) in [
      ('signin=bad', 'Войти не получилось'),
      ('signin_error=failed', 'Войти не получилось'),
      ('signin_error=denied', 'Вы не вошли'),
    ]) {
      final left = <Uri>[];
      await http.runWithClient(() async {
        await (await open(left)).signIn(SignInProvider.yandex, house: 'Дом');
        final after = await open(left);
        expect(await after.start(Uri.parse('$site?$query')), 'Дом');
        // The list of providers comes on its own.
        await pumpEventQueue();
        expect(after.state.problem, problem);
        expect(after.state.signedIn, false);
        expect(after.state.providers, isNotEmpty);
      }, () => _backend(() => left.single.queryParameters['challenge']));
    }
  });

  test('Ignores a ticket that was not asked for here', () async {
    await http.runWithClient(() async {
      final account = await open([]);
      expect(await account.start(Uri.parse('$site?signin=good')), null);
      expect(account.state.signedIn, false);
      expect(account.state.problem, null);
    }, () => _backend(() => null));
  });

  testWidgets('The settings offer to sign in and to sign out', (tester) async {
    await http.runWithClient(() async {
      await launch(tester);
      await tester.tap(find.bySemanticsLabel('Настройки').last);
      await tester.pumpAndSettle();
      expect(find.text('Войти через Яндекс'), findsOneWidget);

      SharedPreferences.setMockInitialValues(
          {'account.session': 's1', 'account.provider': 'yandex'});
      await launch(tester);
      await tester.tap(find.bySemanticsLabel('Настройки').last);
      await tester.pumpAndSettle();
      expect(find.text('Вы вошли через Яндекс'), findsOneWidget);
      await tester.tap(find.text('Выйти'));
      await tester.pumpAndSettle();
      expect(find.text('Войти через Яндекс'), findsOneWidget);
    }, () => _backend(() => null));
  });
}
