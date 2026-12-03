import 'dart:convert';
import 'dart:io';
import 'campus.dart';
import 'library.dart';
import 'source.dart';

class Preferences {
  List<Course> courses=[];
  Set<String> terms={},off={},folders={},types={};
  bool full=true,wifi=false,videos=false,external=true,setup=false;
  int quota=limit,maxBytes=0;
  String? externalCourse;
  bool selected(Course c)=>terms.contains(c.term)&&!off.contains(c.id);
  bool excludedFolder(String name)=>folders.contains(name.toLowerCase());
  bool allows(Entry e){
    final ext=e.name.split('.').last.toLowerCase();
    return !e.parts.any(excludedFolder)&&!types.contains(ext)&&
      !(videos && {'mp4','mkv','webm','mov','avi','m4v'}.contains(ext))&&
      !(maxBytes>0 && e.size!=null && e.size!>maxBytes);
  }
  Future<void> save(Shelf shelf)=>shelf.set('preferences/${shelf.scope}',jsonEncode({
    'courses':courses.map((c)=>c.toJson()).toList(),'terms':terms.toList(),'off':off.toList(),
    'folders':folders.toList(),'types':types.toList(),'full':full,'wifi':wifi,'videos':videos,
    'external':external,'setup':setup,'quota':quota,'max':maxBytes,'map':externalCourse
  }));
  static Future<Preferences> read(Shelf shelf)async{
    final result=Preferences();
    final raw=await shelf.setting('preferences/${shelf.scope}');
    if(raw==null){
      result.quota=int.tryParse(await shelf.setting('quota')??'')??limit;
      result.setup=shelf.scope=='public'&&await shelf.setting('subscribed')=='yes';
      return result;
    }
    final m=jsonDecode(raw) as Map;
    Set<String> set(String key)=>(m[key] as List).cast<String>().toSet();
    result.courses=(m['courses'] as List).map((v)=>Course.fromJson(v)).toList();
    result.terms=set('terms');result.off=set('off');result.folders=set('folders');result.types=set('types');
    result.full=m['full'];result.wifi=m['wifi'];result.videos=m['videos'];result.external=m['external'];
    result.setup=m['setup'];result.quota=m['quota'];result.maxBytes=m['max'];result.externalCourse=m['map'];
    return result;
  }
  Course? get mapped=>courses.where((c)=>c.id==externalCourse).firstOrNull;
  bool show(DocumentRow row){
    if(row['private']==1 && (!terms.contains(row['term']) || off.contains(row['courseId'])))return false;
    if(row['private']==0 && (!external || (mapped!=null&&!selected(mapped!))))return false;
    return allows(Entry(Uri(),row['name'] as String,row['folder'] as String,size:row['size'] as int?,originalParts:hierarchy(row).skip(3).toList()));
  }
}
class Progress {
  int found=0,done=0,downloaded=0,skipped=0,filtered=0,bytes=0,known=0,unknown=0;
  bool listing=true,paused=false,login=false;
  String course='',folder='',name='',message='';
  final errors=<String>[];
  int get remaining=>found-done;
  String get summary=>'$downloaded heruntergeladen · $skipped unverändert · $filtered ausgeschlossen · ${errors.length} Fehler · $remaining offen';
}
class Payload {
  final int code,length;
  final String? etag,modified;
  final Stream<List<int>> data;
  Payload(this.code,this.data,{this.length=-1,this.etag,this.modified});
}
abstract interface class Sources {
  Future<List<Course>> courses();
  Future<void> list(Course c,bool private,Found found,Problem error,void Function(List<String>) folder,Preferences p);
  Future<Payload> fetch(DocumentRow row,{String? etag,String? modified});
  void close();
}
class NetworkSources implements Sources {
  final CampusSource campus;
  final public=CourseClient();
  bool closed=false;
  NetworkSources(String scope):campus=CampusSource(scope);
  @override Future<List<Course>> courses()async=>courseList((await campus.page(coursesPage)).body);
  @override Future<void> list(Course c,bool private,Found found,Problem error,void Function(List<String>) folder,Preferences p)async{
    if(private){await walkCourse(c,campus.page,found,onProblem:error,onFolder:folder,excludeFolder:p.excludedFolder,stopped:()=>closed);}
    else{for(final e in await public.discover()){
      final prefix='Dozentenwebseite';
      await found(Entry(e.url,e.name,[prefix,...e.parts].join('/'),originalParts:[prefix,...e.parts]));
    }}
  }
  @override Future<Payload> fetch(DocumentRow row,{String? etag,String? modified})async{
    final u=Uri.parse(row['remote'] as String),private=row['private']==1;
    final res=private?(await campus.request(await campus.resolve(Entry(u,row['name'] as String,''),row['courseId'] as String),etag:etag,modified:modified)).$2:await public.get(u,etag:etag,modified:modified);
    if(private && res.headers.contentType?.mimeType=='text/html' && !RegExp(r'\.html?$',caseSensitive:false).hasMatch(row['name'] as String)){
      await res.drain<void>().timeout(const Duration(seconds:15));throw const FormatException('Stud.IP lieferte eine Webseite statt der Datei.');
    }
    return Payload(res.statusCode,res.timeout(const Duration(seconds:25)),length:res.contentLength,etag:res.headers.value('etag'),modified:res.headers.value('last-modified'));
  }
  @override void close(){closed=true;campus.close();public.close();}
}
class TooLarge implements Exception {const TooLarge();}
class WifiRequired implements Exception {const WifiRequired();}
class Stopped implements Exception {const Stopped();}
class Sync {
  final Shelf shelf;
  final Sources sources;
  final Preferences prefs;
  final void Function() update;
  final progress=Progress();
  bool cancelled=false;
  Sync(this.shelf,this.sources,this.prefs,this.update);
  void cancel(){cancelled=true;sources.close();update();}
  Future<void> ready()async{
    if(cancelled)throw const Stopped();
    if(prefs.wifi && await android.invokeMethod<bool>('wifi')!=true)throw const WifiRequired();
  }
  Future<void> run({Future<bool> Function(Progress)? preview})async{
    final keys=<String>{};
    Future<void> scan(Course c,bool private)async{
      progress.course=c.name;progress.folder='';update();
      final courseKeys=<String>{};
      var clean=true;
      try{
        await ready();
        await sources.list(c,private,(e)async{
          if(cancelled)throw const Stopped();
          if(!prefs.allows(e)){progress.filtered++;return;}
          final key=await shelf.record(c,e,private:private);
          courseKeys.add(key);
          final row=await shelf.lookup(key);
          if(row['excluded']==1){progress.filtered++;return;}
          if(!keys.add(key))return;
          progress.found++;
          if(e.size==null){progress.unknown++;}else{progress.known+=e.size!;}
          update();
        },(at){clean=false;progress.errors.add(at);update();},(path){progress.folder=path.join(' / ');update();},prefs);
        if(clean&&!cancelled)await shelf.finishIndex(c,courseKeys,private:private);
      } on LoginNeeded {rethrow;} on WifiRequired {rethrow;} on Stopped {rethrow;} catch(_){
        if(!cancelled)progress.errors.add(c.name);
      }
    }
    try{
      await ready();
      if(shelf.scope!='public'){
        try{
          final fresh=await sources.courses();
          final known={for(final c in prefs.courses)c.id:c};
          for(final c in fresh){known[c.id]=c;}
          prefs.courses=known.values.toList();await prefs.save(shelf);
          for(final c in prefs.courses.where(prefs.selected)){await scan(c,true);}
        }on LoginNeeded{progress.login=true;progress.errors.add('Stud.IP-Anmeldung erneuern');}
        on SocketException{progress.errors.add('Stud.IP nicht erreichbar');}
        on HttpException{progress.errors.add('Stud.IP-Kursübersicht nicht erreichbar');}
        on Stopped{rethrow;} on WifiRequired{rethrow;} catch(_){progress.errors.add('Stud.IP-Kursübersicht konnte nicht gelesen werden');}
      }
      if(prefs.external && (prefs.mapped==null || prefs.selected(prefs.mapped!)))await scan(prefs.mapped??publicCourse,false);
      await ready();
      progress.listing=false;
      if(preview!=null && prefs.full && keys.isNotEmpty && !await preview(progress)){progress.message='Vorschau beendet.';return;}
      for(final key in keys){
        await ready();
        final row=await shelf.lookup(key);
        progress.course=row['courseName'] as String;progress.folder=row['folder'] as String;progress.name=row['name'] as String;update();
        if(!prefs.full && row['hash']==null){progress.done++;continue;}
        try{
          final result=await transfer(row);
          if(result){progress.downloaded++;}else{progress.skipped++;}
        } on SpaceLimit {rethrow;} on WifiRequired {rethrow;} on Stopped {rethrow;}
        on TooLarge {progress.filtered++;}
        on LoginNeeded {progress.login=true;progress.errors.add('${progress.course} / ${progress.name} · Anmeldung abgelaufen');}
        catch(_){if(cancelled)throw const Stopped();progress.errors.add('${progress.course} / ${progress.folder} / ${progress.name}');}
        progress.done++;update();
      }
      if(progress.errors.isEmpty)await shelf.set('last/${shelf.scope}',DateTime.now().toIso8601String());
      progress.message=progress.errors.isEmpty?'Abgleich abgeschlossen.':'Abgleich mit Fehlern. Beim nächsten Start erneut prüfen.';
    }on SpaceLimit{progress.paused=true;progress.message='Pausiert: Speicherlimit oder Gerätespeicher erreicht.';}
    on WifiRequired{progress.paused=true;progress.message='Pausiert: WLAN-Verbindung erforderlich.';}
    on Stopped{progress.message='Abgebrochen. Gespeicherte Dateien bleiben erhalten.';}
    finally{if(cancelled)progress.message='Abgebrochen.';sources.close();update();}
  }

