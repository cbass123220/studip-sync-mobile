import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'library.dart';

class Reader extends StatefulWidget {
  final String? hash;
  final String name;
  const Reader(this.hash,this.name,{super.key});
  @override
  State<Reader> createState()=>_ReaderState();
}
class _ReaderState extends State<Reader> {
  int page=0, count=1;
  Uint8List? bytes;
  bool busy=true;
  bool failed=false;
  @override
  void initState() {super.initState(); load(0);}
  Future<void> load(int index) async {
    setState((){busy=true;failed=false;});
    try {
      final data=await android.invokeMapMethod<String,dynamic>('render',{'hash':widget.hash,'page':index});
      if(!mounted)return;
      setState((){bytes=data!['image'] as Uint8List;count=data['count'] as int;page=index;});
    } catch (_) {if(mounted)setState(()=>failed=true);}
    finally {if(mounted)setState(()=>busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(widget.name)),
    body:Center(child:busy?const CircularProgressIndicator():failed?const Text('PDF lässt sich nicht öffnen.'):
      InteractiveViewer(key:ValueKey(page),maxScale:5,child:Image.memory(bytes!))),
    bottomNavigationBar:SafeArea(child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
      IconButton(tooltip:'Vorherige Seite',onPressed:busy||page==0?null:()=>load(page-1),icon:const Icon(Icons.chevron_left)),
      Text('${page+1} / $count'),
      IconButton(tooltip:'Nächste Seite',onPressed:busy||page+1>=count?null:()=>load(page+1),icon:const Icon(Icons.chevron_right))
    ])));
}
