import 'dart:convert';
import 'dart:io';
import 'package:studip_sync_mobile/campus.dart';
import 'package:studip_sync_mobile/sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:studip_sync_mobile/library.dart';
import 'package:studip_sync_mobile/source.dart';

List<int> fixture(String label){
  final body='BT /F1 14 Tf 10 100 Td ($label) Tj ET';
  final objects=['<< /Type /Catalog /Pages 2 0 R >>','<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>',
    '<< /Length ${body.length} >>\nstream\n$body\nendstream','<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>'];
  final out=StringBuffer('%PDF-1.4\n');final offsets=[0];
  for(var i=0;i<objects.length;i++){offsets.add(out.length);out.write('${i+1} 0 obj\n${objects[i]}\nendobj\n');}
  final start=out.length;
  out.write('xref\n0 6\n0000000000 65535 f \n');
  for(final pos in offsets.skip(1)){out.write('${pos.toString().padLeft(10,'0')} 00000 n \n');}
  out.write('trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n');
  return ascii.encode(out.toString());
}

class FakeSources implements Sources {
  final lists=<String,List<Entry>>{}, bytes=<String,List<int>>{};
  final requested=<String>[], bodies=<String>[];
  String? fail,etag;
  @override Future<List<Course>> courses()async=>[];
  @override Future<void> list(Course c,bool private,Found found,Problem error,void Function(List<String>) folder,Preferences p)async{
    for(final e in lists[c.id]??<Entry>[]){if(p.allows(e))await found(e);}
  }
  @override Future<Payload> fetch(DocumentRow row,{String? etag,String? modified})async{
    final name=row['name'] as String;
    requested.add(name);
    if(fail==name){return Payload(200,Stream.fromIterable([bytes[name]!.take(3).toList()]),length:bytes[name]!.length);}
    if(etag!=null&&etag==this.etag)return Payload(304,const Stream.empty());
    bodies.add(name);
    return Payload(200,Stream.value(bytes[name]!),length:bytes[name]!.length,etag:this.etag);
  }
  @override void close(){}
}
void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Default full sync, two courses, nested files, updates, exclusion and recovery',(_)async{
    final shelf=await Shelf.open();await shelf.activate('1'*64);
    const one=Course('1','WS','Physik'),two=Course('2','WS','Mathe');
    final pref=Preferences()..courses=[one,two]..terms={'WS'}..external=false;
    final net=FakeSources()..etag='first';
    Entry entry(String id,String name,List<String> parts)=>Entry(Uri.https(campusHost,'/sendfile.php',{'file_id':id}),name,parts.join('/'),id:id,originalParts:parts,folderIds:parts);
    final pdf=entry('a','Blatt.pdf',['Labor','Woche']),zip=entry('b','Profil.csv',[]),broken=entry('c','Aufgabe.pdf',['Später']);
    net.lists['1']=[pdf];net.lists['2']=[zip,broken];net.bytes.addAll({'Blatt.pdf':fixture('A'),'Profil.csv':ascii.encode('a,b'),'Aufgabe.pdf':fixture('B')});
    Future<Progress> run()async{final job=Sync(shelf,net,pref,(){});await job.run();return job.progress;}
    net.fail='Aufgabe.pdf';final first=await run();
    expect(first.downloaded,2);expect(first.errors,hasLength(1));expect(await File('${shelf.home.path}/incoming.part').exists(),false);
    var docs=await shelf.documents();
    final initial=docs.firstWhere((r)=>r['name']=='Blatt.pdf');
    expect(initial['local'],endsWith('TU Braunschweig/WS/Physik/Labor/Woche/Blatt.pdf'));
    expect(await File('${shelf.home.path}/${initial['local']}').exists(),true);
    net.fail=null;net.bodies.clear();await run();expect(net.bodies,['Aufgabe.pdf']);
    net.bodies.clear();await run();expect(net.bodies,isEmpty);
    await File('${shelf.home.path}/${initial['local']}').delete();await shelf.blob(initial['hash'] as String).delete();
    await run();expect(net.bodies,['Blatt.pdf']);
    final notes=File('${shelf.home.path}/${initial['local']}.notizen');await notes.writeAsString('meins');
    net.etag='next';net.bytes['Blatt.pdf']=fixture('changed');await run();
    expect(await shelf.history(initial['url'] as String),hasLength(2));expect(await notes.readAsString(),'meins');
    final current=await shelf.lookup(initial['url'] as String);
    final rendered=await android.invokeMapMethod<String,dynamic>('render',{'hash':current['hash'],'page':0});
    expect(rendered!['count'],1);
    await shelf.exclude(docs.firstWhere((r)=>r['name']=='Profil.csv'));net.requested.clear();await run();
    expect(net.requested, isNot(contains('Profil.csv')));
    net.lists['1']=[];await run();expect((await shelf.lookup(initial['url'] as String))['active'],0);
    net.lists['1']=[entry('d','Neu.csv',['Bisher leer'])];net.bytes['Neu.csv']=ascii.encode('x');
    pref.quota=1;final paused=await run();expect(paused.paused,true);
    pref.quota=limit;await run();docs=await shelf.documents();expect(docs.firstWhere((r)=>r['name']=='Neu.csv')['hash'],isNotNull);
    await shelf.activate('public');await shelf.db.close();
  });
  testWidgets('Public and private copies share storage and preserve an edited original',(_)async{
    final shelf=await Shelf.open();await shelf.activate('2'*64);
    const course=Course('course','WS','LA');
    final bytes=fixture('dedup');
    final before=await shelf.usage();
    Future<DocumentRow> save(Entry entry,bool private)async{
      final key=await shelf.record(course,entry,private:private);
      await shelf.store(await shelf.lookup(key),Stream.value(bytes),10000,bytes.length,null,null);
      return shelf.lookup(key);
    }
    final campus=await save(Entry(Uri.https(campusHost,'/sendfile.php'),'Blatt.pdf','Woche',id:'file'),true);
    final web=await save(Entry(coursePage.resolve('Blatt.pdf'),'Blatt.pdf','Dozentenwebseite'),false);
    expect(campus['hash'],web['hash']);expect(campus['local'],isNot(web['local']));
    expect(await shelf.usage()-before, inInclusiveRange(bytes.length, bytes.length * 3));
    final original=File('${shelf.home.path}/${campus['local']}');
    await original.delete();await original.writeAsString('Meine Fassung');
    final changed=fixture('revision');
    await shelf.store(campus,Stream.value(changed),10000,changed.length,null,null);
    expect(await original.readAsString(),'Meine Fassung');
    expect((await shelf.lookup(campus['url'] as String))['local'],isNot(campus['local']));
    await shelf.activate('public');await shelf.db.close();
  });
  testWidgets('Offline PDFs survive restart, duplicate URLs and source updates',(_)async{
    final entries=parseIndex('<a href="tests/a.pdf">A</a><a href="tests/b.pdf">B</a>');
    final shelf=await Shelf.open();
    await shelf.index(entries);
    final rows=await shelf.documents();
    final v1=fixture('One'); final v2=fixture('Two');
    for(final row in rows){await shelf.store(row,Stream.value(v1),10000,v1.length,null,null);}
    final identical=await shelf.documents();
    expect(identical.map((r)=>r['hash']).toSet(),hasLength(1));
    await expectLater(shelf.store(rows.first,Stream.value(v2),2,-1,null,null),throwsA(isA<FileSystemException>()));
    await shelf.store(rows.first,Stream.value(v2),10000,v2.length,null,null);
    expect(await shelf.history(entries.first.url.toString()),hasLength(2));
    await shelf.index([]);await shelf.db.close();
    final again=await Shelf.open();final saved=await again.documents();
    expect(saved,hasLength(2));
    for(final doc in saved){
      final rendered=await android.invokeMapMethod<String,dynamic>('render',{'hash':doc['hash'],'page':0});
      expect(rendered!['count'],1);expect(rendered['image'],isNotEmpty);
    }
    await again.db.close();
  });
}