  Future<bool> transfer(DocumentRow row)async{
    await ready();
    final hash=row['hash'] as String?;
    final cached=await shelf.available(row) && await shelf.digest(shelf.blob(hash!))==hash;
    if(cached && row['stamp']!=null && row['stamp']==row['savedStamp']){
      await shelf.relink(row);return false;
    }
    final payload=await sources.fetch(row,etag:cached?row['etag'] as String?:null,modified:cached?row['modified'] as String?:null);
    if(payload.code==304 && cached){await payload.data.drain<void>();await shelf.relink(row);return false;}
    if(payload.code!=200)throw const HttpException('Datei nicht verfügbar.');
    final free=await android.invokeMethod<int>('freeBytes');
    var cap=free==null?0x7fffffffffffffff:free-reserve;
    if(prefs.quota>0){final rest=prefs.quota-await shelf.usage();if(rest<cap)cap=rest;}
    Stream<List<int>> limited()async*{
      int total=0,lastCheck=0;
      await for(final part in payload.data){
        if(cancelled)throw const Stopped();
        total+=part.length;
        if(prefs.maxBytes>0 && total>prefs.maxBytes)throw const TooLarge();
        if(total-lastCheck>=4*1024*1024){await ready();lastCheck=total;}
        yield part;
      }
    }
    if(prefs.maxBytes>0 && payload.length>prefs.maxBytes){await payload.data.listen((_){ }).cancel();throw const TooLarge();}
    if(cap<0||payload.length>cap){await payload.data.listen((_){ }).cancel();throw const SpaceLimit();}
    return shelf.store(row,limited(),cap,payload.length,payload.etag,payload.modified,received:(n){progress.bytes+=n;update();});
  }
}
