import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'campus.dart';
import 'explorer.dart';
import 'library.dart';
import 'reader.dart';
import 'sync.dart';

void main()=>runApp(const MobileApp());
class MobileApp extends StatelessWidget {
  const MobileApp({super.key});
  @override Widget build(BuildContext context)=>MaterialApp(title:'Stud.IP Sync Mobile',
    theme:ThemeData(colorSchemeSeed:const Color(0xff196759),useMaterial3:true),
    darkTheme:ThemeData(colorSchemeSeed:const Color(0xff75b9a2),brightness:Brightness.dark,useMaterial3:true),home:const Dashboard());
}
class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override State<Dashboard> createState()=>_DashboardState();
}
class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  Shelf? shelf;
  Preferences prefs=Preferences();
  List<DocumentRow> rows=[];
  Sync? running;
  Progress? stats;
  int used=0,tab=0;
  bool locked=false;
  String status='',last='';
  DateTime repaint=DateTime(2000);
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);init();}
  bool wasPaused=false;
  bool initialized=false;
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.paused)wasPaused=true;
    if(state==AppLifecycleState.resumed && wasPaused){
      wasPaused=false;
      if(initialized && prefs.setup && !locked)sync();
    }
  }
  Future<void> init()async{
    try{
      shelf=await Shelf.open();
      final current=await android.invokeMethod<String>('scope');
      if(shelf!.scope!='public' && ((current!=null && current!=shelf!.scope)||await android.invokeMethod<bool>('signedOut')==true))await shelf!.activate('public');
      await restore();
      initialized=true;
      if(mounted && prefs.setup)await sync();
    }catch(_){say('Lokale Bibliothek konnte nicht geöffnet werden.');}
  }
  Future<void> restore()async{
    await android.invokeMethod<void>('visibleScope',{'scope':shelf!.scope});
    prefs=await Preferences.read(shelf!);
    last=await shelf!.setting('last/${shelf!.scope}')??'';
    await refresh();
  }
  Future<void> refresh()async{
    final docs=await shelf!.documents();
    final bytes=await shelf!.usage();
    if(mounted)setState((){rows=docs.where(prefs.show).toList();used=bytes;});
  }
  void say(String text){if(mounted)setState(()=>status=text);}
  void tick(){
    final now=DateTime.now();
    if(mounted && now.difference(repaint).inMilliseconds>=100){repaint=now;setState((){});}
  }
  Future<void> courses()async{
    if(locked)return;
    setState(()=>locked=true);
    var chosen=false;
    try{
      final result=await android.invokeMapMethod<String,dynamic>('selectCourses');
      if(result==null){
        final scope=await android.invokeMethod<String>('scope');
        if(shelf!.scope!='public'&&scope!=shelf!.scope){await shelf!.activate('public');await restore();}
        say('Auf der Stud.IP-Veranstaltungsseite den Semesterfilter wählen und „Kurse übernehmen“ antippen.');
        return;
      }
      final list=(jsonDecode(result['courses'] as String) as List);
      final catalog=[for(final c in list) if(c is List && c.length==3 && hexId.hasMatch(c[0].toString())) Course(c[0],c[2],c[1])];
      await shelf!.activate(result['scope'] as String);
      await restore();
      prefs.courses={for(final c in [...prefs.courses,...catalog])c.id:c}.values.toList();
      if(prefs.terms.isEmpty&&catalog.isNotEmpty)prefs.terms.add(catalog.first.term);
      if(prefs.externalCourse==null){
        final options=catalog.where((c)=>RegExp(r'lineare algebra',caseSensitive:false).hasMatch(c.name) && RegExp('2026|26/27').hasMatch(c.term)).toList();
        if(options.length==1)prefs.externalCourse=options.single.id;
      }
      if(mounted)chosen=await settingsDialog();
    }catch(_){say('Stud.IP-Auswahl konnte nicht übernommen werden.');}
    finally{if(mounted)setState(()=>locked=false);}
    if(chosen&&mounted)await sync();
  }
  Future<bool> settingsDialog()async{
    final ok=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>Settings(prefs,shelf!)));
    if(ok==true){prefs.setup=true;await prefs.save(shelf!);}
    else{prefs=await Preferences.read(shelf!);}
    await refresh();return ok==true;
  }
  Future<void> sync()async{
    if(!mounted||locked||shelf==null)return;
    if(!prefs.setup && shelf!.scope=='public'){await courses();return;}
    final engine=Sync(shelf!,NetworkSources(shelf!.scope),prefs,tick);
    setState((){locked=true;running=engine;stats=engine.progress;status='';});
    final first=await shelf!.setting('confirmed/${shelf!.scope}')!='yes';
    try{
      prefs.setup=true;await prefs.save(shelf!);
      await engine.run(preview:first?(p)async{
        if(!mounted)return false;
        final accept=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Erster vollständiger Download'),
          content:Text('${p.found} Dateien gefunden. Bekannte Gesamtgröße: ${formatSize(p.known)}. Bei ${p.unknown} Dateien meldet die Quelle keine Größe.'),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Später')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Alle herunterladen'))]));
        if(accept==true)await shelf!.set('confirmed/${shelf!.scope}','yes');return accept==true;
      }:null);
      last=await shelf!.setting('last/${shelf!.scope}')??'';
      say(engine.progress.message);
    }catch(_){say('Abgleich unterbrochen. Erneut synchronisieren oder die Anmeldung prüfen.');}
    finally{engine.sources.close();if(mounted){await refresh();if(mounted)setState((){locked=false;running=null;});}}
  }
  Future<void> open(DocumentRow original)async{
    var row=original;
    try{
      if(!await shelf!.available(row)){
        if(locked){say('Diese Datei ist noch in der Warteschlange.');return;}
        setState(()=>locked=true);
        final single=Sync(shelf!,NetworkSources(shelf!.scope),prefs,tick);
        try{await single.transfer(row);row=await shelf!.lookup(row['url'] as String);}
        finally{single.sources.close();if(mounted)setState(()=>locked=false);}
      }
      if(!mounted)return;
      if((row['name'] as String).toLowerCase().endsWith('.pdf')){
        await Navigator.push(context,MaterialPageRoute(builder:(_)=>Reader(row['hash'] as String,row['name'] as String)));
      }else{
        await shelf!.relink(row);
        final updated=await shelf!.lookup(row['url'] as String);
        await android.invokeMethod<void>('openLocal',{'relative':updated['local']});
      }
      await shelf!.db.update('docs',{'badge':null},where:'url=?',whereArgs:[row['url']]);
      await refresh();
    }catch(e){say(e is SpaceLimit?'Speicherlimit erreicht.':e is LoginNeeded?'Bitte bei Stud.IP anmelden.':'Datei konnte nicht geöffnet werden. Prüfe Verbindung oder Dateibetrachter.');}
  }
  Future<void> remove(DocumentRow row)async{
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Lokale Kopie entfernen?'),content:Text('${row['name']} bleibt beim nächsten Sync ausgeschlossen.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Abbrechen')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Entfernen'))]));
    if(yes==true&&!locked){setState(()=>locked=true);try{await shelf!.exclude(row);await refresh();}finally{if(mounted)setState(()=>locked=false);}}
  }
  Future<void> versions(DocumentRow row)async{
    final versions=await shelf!.history(row['url'] as String);
    if(!mounted)return;
    final h=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('Gespeicherte Fassungen'),children:[
      for(final v in versions)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,v['hash']),child:Text(DateTime.fromMillisecondsSinceEpoch(v['saved'] as int).toString().split('.').first))]));
    if(h!=null&&mounted)await Navigator.push(context,MaterialPageRoute(builder:(_)=>Reader(h,row['name'] as String)));
  }
  Future<void> legacy(String method)async{
    try{
      final selected=await android.invokeMethod<dynamic>(method);
      if(selected==true&&mounted)await Navigator.push(context,MaterialPageRoute(builder:(_)=>const Reader(null,'Eigenes PDF')));
      if(method=='campus' && shelf!.scope!='public' && await android.invokeMethod<String>('scope')!=shelf!.scope){
        await shelf!.activate('public');await restore();stats=null;say('Profil geschlossen.');
      }
    }on PlatformException{say('Aktion auf diesem Gerät nicht verfügbar.');}
  }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);running?.cancel();super.dispose();}
  @override Widget build(BuildContext context){
    final p=stats,enabled=shelf!=null&&!locked;
    final controls=ListView(padding:const EdgeInsets.all(20),children:[
      Text('TU Braunschweig',style:Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height:12),FilledButton.icon(onPressed:enabled?courses:null,icon:const Icon(Icons.school),label:const Text('Anmelden und Kurse wählen')),
      OutlinedButton.icon(onPressed:enabled?sync:null,icon:const Icon(Icons.sync),label:const Text('Jetzt synchronisieren')),
      if(running!=null)TextButton(onPressed:running!.cancel,child:const Text('Abbrechen')),
      ListTile(title:Text(prefs.full?'Vollständiger Download':'Download bei Bedarf'),subtitle:Text('${formatSize(used)} belegt · ${prefs.quota==0?'unbegrenzt':formatSize(prefs.quota)} Limit'),
        trailing:IconButton(tooltip:'Einstellungen',onPressed:enabled?()async{if(await settingsDialog()&&mounted)await sync();}:null,icon:const Icon(Icons.tune))),
      if(status.isNotEmpty)Text(status),
      if(p!=null)...[
        if(running!=null)LinearProgressIndicator(value:p.listing||p.found==0?null:p.done/p.found),
        Text([p.course,p.folder,p.name].where((s)=>s.isNotEmpty).join(' / ')),
        Text('${p.found} gefunden · ${p.summary}'),
        Text('${formatSize(p.bytes)} übertragen · ${formatSize(p.known)} bekannte Gesamtgröße${p.unknown>0?' (+ ${p.unknown} unbekannt)':''}${p.listing||p.found==0?'':' · ${(100*p.done/p.found).round()} %'}'),
        if(p.errors.isNotEmpty)ExpansionTile(title:Text('Fehlgeschlagen (${p.errors.length})'),children:[for(final err in p.errors)ListTile(title:Text(err))])
      ],
      if(last.isNotEmpty)Text('Letzter erfolgreicher Abgleich: ${last.split('.').first.replaceFirst('T',' ')}'),
      const Divider(),TextButton(onPressed:enabled?()=>legacy('pick'):null,child:const Text('PDF vom Gerät öffnen')),
      TextButton(onPressed:enabled?()=>legacy('campus'):null,child:const Text('Stud.IP-Webansicht und Abmeldung')),
      TextButton(onPressed:enabled?()=>legacy('studip'):null,child:const Text('Systembrowser'))
    ]);
    final explorer=Explorer(rows,open,versions,remove,locked,key:ValueKey(shelf?.scope));
    final wide=MediaQuery.sizeOf(context).width>=800;
    return Scaffold(appBar:AppBar(title:const Text('Stud.IP Sync Mobile')),body:SafeArea(child:wide?
      Row(children:[SizedBox(width:330,child:controls),const VerticalDivider(width:1),Expanded(child:explorer)]):IndexedStack(index:tab,children:[controls,explorer])),
      bottomNavigationBar:wide?null:NavigationBar(selectedIndex:tab,onDestinationSelected:(i)=>setState(()=>tab=i),destinations:const [
        NavigationDestination(icon:Icon(Icons.sync),label:'Synchronisation'),NavigationDestination(icon:Icon(Icons.folder),label:'Unterlagen')]));
  }
}

