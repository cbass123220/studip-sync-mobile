// Generate the standard Android runner using the installed Flutter SDK.
import 'dart:io';

Future<void> main() async {
  if (!File('pubspec.yaml').readAsStringSync().contains('name: studip_sync_mobile')) {
    throw StateError('Im Projektverzeichnis ausführen.');
  }
  final temp = Directory.systemTemp.createTempSync('studip_runner_');
  try {
    final path = '${temp.path}/studip_sync_mobile';
    final run = await Process.run('flutter', [
      'create', '--no-pub', '--platforms=android', '--org', 'de.studipsync',
      '--project-name', 'studip_sync_mobile', path
    ], runInShell: Platform.isWindows);
    if (run.exitCode != 0) throw StateError('${run.stderr}');
    final origin = Directory('$path/android');
    for (final entity in origin.listSync(recursive: true)) {
      if (entity is! File) continue;
      final target = File('android/${entity.path.substring(origin.path.length + 1)}');
      target.parent.createSync(recursive: true);
      entity.copySync(target.path);
    }
    const root = 'android/app/src/main';
    final manifest = File('$root/AndroidManifest.xml');
    var xml = manifest.readAsStringSync();
    xml = xml.replaceFirst('<application', '''<uses-permission android:name="android.permission.INTERNET"/>
    <application android:allowBackup="false" android:usesCleartextTraffic="false"''')
      .replaceFirst('<activity', '<activity android:name=".CampusActivity" android:exported="false" /><activity')
      .replaceFirst('android:label="studip_sync_mobile"', 'android:label="Stud.IP Sync Mobile"');
    manifest.writeAsStringSync(xml);
    for (final activity in ['MainActivity','CampusActivity']) {
      File('platform/android/$activity.kt').copySync('$root/kotlin/de/studipsync/studip_sync_mobile/$activity.kt');
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}
