import 'package:flutter_test/flutter_test.dart';
import 'package:studip_sync_mobile/source.dart';
void main(){
 test('Only linked course PDFs create entries, including nested online files',(){
   final docs=parseIndex('<a href="empty/">Leer</a><a href="Woche/A.pdf">A</a><a href="Woche/A.pdf#p">A</a><a href="../privat.pdf">X</a><a href="Woche/video.mp4">V</a>');
   expect(docs.map((e)=>e.name),['A.pdf']);
   expect(docs.single.folder,'Woche');
 });
 test('Keep each request within the exact HTTPS course scope',(){
   for(final outside in ['https://example.org/a.pdf','http://www.iaa.tu-bs.de/a.pdf','../a.pdf','%252e%252e/a.pdf','a%2fb.pdf','a%5cb.pdf']){
     expect(inCourse(coursePage.resolve(outside)),false,reason:outside);
   }
 });
 test('Empty and filtered folders have no rows',(){expect(parseIndex('<a href="Literatur/">Leer</a><a href="v.zip">ZIP</a>'),isEmpty);});
}
