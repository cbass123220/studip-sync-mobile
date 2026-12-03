import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html;
import 'package:studip_sync_mobile/explorer.dart';
import 'package:studip_sync_mobile/campus.dart';
import 'package:studip_sync_mobile/source.dart';

const id='11111111111111111111111111111111';
const a='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',b='bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',c='cccccccccccccccccccccccccccccccc';
String folder(String id,String name)=>'<tr><td><a href="/dispatch.php/course/files/index/$id">$name</a></td><td><a href="/dispatch.php/file/details/$id">Info</a></td></tr>';
String file(String id,String name)=>'<tr data-chdate="123"><td><a href="/dispatch.php/file/details/$id">$name</a></td><td><a href="/dispatch.php/file/download/$id">Download</a></td></tr>';
String table(String rows)=>'<main><table><tbody>$rows</tbody></table></main>';
void main(){
 test('Course selector uses actual semester and filters action links',(){
   final list=courseList('<main><table><caption>WiSe 26</caption><tbody><tr><td><a href="/dispatch.php/course/go?to=$id">Mathe</a></td></tr></tbody></table></main>');
   expect(list.single.id,id);expect(list.single.term,'WiSe 26');
 });
 test('Recursive walk keeps ancestors, rechecks empty children and ignores action URLs',()async{
   const course=Course(id,'WiSe','Physik');bool second=false;
   final entries=<Entry>[],calls=<Uri>[];
   Future<Page> visit(Uri u)async{
     calls.add(u);
     final fid=folderRoute.firstMatch(u.path)?.group(1);
     return Page(u,table(switch(fid){
       a=>folder(b,'Woche')+folder(a,'Zyklus'),
       b=>second?file(c,'Tabelle.xlsx'):'',
       _=>folder(a,'Labor')+folder(c,'Literatur')+file(id,'Skript.pdf'),
     }));
   }
   Future<void> run()=>walkCourse(course,visit,(e)async{entries.add(e);},onProblem:(p)=>fail(p),onFolder:(_){},excludeFolder:(n)=>n=='Literatur');
   await run();expect(entries.map((e)=>e.name),['Skript.pdf']);
   second=true;entries.clear();calls.clear();await run();
   expect(entries.last.parts,['Labor','Woche']);expect(entries.last.name,'Tabelle.xlsx');expect(entries.last.stamp,'123');
   expect(calls,hasLength(3));
 });
 test('File manager separates identically named courses and folders',(){
   final row={'courseId':'1','term':'WS','courseName':'Labor','parts':'["Woche"]','folderIds':'["aa"]'};
   final second={...row,'courseId':'2'},other={...row,'folderIds':'["bb"]'};
   expect(crumbs(row)[2],isNot(crumbs(second)[2]));
   expect(crumbs(row).last,isNot(crumbs(other).last));expect(crumbs(row).last.name,'Woche');
 });
 test('Course list size can be an exact or estimated byte count',(){
   int? size(String cell)=>listedSize(html.parse('<table><tr><td>$cell</td></tr></table>').querySelector('tr')!);
   expect(size('12,5 kB'),12500);expect(size('2 MiB'),2097152);expect(size('33 Bytes'),33);
 });
 test('Redirect and route allow-list excludes foreign hosts and write actions',(){
   expect(permitted(Uri.parse('https://evil.invalid/dispatch.php/file/details/$a')),false);
   expect(permitted(Uri.https(campusHost,'/dispatch.php/file/delete/$a')),false);
   expect(permitted(Uri.https(campusHost,'/dispatch.php/course/files',{'action':'delete'})),false);
 });
}
