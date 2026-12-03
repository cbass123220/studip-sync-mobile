import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'source.dart';

const campusHost = 'studip.tu-braunschweig.de';
final coursesPage = Uri.https(campusHost, '/dispatch.php/my_courses');
final hexId = RegExp(r'^[a-fA-F0-9]{32}$');
const channel = MethodChannel('de.studipsync.mobile/documents');
const publicCourseId = 'public-la-2026';
class Course {
  final String id, term, name;
  const Course(this.id,this.term,this.name);
  Map<String,String> toJson()=>{'id':id,'term':term,'name':name};
  factory Course.fromJson(Map data)=>Course(data['id'],data['term'],data['name']);
  Uri get root=>Uri.https(campusHost,'/dispatch.php/course/go',{'to':id,'redirect_to':'dispatch.php/course/files'});
}
const publicCourse = Course(publicCourseId,'WiSe 2026/27','Lineare Algebra für Elektrotechnik');
bool sameCampus(Uri u)=>u.scheme=='https' && u.host==campusHost && u.port==443 && u.userInfo.isEmpty;
final folderRoute=RegExp(r'^/dispatch\.php/(?:course/)?files/index/([a-fA-F0-9]{32})/?$');
final detailsRoute=RegExp(r'^/dispatch\.php/file/details/([a-fA-F0-9]{32})/?$');
final downloadRoute=RegExp(r'^/dispatch\.php/file/download/([a-fA-F0-9]{32})(?:/|$)');
final normalRoute=RegExp(r'^/(?:dispatch\.php/)?download/(?:normal|force_download)/[0-9]+/([^/]+)/');
bool permitted(Uri u){
  if(!sameCampus(u) || u.pathSegments.any((v)=>v=='.'||v=='..'||v.contains('/')||v.contains('\\')))return false;
  final p=u.path;
  if(u.queryParameters.keys.any((k)=>RegExp(r'(delete|remove|move|copy|cancel_login|logout|action|cmd)',caseSensitive:false).hasMatch(k)))return false;
  return p==coursesPage.path || (p=='/dispatch.php/course/go' && hexId.hasMatch(u.queryParameters['to']??'') && u.queryParameters['redirect_to']=='dispatch.php/course/files') ||
    RegExp(r'^/dispatch\.php/(?:course/)?files(?:/(?:index|flat))?/?$').hasMatch(p) ||
    folderRoute.hasMatch(p)||detailsRoute.hasMatch(p)||fileId(u)!=null;
}
String? fileId(Uri u){
  if(!sameCampus(u))return null;
  final query=u.queryParameters['file_id'];
  if(u.path=='/sendfile.php' && query!=null && hexId.hasMatch(query))return query;
  return downloadRoute.firstMatch(u.path)?.group(1)??normalRoute.firstMatch(u.path)?.group(1);
}
Uri withinCourse(Uri u,String cid)=>u.replace(queryParameters:{...u.queryParameters,'cid':cid}).removeFragment();
class LoginNeeded implements Exception {const LoginNeeded();}
class Page {
  final Uri url;
  final String body;
  const Page(this.url,this.body);
}
class ListingProblem implements Exception {
  final String location;
  const ListingProblem(this.location);
}
List<Course> courseList(String body){
  final doc=html.parse(body), result=<String,Course>{};
  for(final table in doc.querySelectorAll('main table,#layout_content table')){
    final term=table.querySelector('caption')?.text.trim()??'Veranstaltungen';
    for(final a in table.querySelectorAll('tbody tr a[href]')){
      final uri=coursesPage.resolve(a.attributes['href']!);
      final id=uri.queryParameters['to'];
      if(sameCampus(uri)&&uri.path=='/dispatch.php/course/go'&&id!=null&&hexId.hasMatch(id)&&!uri.queryParameters.containsKey('redirect_to')&&a.text.trim().isNotEmpty){
        result[id]=Course(id,term,a.text.trim());
      }
    }
  }
  return result.values.toList();
}
typedef Visit = Future<Page> Function(Uri url);
typedef Found = Future<void> Function(Entry file);
typedef Problem = void Function(String at);
typedef WorkPage = ({Uri url,List<String> names,List<String> ids});
class CampusSource {
  final HttpClient http = HttpClient()..connectionTimeout=const Duration(seconds:15);
  final String scope;
  CampusSource(this.scope);
  void close()=>http.close(force:true);
  Future<(Uri,HttpClientResponse)> request(Uri uri,{String? etag,String? modified})async{
    for(var hop=0;hop<8;hop++){
      if(!permitted(uri))throw const LoginNeeded();
      final cookie=await channel.invokeMethod<String>('campusCookie',{'url':uri.toString(),'scope':scope});
      if(cookie==null||cookie.isEmpty)throw const LoginNeeded();
      final req=await http.getUrl(uri).timeout(const Duration(seconds:20));
      req.followRedirects=false;
      req.headers.set('Cookie',cookie);
      if(etag!=null)req.headers.set('If-None-Match',etag);
      if(modified!=null)req.headers.set('If-Modified-Since',modified);
      final res=await req.close().timeout(const Duration(seconds:25));
      if(res.statusCode==200||res.statusCode==304)return (uri,res);
      if(res.isRedirect && res.headers.value('location')!=null){
        uri=uri.resolve(res.headers.value('location')!);
        await res.drain<void>().timeout(const Duration(seconds:10));continue;
      }
      final code=res.statusCode;
      await res.drain<void>().timeout(const Duration(seconds:10));
      if(code==401)throw const LoginNeeded();
      throw HttpException('HTTP $code');
    }
    throw const HttpException('Weiterleitung konnte nicht aufgelöst werden.');
  }
  Future<Page> page(Uri uri)async{
    final (finalUrl,res)=await request(uri);
    final bytes=BytesBuilder(copy:false);
    await for(final b in res.timeout(const Duration(seconds:20))){if(bytes.length+b.length>12*1024*1024)throw const FormatException('Verzeichnisantwort zu groß.');bytes.add(b);}
    final body=utf8.decode(bytes.takeBytes(),allowMalformed:true);
    if(html.parse(body).querySelector('input[type=password],form[action*="/login"] input[name=username]')!=null)throw const LoginNeeded();
    return Page(finalUrl,body);
  }
  Future<Uri> resolve(Entry entry,String course)async{
    if(!detailsRoute.hasMatch(entry.url.path))return entry.url;
    final pageResult=await page(entry.url);
    for(final a in html.parse(pageResult.body).querySelectorAll('a[href]')){
      final u=pageResult.url.resolve(a.attributes['href']!);
      if(fileId(u)!=null && permitted(u))return withinCourse(u,course);
    }
    throw const FormatException('Kein freigegebener Downloadlink in den Dateidetails.');
  }
}
int? listedSize(Element row){
  for(final node in [row,...row.querySelectorAll('[data-size],[data-bytes],.filesize,.file-size,td')]){
    final exact=int.tryParse(node.attributes['data-bytes']??node.attributes['data-size']??'');
    if(exact!=null && exact>=0)return exact;
    final match=RegExp(r'^(\d+)\s*(?:B|Bytes?)$',caseSensitive:false).firstMatch(node.text.trim());
    if(match!=null)return int.parse(match[1]!);
    final estimate=RegExp(r'^(\d+(?:[,.]\d+)?)\s*([KMGT])(i?)B$',caseSensitive:false).firstMatch(node.text.trim());
    if(estimate!=null){
      final unit=estimate[2]!.toUpperCase(),step=estimate[3]!.isEmpty?1000:1024;
      var scale=1;
      for(var i=0;i<='KMGT'.indexOf(unit);i++){scale*=step;}
      return (double.parse(estimate[1]!.replaceAll(',','.'))*scale).round();
    }
  }
  return null;
}
Future<void> walkCourse(Course course,Visit visit,Found found,{
  required Problem onProblem,required void Function(List<String>) onFolder,
  bool Function(String)? excludeFolder,bool Function()? stopped,
})async{
  final queue=ListQueue<WorkPage>()..add((url:course.root,names:[],ids:[]));
  final visited=<String>{},seenFiles=<String>{};
  while(queue.isNotEmpty){
    if(stopped?.call()==true)return;
    final item=queue.removeFirst();
    if(!visited.add(item.url.toString()))continue;
    onFolder(item.names);
    try {
      final result=await visit(item.url);
      visited.add(withinCourse(result.url,course.id).toString());
      final doc=html.parse(result.body);
      final main=doc.querySelector('main,#layout_content,#content')??doc.body!;
      if(main.querySelector('table,.messagebox_info,.empty-state,.messagebox')==null)throw const FormatException('Dateibereich nicht erkannt.');
      if(main.querySelector('.messagebox_error,.messagebox.error')!=null)throw const FormatException('Dateibereich gesperrt.');
      for(final row in main.querySelectorAll('table tbody tr,table > tr')){
        final links=<({Element a,Uri u})>[];
        for(final a in row.querySelectorAll('a[href]')){
          final raw=Uri.tryParse(a.attributes['href']!);
          if(raw==null)continue;
          final u=result.url.resolveUri(raw);
          if(permitted(u))links.add((a:a,u:u));
        }
        final child=links.where((l)=>folderRoute.hasMatch(l.u.path)).firstOrNull;
        String label(Element a)=>a.text.trim().isNotEmpty?a.text.trim():(a.attributes['title']??'').trim();
        if(child!=null){
          final name=label(child.a), id=folderRoute.firstMatch(child.u.path)!.group(1)!;
          if(name.isNotEmpty && !(excludeFolder?.call(name)??false) && !item.ids.contains(id)){
            queue.add((url:withinCourse(child.u,course.id),names:[...item.names,name],ids:[...item.ids,id]));
          }
          continue;
        }
        final detail=links.where((l)=>detailsRoute.hasMatch(l.u.path)).firstOrNull;
        final download=links.where((l)=>fileId(l.u)!=null).firstOrNull;
        final primary=detail??download;
        if(primary==null)continue;
        final id=detailsRoute.firstMatch(primary.u.path)?.group(1)??fileId(primary.u)!;
        if(!seenFiles.add(jsonEncode([...item.ids,id])))continue;
        final candidates=[label(primary.a),if(download!=null)label(download.a),row.attributes['data-name']??'',if(download!=null && download.u.pathSegments.isNotEmpty && download.u.pathSegments.last.contains('.'))download.u.pathSegments.last];
        final name=candidates.where((v)=>v.isNotEmpty && !RegExp(r'^(Info(rmationen?)?|Details|Download|Herunterladen)$',caseSensitive:false).hasMatch(v)).firstOrNull??'Datei_$id';
        final stamp=row.attributes['data-chdate']??row.querySelector('[data-chdate]')?.attributes['data-chdate'];
        await found(Entry(withinCourse((download??primary).u,course.id),name,item.names.join('/'),
          id:id,originalParts:item.names,folderIds:item.ids,stamp:stamp,size:listedSize(row)));
      }
      for(final a in main.querySelectorAll('.pagination a[href],.paging a[href],a[rel=next]')){
        final next=result.url.resolve(a.attributes['href']!);
        if(permitted(next)&&next.path.contains('/files'))queue.add((url:withinCourse(next,course.id),names:item.names,ids:item.ids));
      }
    } on LoginNeeded {rethrow;} catch(_){if(stopped?.call()!=true)onProblem([course.name,...item.names].join(' / '));}
  }
}
