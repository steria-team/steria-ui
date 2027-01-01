import 'package:equatable/equatable.dart';

/// A service that visitors can sign in with.
enum SignInProvider {
  google('Google'),
  yandex('Яндекс');

  const SignInProvider(this.title);

  final String title;
}

class AccountState extends Equatable {
  const AccountState({
    this.providers = const [],
    this.session,
    this.provider,
    this.problem,
    this.publicReadOnly = false,
  });

  /// What the backend offers. Empty when no sign-in is needed, and until the
  /// backend has answered.
  final List<SignInProvider> providers;

  /// Proves to the backend who asks. Null when nobody is signed in.
  final String? session;

  /// Where the visitor signed in.
  final SignInProvider? provider;

  /// Why the last sign-in did not work.
  final String? problem;
  final bool publicReadOnly;

  bool get signedIn => session != null;

  @override
  List<Object?> get props => [providers, session, provider, problem, publicReadOnly];
}
