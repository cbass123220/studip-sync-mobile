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
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <application android:allowBackup="false" android:usesCleartextTraffic="false"''')
      .replaceFirst('<activity', '<activity android:name=".CampusActivity" android:exported="false" /><activity')
      .replaceFirst('android:label="studip_sync_mobile"', 'android:label="Stud.IP Sync Mobile"');
    xml=xml.replaceFirst('</application>', '''<provider android:name="androidx.core.content.FileProvider"
      android:authorities="${r'${applicationId}'}.documents" android:exported="false" android:grantUriPermissions="true">
      <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/documents"/></provider>
      <provider android:name=".OfflineDocuments" android:authorities="${r'${applicationId}'}.offline"
        android:permission="android.permission.MANAGE_DOCUMENTS" android:exported="true" android:grantUriPermissions="true">
        <intent-filter><action android:name="android.content.action.DOCUMENTS_PROVIDER"/></intent-filter>
      </provider></application>''');
    final paths=File('$root/res/xml/documents.xml');
    paths.parent.createSync(recursive:true);
    paths.writeAsStringSync('<paths><files-path name="documents" path="Unterlagen/"/></paths>');
    if (Platform.environment['STUDIP_PARALLEL_INSTALL']=='1') {
      final gradle=File('android/app/build.gradle.kts');
      final config=gradle.readAsStringSync();
      if(!config.contains('defaultConfig {'))throw StateError('Android-Konfiguration nicht erkannt.');
      gradle.writeAsStringSync(config.replaceFirst('defaultConfig {','defaultConfig {\n        applicationIdSuffix = ".fullsync"'));
      xml=xml.replaceFirst('android:label="Stud.IP Sync Mobile"','android:label="Stud.IP Sync Mobile 0.2"');
    }
    manifest.writeAsStringSync(xml);
    for (final activity in ['MainActivity','CampusActivity','OfflineDocuments']) {
      File('platform/android/$activity.kt').copySync('$root/kotlin/de/studipsync/studip_sync_mobile/$activity.kt');
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}
