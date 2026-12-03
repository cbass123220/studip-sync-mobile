import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'source.dart';
import 'library.dart';
import 'reader.dart';

void main(){runApp(const MobileApp());}
class MobileApp extends StatelessWidget {
  const MobileApp({super.key});
  @override
  Widget build(BuildContext context)=>MaterialApp(title:'Stud.IP Sync Mobile',
    theme:ThemeData(colorSchemeSeed:const Color(0xff196759),useMaterial3:true),
    darkTheme:ThemeData(colorSchemeSeed:const Color(0xff75b9a2),brightness:Brightness.dark,useMaterial3:true),
    home:const Dashboard());
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState()=>_DashboardState();
}
class _DashboardState extends State<Dashboard> {
  Shelf? shelf;
  CourseClient? connection;
  List<DocumentRow> docs=[];
  int used=0,quota=limit;
  String status='Lokale Unterlagen werden geöffnet.', query='';
  bool working=false, cancel=false;
  String? last;
  @override
  void initState(){super.initState();init();}
  Future<void> init() async {
    try {
      final s=await Shelf.open();
      shelf=s;
      last=await s.setting('last');
      quota=int.tryParse(await s.setting('quota')??'')??limit;
      await refresh();
      if(!mounted)return;
      setState(()=>status=last==null?'Wähle eine Quelle.':'Offline-Unterlagen verfügbar.');
      if(await s.setting('subscribed')=='yes' && mounted) await sync();
    } catch(_){if(mounted)setState(()=>status='Lokaler Speicher konnte nicht geöffnet werden.');}
  }
  Future<void> refresh() async {
    final rows=await shelf!.documents();
    final size=await shelf!.usage();
    if(mounted)setState((){docs=rows;used=size;});
  }
  Future<void> run(Future<void> Function(CourseClient) task) async {
    if(working || shelf==null)return;
    final client=CourseClient(); connection=client;
    setState((){working=true;cancel=false;});
    try {await task(client);}
    catch(e){if(mounted)setState(()=>status=cancel?'Abgebrochen.':switch(e){
      FileSystemException()=>'Speicher prüfen. Das Downloadlimit liegt bei 64 MB pro PDF.',
      FormatException()=>e.message,
      HttpException()=>e.message,
      SocketException()=>'Keine Verbindung. Gespeicherte PDFs kannst du weiterhin öffnen.',
      _=>'Vorgang fehlgeschlagen. Bitte erneut versuchen.'
    });}
    finally {client.close();connection=null;if(mounted){await refresh();if(mounted)setState(()=>working=false);}}
  }
  Future<void> sync() => run((client) async {
    await shelf!.set('subscribed','yes');
    if(mounted)setState(()=>status='PDF-Verzeichnis wird abgerufen …');
    final entries=await client.discover();
    if(cancel)return;
    await shelf!.index(entries);
    final saved=(await shelf!.documents()).where((r)=>r['hash']!=null && r['active']==1).toList();
    for(var i=0;i<saved.length;i++){
      if(cancel)return;
      if(mounted)setState(()=>status='Prüfe Offline-PDF ${i+1} von ${saved.length} …');
      await shelf!.download(saved[i],client,quota:quota);
    }
    if(cancel)return;
    last=DateTime.now().toIso8601String();
    await shelf!.set('last',last!);
    if(mounted)setState(()=>status='${entries.length} PDFs gefunden · ${saved.length} Offline-Dateien geprüft');
  });
  Future<void> open(DocumentRow doc) async {
    String? hash=doc['hash'] as String?;
    if(hash==null || !await shelf!.blob(hash).exists()){
      if(working)return;
      await run((client) async {
        if(mounted)setState(()=>status='Lade ${doc['name']} …');
        await shelf!.download(doc,client,quota:quota);
        hash=(await shelf!.documents()).firstWhere((e)=>e['url']==doc['url'])['hash'] as String?;
        if(mounted)setState(()=>status='Offline gespeichert.');
      });
    }
    if(mounted && hash!=null && await shelf!.blob(hash!).exists() && mounted){
      await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Reader(hash,doc['name'] as String)));
    }
  }
  Future<void> pick([String method='pick']) async {
    try {
      if(await android.invokeMethod<bool>(method)==true && mounted) {
        await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const Reader(null,'Eigenes PDF')));
      }
    } on PlatformException {if(mounted)setState(()=>status='Android-Dateiauswahl nicht verfügbar.');}
  }
  Future<void> versions(DocumentRow doc) async {
    final rows=await shelf!.history(doc['url'] as String);
    if(!mounted)return;
    final hash=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Gespeicherte Versionen'),
      children:[for(final r in rows) SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,r['hash']),
        child:Text(DateTime.fromMillisecondsSinceEpoch(r['saved'] as int).toLocal().toString().split('.').first))]));
    if(hash!=null && mounted) await Navigator.of(context).push(MaterialPageRoute(builder:(_)=>Reader(hash,doc['name'] as String)));
  }
  @override
  void dispose(){connection?.close();super.dispose();}
  @override
  Widget build(BuildContext context){
    final folders=<String,List<DocumentRow>>{};
    for(final doc in docs){
      if(!(doc['name'] as String).toLowerCase().contains(query.toLowerCase()))continue;
      folders.putIfAbsent(doc['folder'] as String,()=>[]).add(doc);
    }
    return Scaffold(appBar:AppBar(title:const Text('Stud.IP Sync Mobile')),body:SafeArea(child:Center(
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),child:ListView(padding:const EdgeInsets.all(20),children:[
        Text('TU Braunschweig',style:Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height:8),
        const Text('Öffne deine Veranstaltungen, wähle eine PDF und speichere sie für unterwegs.'),
        Wrap(spacing:8,children:[
          FilledButton.icon(onPressed:()=>pick('campus'),icon:const Icon(Icons.school_outlined),label:const Text('Meine Stud.IP-Kurse')),
          OutlinedButton.icon(icon:const Icon(Icons.open_in_browser),label:const Text('Systembrowser'),onPressed:()async{
            try{await android.invokeMethod<void>('studip');}on PlatformException{if(mounted)setState(()=>status='Kein Browser verfügbar.');}
          }),
          OutlinedButton.icon(onPressed:()=>pick(),icon:const Icon(Icons.folder_open),label:const Text('PDF vom Gerät öffnen'))]),
        const Divider(height:32),
        Text('Lineare Algebra für ET',style:Theme.of(context).textTheme.titleLarge),
        const Text('WS 2026/27 · Öffentliche Dozentenseite'),
        const SizedBox(height:8),
        Wrap(spacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[
          FilledButton.icon(onPressed:working||shelf==null?null:sync,icon:const Icon(Icons.sync),label:Text(last==null?'Dateiliste laden':'Jetzt synchronisieren')),
          if(working) TextButton(onPressed:(){cancel=true;connection?.close();setState(()=>status='Abgebrochen.');},child:const Text('Abbrechen'))
        ]),
        if(working)const LinearProgressIndicator(),
        Semantics(liveRegion:true,child:Text(status)),
        if(last!=null)Text('Letzter Abgleich: ${last!.split('.').first.replaceFirst('T',' ')}'),
        const SizedBox(height:10),
        Wrap(spacing:12,crossAxisAlignment:WrapCrossAlignment.center,children:[Text('${(used/1000000).toStringAsFixed(1)} MB lokal'),
          DropdownButton<int>(value:quota,onChanged:working||shelf==null?null:(v) async{
            if(v==null)return;
            await shelf!.set('quota',v.toString());if(mounted)setState(()=>quota=v);
          },items:[for(final mb in [500,1000,2000,5000,10000,20000,0]) DropdownMenuItem(value:mb*1000000,
            child:Text(mb==0?'Ohne Speicherlimit':'Limit: $mb MB'))])]),
        if(docs.isNotEmpty)TextField(decoration:const InputDecoration(labelText:'PDF suchen',prefixIcon:Icon(Icons.search)),
          onChanged:(v)=>setState(()=>query=v)),
        for(final group in folders.entries) ExpansionTile(key:PageStorageKey(group.key),initiallyExpanded:folders.length==1,
          title:Text(group.key.isEmpty?'Kursunterlagen':group.key),subtitle:Text('${group.value.length} Dateien'),
          children:[for(final row in group.value) ListTile(title:Text(row['name'] as String),subtitle:Text(row['hash']==null?'Bei Bedarf herunterladen':'Offline verfügbar'),
            leading:Icon(row['hash']==null?Icons.cloud_download_outlined:Icons.offline_pin_outlined),
            onTap:()=>open(row),trailing:row['hash']==null?null:IconButton(tooltip:'Versionen',onPressed:()=>versions(row),icon:const Icon(Icons.history)))])
      ])))));
  }
}
