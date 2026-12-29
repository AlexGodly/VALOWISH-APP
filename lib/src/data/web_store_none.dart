// Only the website has a browser database (web_store.dart).
class WebStore {
  static Future<WebStore> open() async => throw UnsupportedError('Not a browser');
  Future<Map<String, String>> all() async => {};
  Future<String?> get(String k) async => null;
  Future<void> put(String k, String? v) async {}
}
