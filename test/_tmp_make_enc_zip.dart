import 'dart:io';
import 'package:archive/archive.dart';

void main() {
  final archive = Archive();
  final data = 'hello categories'.codeUnits;
  archive.addFile(ArchiveFile('categories.json', data.length, data));
  final enc = ZipEncoder(password: 'secret').encode(archive);
  File('/tmp/enc_backup.zip').writeAsBytesSync(enc);
  stdout.writeln('wrote /tmp/enc_backup.zip (${enc.length} bytes)');

  // archive 패키지 자신으로 다시 열기 (in-app 복원과 동일 경로)
  final back = ZipDecoder().decodeBytes(
      File('/tmp/enc_backup.zip').readAsBytesSync(),
      password: 'secret');
  for (final f in back) {
    stdout.writeln('archive-pkg read OK: ${f.name} = ${String.fromCharCodes(f.readBytes()!)}');
  }
}
