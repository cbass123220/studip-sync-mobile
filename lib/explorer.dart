import 'dart:convert';
import 'package:flutter/material.dart';
import 'library.dart';

class Explorer extends StatefulWidget {
  final List<DocumentRow> rows;
  final Future<void> Function(DocumentRow) open,versions,remove;
  final bool busy;
  const Explorer(this.rows,this.open,this.versions,this.remove,this.busy,{super.key});
  @override State<Explorer> createState()=>_ExplorerState();
}
String formatSize(int bytes)=> bytes<1000?'$bytes B':bytes<1000000?'${(bytes/1000).toStringAsFixed(1)} kB':'${(bytes/1000000).toStringAsFixed(1)} MB';
typedef Crumb = ({String name, String id});
List<Crumb> crumbs(DocumentRow row){
  final names=hierarchy(row);
  final ids=(jsonDecode(row['folderIds'] as String? ?? 'null') as List?)??[];
  return [for(var i=0;i<names.length;i++) (name:names[i],id:i==2?row['courseId'].toString():i>=3&&i-3<ids.length?ids[i-3].toString():names[i])];
}
class _ExplorerState extends State<Explorer> {
  List<Crumb> path=[];
  String query='';
  bool matches(List<Crumb> value,List<Crumb> prefix){
    if(value.length<prefix.length)return false;
    for(var i=0;i<prefix.length;i++){if(value[i]!=prefix[i])return false;}
    return true;
  }
  IconData icon(String name)=>switch(name.split('.').last.toLowerCase()){
    'pdf'=>Icons.picture_as_pdf_outlined,'zip'||'gz'||'7z'=>Icons.folder_zip_outlined,
    'png'||'jpg'||'jpeg'=>Icons.image_outlined,'mp4'||'mov'=>Icons.movie_outlined,
    'csv'||'xlsx'=>Icons.table_chart_outlined,_=>Icons.insert_drive_file_outlined
  };
  @override Widget build(BuildContext context){
    final groups=<Crumb,List<DocumentRow>>{},files=<DocumentRow>[];
    for(final r in widget.rows){
      final parts=crumbs(r);
      if(query.isNotEmpty){
        if([...parts.map((p)=>p.name),r['name']].join('/').toLowerCase().contains(query.toLowerCase()))files.add(r);
        continue;
      }
      if(!matches(parts,path))continue;
      if(parts.length==path.length){files.add(r);}else{groups.putIfAbsent(parts[path.length],()=>[]).add(r);}
    }
    final dirs=groups.keys.toList()..sort((a,b)=>a.name.compareTo(b.name));
    return PopScope(canPop:path.isEmpty,onPopInvokedWithResult:(popped,_){
      if(!popped&&path.isNotEmpty)setState(()=>path=path.sublist(0,path.length-1));
    },child:ListView(padding:const EdgeInsets.all(16),children:[
      TextField(onChanged:(s)=>setState(()=>query=s),decoration:const InputDecoration(labelText:'Alle Dateien durchsuchen',prefixIcon:Icon(Icons.search))),
      Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:[
        if(path.isNotEmpty)IconButton(icon:const Icon(Icons.arrow_back),tooltip:'Übergeordneter Ordner',onPressed:()=>setState(()=>path=path.sublist(0,path.length-1))),
        TextButton(onPressed:()=>setState(()=>path=[]),child:const Text('Unterlagen')),
        for(var i=0;i<path.length;i++)TextButton(onPressed:()=>setState(()=>path=path.take(i+1).toList()),child:Text('› ${path[i].name}'))
      ]),
      for(final dir in dirs)ListTile(leading:const Icon(Icons.folder),title:Text(dir.name),
        subtitle:Text('${groups[dir]!.length} Dateien · ${formatSize(groups[dir]!.fold<int>(0,(n,r)=>n+(r['size'] as int? ?? 0)))} (bekannte Größen)'),
        trailing:const Icon(Icons.chevron_right),onTap:()=>setState(()=>path=[...path,dir])),
      for(final r in files)ListTile(leading:Icon(icon(r['name'] as String)),title:Text(r['name'] as String),
        subtitle:Text([if(query.isNotEmpty)hierarchy(r).join(' / '),r['hash']==null?'Online':'Offline verfügbar',if(r['badge']!=null)r['badge'],if(r['active']==0)'Lokal archiviert'].join(' · ')),
        onTap:()=>widget.open(r),trailing:PopupMenuButton<String>(onSelected:(v)=>v=='versions'?widget.versions(r):widget.remove(r),
          itemBuilder:(_)=>[if(r['hash']!=null && (r['name'] as String).toLowerCase().endsWith('.pdf'))const PopupMenuItem(value:'versions',child:Text('PDF-Versionen')),
            PopupMenuItem(value:'remove',enabled:!widget.busy,child:const Text('Lokal ausschließen'))])),
      if(files.isEmpty&&dirs.isEmpty)Padding(padding:const EdgeInsets.only(top:32),child:Text(query.isNotEmpty?'Keine Treffer.':'Keine Studienunterlagen in diesem Ordner.'))
    ]));
  }
}
