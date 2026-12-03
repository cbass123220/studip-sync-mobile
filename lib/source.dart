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
  final String? id, stamp;
  final int? size;
  final List<String>? originalParts, folderIds;
  const Entry(this.url, this.name, this.folder, {this.id, this.stamp, this.size, this.originalParts, this.folderIds});
  List<String> get parts => originalParts ?? folder.split('/').where((s)=>s.isNotEmpty).toList();
}

List<Entry> parseIndex(String body, {Uri? page, bool allTypes=false}) {
  final entries = <Uri, Entry>{};
  for (final link in html.parse(body).querySelectorAll('a[href]')) {
    final href = Uri.tryParse(link.attributes['href']!);
    if (href == null) continue;
    final url = (page??coursePage).resolveUri(href).removeFragment();
    if (!inCourse(url) || !(allTypes ? RegExp(r'\.(?:pdf|docx?|pptx?|xlsx?|od[tps]|zip|7z|tar|gz|csv|txt|rtf|json|xml|png|jpe?g|svg|mp[34]|mov|webm|m|py|ipynb|tex|c|h|java|wav|rar|epub)) continue;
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
    final pages=<Uri>[coursePage], visited=<Uri>{}, files=<Uri,Entry>{};
    while(pages.isNotEmpty){
      final page=pages.removeLast();
      if(!visited.add(page))continue;
      if(visited.length>80)throw const FormatException('Mehr als 80 verlinkte Kursseiten.');
      final body=await readPage(page);
      for(final entry in parseIndex(body,page:page,allTypes:true)){files[entry.url]=entry;}
      for(final a in html.parse(body).querySelectorAll('a[href]')){
        final link=Uri.tryParse(a.attributes['href']!);if(link==null)continue;
        final u=page.resolveUri(link).removeFragment();
        if(inCourse(u) && (u.path.endsWith('.html')||u.path.endsWith('.htm')) && !visited.contains(u))pages.add(u);
      }
    }
    return files.values.toList();
  }
  Future<String> readPage(Uri page) async {
    final response = await get(page);
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 15))) {
      if (bytes.length + chunk.length > 2000000) throw const FormatException('Kursseite zu groß.');
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }
}
,caseSensitive:false).hasMatch(url.path) : url.path.toLowerCase().endsWith('.pdf'))) continue;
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
