// Public, unauthenticated GETs only. Never print headers, user data or bodies.
import 'dart:io';
Future<void> main() async {
  final client=HttpClient()..connectionTimeout=const Duration(seconds:8);
  try {
    for(final path in ['/dispatch.php/login','/jsonapi.php/v1/users/me','/jsonapi.php/v1/semesters']){
      try {
        final request=await client.getUrl(Uri.https('studip.tu-braunschweig.de',path));
        request.followRedirects=false;
        final response=await request.close().timeout(const Duration(seconds:10));
        final challenge=response.headers['www-authenticate']?.map((v)=>v.split(' ').first).where((v)=>RegExp(r'^[A-Za-z]+$').hasMatch(v)).join(',')??'–';
        print('$path HTTP ${response.statusCode} · ${response.headers.contentType?.mimeType} · Challenge $challenge');
      } catch(_) {print('$path nicht erreichbar');}
    }
  } finally {client.close(force:true);}
}