class Settings extends StatefulWidget {
  final Preferences prefs;final Shelf shelf;
  const Settings(this.prefs,this.shelf,{super.key});
  @override State<Settings> createState()=>_SettingsState();
}
class _SettingsState extends State<Settings>{
  Preferences get p=>widget.prefs;
  final restoreKeys=<String>{};
  late final excluded=widget.shelf.db.query('docs',where:'owner=? AND excluded=1',whereArgs:[widget.shelf.scope]);
  Set<String> parse(String value)=>value.toLowerCase().split(',').map((s)=>s.trim()).where((s)=>s.isNotEmpty).toSet();
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Synchronisation einrichten')),
    body:ListView(padding:const EdgeInsets.all(16),children:[
      for(final term in p.courses.map((c)=>c.term).toSet())...[
        CheckboxListTile(title:Text(term),value:p.terms.contains(term),onChanged:(v)=>setState((){if(v==true){p.terms.add(term);}else{p.terms.remove(term);}})),
        if(p.terms.contains(term))for(final c in p.courses.where((c)=>c.term==term))
          CheckboxListTile(title:Text(c.name),value:!p.off.contains(c.id),onChanged:(v)=>setState((){if(v==true){p.off.remove(c.id);}else{p.off.add(c.id);}}))
      ],
      SwitchListTile(title:const Text('Alle relevanten Dateien automatisch herunterladen'),value:p.full,onChanged:(v)=>setState(()=>p.full=v)),
      SwitchListTile(title:const Text('Nur über WLAN'),value:p.wifi,onChanged:(v)=>setState(()=>p.wifi=v)),
      SwitchListTile(title:const Text('Videos ausschließen'),value:p.videos,onChanged:(v)=>setState(()=>p.videos=v)),
      SwitchListTile(title:const Text('LA-Dozentenseite einbeziehen'),value:p.external,onChanged:(v)=>setState(()=>p.external=v)),
      if(p.external&&p.courses.isNotEmpty)DropdownButtonFormField<String>(initialValue:p.externalCourse??'',isExpanded:true,decoration:const InputDecoration(labelText:'LA-Webseite zuordnen'),items:[
        const DropdownMenuItem(value:'',child:Text('Eigener LA-Kursordner')),for(final c in p.courses)DropdownMenuItem(value:c.id,child:Text('${c.term} · ${c.name}',overflow:TextOverflow.ellipsis))],
        onChanged:(v)=>setState(()=>p.externalCourse=v==''?null:v)),
      TextFormField(initialValue:p.folders.join(', '),decoration:const InputDecoration(labelText:'Ausgeschlossene Ordner (z. B. Literatur, Videos)'),onChanged:(v)=>p.folders=parse(v)),
      TextFormField(initialValue:p.types.join(', '),decoration:const InputDecoration(labelText:'Ausgeschlossene Endungen (z. B. zip, mp4)'),onChanged:(v)=>p.types=parse(v.replaceAll('.',''))),
      TextFormField(initialValue:p.maxBytes==0?'':(p.maxBytes~/1000000).toString(),keyboardType:TextInputType.number,
        decoration:const InputDecoration(labelText:'Maximale Dateigröße in MB (leer = unbegrenzt)'),onChanged:(v){final n=int.tryParse(v);p.maxBytes=n!=null&&n>0?n*1000000:0;}),
      DropdownButtonFormField<int>(initialValue:p.quota,decoration:const InputDecoration(labelText:'Speicherlimit'),items:[
        for(final mb in [500,1000,2000,5000,10000,20000,0])DropdownMenuItem(value:mb*1000000,child:Text(mb==0?'Unbegrenzt':'$mb MB'))],onChanged:(v)=>setState(()=>p.quota=v!)),
      FutureBuilder<List<DocumentRow>>(future:excluded,builder:(_,snapshot)=>Column(children:[
        for(final r in snapshot.data??<DocumentRow>[])CheckboxListTile(value:restoreKeys.contains(r['url']),title:Text('Wieder aufnehmen: ${r['name']}'),
          onChanged:(v)=>setState((){if(v==true){restoreKeys.add(r['url'] as String);}else{restoreKeys.remove(r['url']);}}))])),
      const SizedBox(height:16),FilledButton(onPressed:()async{
        for(final key in restoreKeys){await widget.shelf.db.update('docs',{'excluded':0},where:'url=? AND owner=?',whereArgs:[key,widget.shelf.scope]);}
        if(context.mounted)Navigator.pop(context,true);
      },child:const Text('Auswahl speichern und synchronisieren'))
    ]));
}
