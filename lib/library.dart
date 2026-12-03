import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'campus.dart';
import 'source.dart';

const android = channel;
const limit = 5000 * 1000 * 1000;
const reserve = 32 * 1024 * 1024;
typedef DocumentRow = Map<String,Object?>;
class SpaceLimit extends FileSystemException {
  const SpaceLimit():super('Speicherlimit oder freier Gerätespeicher erreicht.');
}
String fingerprint(String input)=>sha256.convert(utf8.encode(input)).toString();
String safeName(String name){
  var result=name.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'),'_').trim().replaceAll(RegExp(r'[. ]+$'),'');
  if(result.isEmpty)result='_';
  final points=result.runes.toList();
  if(utf8.encode(result).length>185)result=String.fromCharCodes(points.take(40));
  return result;
}
String suffixed(String name,int index){
  final dot=name.lastIndexOf('.');
  return dot<=name.lastIndexOf('/')+1?'$name ($index)':'${name.substring(0,dot)} ($index)${name.substring(dot)}';
}
List<String> hierarchy(DocumentRow row)=>[
  'TU Braunschweig',row['term'] as String? ?? publicCourse.term,row['courseName'] as String? ?? publicCourse.name,
  ...((jsonDecode(row['parts'] as String? ?? '[]') as List).cast<String>())
];

class Shelf {
  final Database db;
  final Directory home;
  String scope;
  Shelf(this.db,this.home,{this.scope='public'});

