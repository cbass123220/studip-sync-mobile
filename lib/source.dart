import 'dart:convert';
import 'dart:io';
import 'package:html/parser.dart' as html;

final coursePage = Uri.parse('https://www.iaa.tu-bs.de/vbach/2026-27_WiSe/LA-f-ET/LA-f-ET.html');
final courseRoot = coursePage.resolve('./');

bool inCourse(Uri uri) {
  if (uri.scheme != 'https' || uri.userInfo.isNotEmpty || uri.origin != courseRoot.origin) return false;
  final parts = uri.pathSegments;
  if (parts.any((s) => s == '..' || s == '.' || s.contains('/') ||
      s.contains('\\') || s.contains('%') || s.codeUnits.any((v) => v < 32))) return false;
  return uri.path.startsWith(courseRoot.path);
}

class Entry {
  final Uri url;
  final String name;
  final String folder;
  const Entry(this.url, this.name, this.folder);
}

List<Entry> parseIndex(String body) {
  final entries = <Uri, Entry>{};
  for (final link in html.parse(body).querySelectorAll('a[href]')) {
    final href = Uri.tryParse(link.attributes['href']!);
    if (href == null) continue;
    final url = coursePage.resolveUri(href).removeFragment();
    if (!inCourse(url) || !url.path.toLowerCase().endsWith('.pdf')) continue;
    final parts = url.pathSegments.skip(courseRoot.pathSegments.length - 1).toList();
    entries[url] = Entry(url, parts.last, parts.take(parts.length - 1).join('/'));
  }
  return entries.values.toList()..sort((a,b) => a.name.compareTo(b.name));
}

class CourseClient {
  final HttpClient _client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  void close() => _client.close(force: true);
  Future<HttpClientResponse> get(Uri uri, {String? etag, String? modified}) async {
    for (var i = 0; i < 4; i++) {
      if (!inCourse(uri)) throw const FormatException('Link außerhalb des Kursordners.');
      final request = await _client.getUrl(uri).timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      if (etag != null) request.headers.set('If-None-Match', etag);
      if (modified != null) request.headers.set('If-Modified-Since', modified);
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode == 304 || response.statusCode == 200) return response;
      final redirect = response.headers.value('location');
      if (!response.isRedirect || redirect == null) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      uri = uri.resolve(redirect);
      await response.drain<void>().timeout(const Duration(seconds: 10));
    }
    throw const HttpException('Zu viele Weiterleitungen.');
  }

  Future<List<Entry>> discover() async {
    final response = await get(coursePage);
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > 2000000) throw const FormatException('Kursseite zu groß.');
      bytes.addAll(chunk);
    }
    return parseIndex(utf8.decode(bytes, allowMalformed: true));
  }
}
