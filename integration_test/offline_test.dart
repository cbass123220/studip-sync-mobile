import 'dart:convert';
import 'dart:io';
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

void main(){
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Offline PDFs survive restart, duplicate URLs and source updates',(_)async{
    final entries=parseIndex('<a href="tests/a.pdf">A</a><a href="tests/b.pdf">B</a>');
    final shelf=await Shelf.open();
    await shelf.index(entries);
    final rows=await shelf.documents();
    final v1=fixture('One'); final v2=fixture('Two');
    for(final row in rows){await shelf.store(row,Stream.value(v1),10000,v1.length,null,null);}
    expect(await shelf.usage(),v1.length);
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
