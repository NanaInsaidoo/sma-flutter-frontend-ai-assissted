import 'auth_api_client.dart';

class SessionStore {
  static bool claimTermWelcome(String key) => true;

  AuthSession? load() => null;

  void save(AuthSession session) {}

  void clear() {}
}