  static Future<void> upgrade(Database db)async{
    for(final item in [
      "owner TEXT NOT NULL DEFAULT 'public'","courseId TEXT NOT NULL DEFAULT 'public-la-2026'",
      "term TEXT","courseName TEXT","parts TEXT","folderIds TEXT","remote TEXT","size INTEGER",
      "stamp TEXT","savedStamp TEXT","local TEXT","excluded INTEGER DEFAULT 0","badge TEXT","private INTEGER DEFAULT 0"
    ]){await db.execute('ALTER TABLE docs ADD COLUMN $item');}
    await db.execute('CREATE TABLE slots(parent TEXT, identity TEXT, original TEXT, name TEXT COLLATE NOCASE, PRIMARY KEY(parent,identity,original), UNIQUE(parent,name))');
    await db.execute('CREATE INDEX scoped_docs ON docs(owner,courseId)');
    for(final old in await db.query('docs')){
      final folder=old['folder'] as String;
      await db.update('docs',{'term':publicCourse.term,'courseName':publicCourse.name,
        'parts':jsonEncode(folder.split('/').where((v)=>v.isNotEmpty).toList()),'remote':old['url']},
        where:'url=?',whereArgs:[old['url']]);
    }
  }
  static Future<Shelf> open()async{
    final home=await getApplicationSupportDirectory();
    final db=await openDatabase('${home.path}/catalog.db',version:2,onCreate:(db,_)async{
      await db.execute('CREATE TABLE docs(url TEXT PRIMARY KEY, name TEXT NOT NULL, folder TEXT NOT NULL, active INTEGER DEFAULT 1, hash TEXT, etag TEXT, modified TEXT)');
      await db.execute('CREATE TABLE versions(url TEXT NOT NULL, hash TEXT NOT NULL, saved INTEGER NOT NULL, PRIMARY KEY(url,hash))');
      await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      await upgrade(db);
    },onUpgrade:(db,from,to)async{if(from<2)await upgrade(db);});
    final shelf=Shelf(db,home);
    shelf.scope=await shelf.setting('activeScope')??'public';
    final tmp=File('${home.path}/incoming.part');
    if(await tmp.exists())await tmp.delete();
    return shelf;
  }
  Future<void> activate(String value)async{
    if(value!='public'&&!RegExp('^[a-f0-9]{64}\$').hasMatch(value))throw const FormatException('Ungültiges Profil.');
    if(value!='public'){
      final imported='importedPublic/$value';
      if(await setting(imported)!='yes'){
        await db.transaction((tx)async{
          for(final row in await tx.query('docs',where:'owner=? AND private=0',whereArgs:['public'])){
            final key='$value/web/${row['remote']}';
            await tx.insert('docs',{...row,'owner':value,'url':key,'local':null},conflictAlgorithm:ConflictAlgorithm.ignore);
            for(final version in await tx.query('versions',where:'url=?',whereArgs:[row['url']])){
              await tx.insert('versions',{...version,'url':key},conflictAlgorithm:ConflictAlgorithm.ignore);
            }
          }
          await tx.insert('settings',{'key':imported,'value':'yes'},conflictAlgorithm:ConflictAlgorithm.replace);
        });
      }
    }
    scope=value;await set('activeScope',value);
  }
  Future<String?> setting(String key)async=>(await db.query('settings',where:'key=?',whereArgs:[key])).firstOrNull?['value'] as String?;
  Future<void> set(String key,String value)async{await db.insert('settings',{'key':key,'value':value},conflictAlgorithm:ConflictAlgorithm.replace);}
  Future<List<DocumentRow>> documents()=>db.query('docs',where:'owner=? AND (active=1 OR hash IS NOT NULL) AND excluded=0',whereArgs:[scope],orderBy:'term,courseName,folder,name');
  Future<List<DocumentRow>> history(String key)=>db.query('versions',where:'url=?',whereArgs:[key],orderBy:'saved DESC');
  Future<DocumentRow> lookup(String key)async=>(await db.query('docs',where:'url=? AND owner=?',whereArgs:[key,scope])).single;
  Future<String> record(Course course,Entry file,{required bool private})async{
    final key=private?'$scope/${course.id}/${jsonEncode(file.folderIds??[])}/${file.id}':
      (scope=='public'?file.url.toString():'$scope/web/${file.url}');
    final values={'url':key,'owner':scope,'name':file.name,'remote':file.url.toString(),'active':1,
      'folder':file.folder,'parts':jsonEncode(file.parts),'folderIds':jsonEncode(file.folderIds),
      'term':course.term,'courseName':course.name,'courseId':course.id,'private':private?1:0,if(file.size!=null)'size':file.size,'stamp':file.stamp};
    await db.transaction((tx)async{
      await tx.insert('docs',values,conflictAlgorithm:ConflictAlgorithm.ignore);
      await tx.update('docs',values,where:'url=?',whereArgs:[key]);
    });
    return key;
  }
  // Existing public catalog API, including previously cached v1 data.
  Future<void> index(List<Entry> files)async{
    for(final item in files){await record(publicCourse,item,private:false);}
    await finishIndex(publicCourse,files.map((e)=>e.url.toString()).toSet(),private:false);
  }
  Future<void> finishIndex(Course course,Set<String> seen,{required bool private})async{
    await db.transaction((tx)async{
      final rows=await tx.query('docs',columns:['url'],where:'owner=? AND courseId=? AND private=? AND active=1',whereArgs:[scope,course.id,private?1:0]);
      for(final r in rows){if(!seen.contains(r['url']))await tx.update('docs',{'active':0},where:'url=?',whereArgs:[r['url']]);}
    });
  }
  File blob(String hash){
    if(!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash))throw const FormatException('Ungültige Dateireferenz.');
    return File('${home.path}/$hash.pdf');
  }
  Future<int> usage()async=>await android.invokeMethod<int>('storedBytes')??0;
  Future<String> slot(String parent,String id,String name)async{
    final safe=safeName(name);
    return db.transaction((tx)async{
      final args=[parent,id,name];
      final existing=await tx.query('slots',where:'parent=? AND identity=? AND original=?',whereArgs:args);
      if(existing.isNotEmpty)return existing.first['name'] as String;
      var candidate=safe;
      for(var i=2;;i++){
        if((await tx.query('slots',where:'parent=? AND name=?',whereArgs:[parent,candidate])).isEmpty)break;
        candidate=suffixed(safe,i);
      }
      await tx.insert('slots',{'parent':parent,'identity':id,'original':name,'name':candidate});
      return candidate;
    });
  }
  Future<String> physical(DocumentRow row)async{
    var path='Unterlagen/$scope';
    final folders=hierarchy(row);
    final folderIds=(jsonDecode(row['folderIds'] as String? ?? 'null') as List?)?.cast<String>()??[];
    for(var i=0;i<folders.length;i++){
      final id=i==2?'course:${row['courseId']}':(i>=3&&i-3<folderIds.length?folderIds[i-3]:'folder:${folders[i]}');
      path='$path/${await slot(path,id,folders[i])}';
    }
    return '$path/${await slot(path,row['url'] as String,row['name'] as String)}';
  }
  Future<String> digest(File file)async=>(await sha256.bind(file.openRead()).first).toString();
  Future<bool> available(DocumentRow row)async{
    final hash=row['hash'] as String?;
    return hash!=null&&await blob(hash).exists();
  }
  Future<String> materialize(DocumentRow row,String hash)async{
    var relative=await physical(row);
    var file=File('${home.path}/$relative');
    if(await file.exists()){
      final actual=await digest(file);
      if(actual==hash)return relative;
      if(row['local']!=relative || actual!=row['hash']){
        final requested=relative;
        for(var i=2;;i++){
          relative=suffixed(requested,i);file=File('${home.path}/$relative');
          if(!await file.exists())break;
          if(await digest(file)==hash)return relative;
        }
      }
    }
    await file.parent.create(recursive:true);
    try{
      await android.invokeMethod<void>('linkBlob',{'hash':hash,'relative':relative});
    }catch(_){
      var dir=file.parent;
      final root=Directory('${home.path}/Unterlagen');
      while(dir.path.startsWith('${root.path}/') && await dir.exists() && await dir.list().isEmpty){
        await dir.delete();dir=dir.parent;
      }
      rethrow;
    }
    return relative;
  }
  Future<void> relink(DocumentRow row)async{
    final hash=row['hash'] as String;
    final path=await materialize(row,hash);
    await db.update('docs',{'local':path},where:'url=?',whereArgs:[row['url']]);
  }
  Future<bool> store(DocumentRow row,Stream<List<int>> stream,int cap,int expected,String? etag,String? modified,{void Function(int)? received})async{
    if(cap<0||expected>cap)throw const SpaceLimit();
    final tmp=File('${home.path}/incoming.part');
    final out=await tmp.open(mode:FileMode.write);
    var bytes=0;
    try{
      try{
        await for(final chunk in stream){bytes+=chunk.length;if(bytes>cap)throw const SpaceLimit();await out.writeFrom(chunk);received?.call(chunk.length);}
        await out.flush();
      }finally{await out.close();}
      if(expected>=0 && expected!=bytes)throw const FormatException('Unvollständiger Download.');
      if((row['name'] as String).toLowerCase().endsWith('.pdf')){
        final handle=await tmp.open();
        try{if(ascii.decode(await handle.read(5),allowInvalid:true)!='%PDF-')throw const FormatException('Ungültiger PDF-Inhalt.');}finally{await handle.close();}
      }
      final hash=await digest(tmp),target=blob(hash);
      if(await target.exists() && await digest(target)!=hash){
        await target.rename('${target.path}.${DateTime.now().microsecondsSinceEpoch}.retained');
      }
      if(!await target.exists())await tmp.rename(target.path);
      final path=await materialize(row,hash);
      final changed=hash!=row['hash'];
      await db.transaction((tx)async{
        await tx.insert('versions',{'url':row['url'],'hash':hash,'saved':DateTime.now().millisecondsSinceEpoch},conflictAlgorithm:ConflictAlgorithm.ignore);
        await tx.update('docs',{'hash':hash,'local':path,'size':bytes,'etag':etag,'modified':modified,'savedStamp':row['stamp'],
          if(changed)'badge':row['hash']==null?'Neu':'Aktualisiert'},where:'url=?',whereArgs:[row['url']]);
      });
      return changed;
    }finally{if(await tmp.exists())await tmp.delete();}
  }
  Future<void> exclude(DocumentRow row)async{
    final hash=row['hash'] as String?,path=row['local'] as String?;
    if(path!=null&&hash!=null){
      final local=File('${home.path}/$path');
      if(await local.exists()&&await digest(local)==hash){
        await local.delete();
        var dir=local.parent;
        final base=Directory('${home.path}/Unterlagen').absolute.path;
        while(dir.absolute.path.startsWith('$base${Platform.pathSeparator}')||dir.absolute.path.startsWith('$base/')){
          if(!await dir.list().isEmpty)break;
          await dir.delete();dir=dir.parent;
        }
      }
    }
    final hashes=await history(row['url'] as String);
    await db.transaction((tx)async{
      await tx.update('docs',{'excluded':1,'hash':null,'local':null,'badge':null},where:'url=?',whereArgs:[row['url']]);
      await tx.delete('versions',where:'url=?',whereArgs:[row['url']]);
    });
    for(final version in hashes){
      final h=version['hash'] as String;
      if((await db.query('versions',where:'hash=?',whereArgs:[h],limit:1)).isEmpty){
        final f=blob(h);if(await f.exists() && await digest(f)==h)await f.delete();
      }
    }
  }
}
