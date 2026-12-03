import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'source.dart';

const android = MethodChannel('de.studipsync.mobile/documents');
const limit = 5000 * 1000 * 1000;
const reserve = 32 * 1024 * 1024;
const maximum = 64 * 1024 * 1024;
typedef DocumentRow = Map<String, Object?>;

class Shelf {
  final Database db;
  final Directory home;
  Shelf(this.db, this.home);

  static Future<Shelf> open() async {
    final home = await getApplicationSupportDirectory();
    final db = await openDatabase('${home.path}/catalog.db', version: 1,
      onCreate: (db, _) async {
        await db.execute('CREATE TABLE docs(url TEXT PRIMARY KEY, name TEXT NOT NULL, folder TEXT NOT NULL, active INTEGER DEFAULT 1, hash TEXT, etag TEXT, modified TEXT)');
        await db.execute('CREATE TABLE versions(url TEXT NOT NULL, hash TEXT NOT NULL, saved INTEGER NOT NULL, PRIMARY KEY(url,hash))');
        await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
      });
    final result = Shelf(db,home);
    // An interrupted download is never published in the catalog.
    for (final entity in home.listSync().whereType<File>()) {
      if (entity.path.endsWith('.part')) await entity.delete();
    }
    return result;
  }

  Future<void> index(List<Entry> entries) => db.transaction((tx) async {
    await tx.update('docs', {'active':0});
    for (final e in entries) {
      final values = {'url':e.url.toString(),'name':e.name,'folder':e.folder,'active':1};
      await tx.insert('docs', values, conflictAlgorithm: ConflictAlgorithm.ignore);
      await tx.update('docs', values, where:'url=?', whereArgs:[e.url.toString()]);
    }
  });

  Future<List<DocumentRow>> documents() => db.query('docs',where:'active=1 OR hash IS NOT NULL',orderBy:'folder,name');
  Future<List<DocumentRow>> history(String url) => db.query('versions',where:'url=?',whereArgs:[url],orderBy:'saved DESC');
  Future<String?> setting(String key) async =>
    (await db.query('settings',where:'key=?',whereArgs:[key])).firstOrNull?['value'] as String?;
  Future<void> set(String key,String value) async {
    await db.insert('settings', {'key':key,'value':value},conflictAlgorithm:ConflictAlgorithm.replace);
  }
  File blob(String hash) {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) throw const FormatException('Dateiverweis ungültig.');
    return File('${home.path}/$hash.pdf');
  }
  Future<int> usage() async {
    var total=0;
    await for (final f in home.list()) {
      if (f is File && f.path.endsWith('.pdf')) total+=await f.length();
    }
    return total;
  }

  Future<void> download(DocumentRow row,CourseClient network, {required int quota}) async {
    final current = row['hash'] as String?;
    final cached = current != null && await blob(current).exists();
    final response = await network.get(Uri.parse(row['url'] as String),
      etag: cached ? row['etag'] as String? : null,
      modified: cached ? row['modified'] as String? : null);
    if (response.statusCode == 304 && cached) { await response.drain<void>(); return; }
    if (response.statusCode != 200) throw const HttpException('Unerwartete Antwort.');
    final free = await android.invokeMethod<int>('freeBytes');
    final cap = [maximum, if (quota>0) quota-await usage(), if (free!=null) free-reserve]
      .reduce((a,b)=>a<b?a:b);
    await store(row, response.timeout(const Duration(seconds: 20)), cap, response.contentLength,
      response.headers.value('etag'),response.headers.value('last-modified'));
  }

  Future<void> store(DocumentRow row,Stream<List<int>> stream,int cap,int expected,String? etag,String? modified) async {
    if (cap<=0 || expected>cap) throw const FileSystemException('Speicher- oder Dateigrößenlimit erreicht.');
    final tmp=File('${home.path}/incoming.part');
    final output=await tmp.open(mode:FileMode.write);
    var size=0;
    try {
      try {
        await for (final data in stream) {
          size+=data.length;
          if(size>cap) throw const FileSystemException('Speicher- oder Dateigrößenlimit erreicht.');
          await output.writeFrom(data);
        }
        await output.flush();
      } finally { await output.close(); }
      if (size<5 || (expected>=0 && expected!=size)) throw const FormatException('Download unvollständig.');
      final handle=await tmp.open();
      try {
        if (ascii.decode(await handle.read(5),allowInvalid:true)!='%PDF-') {
          throw const FormatException('Die Quelle hat keine PDF-Datei geliefert.');
        }
      } finally { await handle.close(); }
      final hash=(await sha256.bind(tmp.openRead()).first).toString();
      final target=blob(hash);
      if (!await target.exists()) await tmp.rename(target.path);
      await db.transaction((tx) async {
        await tx.insert('versions',{'url':row['url'],'hash':hash,'saved':DateTime.now().millisecondsSinceEpoch},
          conflictAlgorithm:ConflictAlgorithm.ignore);
        await tx.update('docs',{'hash':hash,'etag':etag,'modified':modified},
          where:'url=?',whereArgs:[row['url']]);
      });
    } finally { if (await tmp.exists()) await tmp.delete(); }
  }
}
