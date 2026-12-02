import 'package:flutter_test/flutter_test.dart';
import 'package:my_fin_tracker/data/cloud_config.dart';
import 'package:my_fin_tracker/data/s3_storage.dart';

void main() {
  group('Session pooler URI', () {
    test('reads the parts, with a password full of symbols', () {
      final d = DbConnection.parse(
        'postgresql://postgres.abcdefgh:p@ss/w#rd?x@aws-0-ap-south-1.pooler.supabase.com:5432/postgres',
      );
      expect(d.user, 'postgres.abcdefgh');
      expect(d.password, 'p@ss/w#rd?x');
      expect(d.host, 'aws-0-ap-south-1.pooler.supabase.com');
      expect(d.port, 5432);
      expect(d.database, 'postgres');
    });

    test('plain words for the usual mistakes', () {
      expect(
        () => DbConnection.parse('postgresql://postgres:[YOUR-PASSWORD]@x.pooler.supabase.com/p'),
        throwsA(isA<FormatException>().having((e) => e.message, 'm', contains('YOUR-PASSWORD'))),
      );
      expect(
        () => DbConnection.parse('postgresql://postgres:secret@db.abc.supabase.co:5432/postgres'),
        throwsA(isA<FormatException>().having((e) => e.message, 'm', contains('Session pooler'))),
      );
      expect(() => DbConnection.parse('hello'), throwsFormatException);
      expect(
        DbConnection.parse('postgresql://u:[secret]@h.example:6543/db').password,
        'secret',
        reason: 'brackets pasted around the password',
      );
    });

    test('storage endpoint and region guessed from it', () {
      expect(
        CloudConfig.guessStorage(
          'postgresql://postgres.abcdefgh:pw@aws-0-ap-south-1.pooler.supabase.com:5432/postgres',
        ),
        ('https://abcdefgh.storage.supabase.co/storage/v1/s3', 'ap-south-1'),
      );
      expect(CloudConfig.guessStorage('nonsense'), ('', ''));
    });
  });

  group('AWS Signature V4 (examples from the S3 documentation)', () {
    const signer = SigV4(
      accessKeyId: 'AKIAIOSFODNN7EXAMPLE',
      secretAccessKey: 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY',
      region: 'us-east-1',
    );
    final emptyHash = SigV4.hashHex([]);
    final at = DateTime.utc(2013, 5, 24);

    String signature(Map<String, String> h) =>
        RegExp(r'Signature=([0-9a-f]+)').firstMatch(h['authorization']!)!.group(1)!;

    test('GET object', () {
      final h = signer.sign(
        method: 'GET',
        uri: Uri.parse('https://examplebucket.s3.amazonaws.com/test.txt'),
        payloadHash: emptyHash,
        now: at,
        headers: {'Range': 'bytes=0-9'},
      );
      expect(signature(h), 'f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41');
      expect(
        h['authorization'],
        contains('SignedHeaders=host;range;x-amz-content-sha256;x-amz-date'),
      );
    });

    test('list objects (query string)', () {
      final h = signer.sign(
        method: 'GET',
        uri: Uri.parse('https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J'),
        payloadHash: emptyHash,
        now: at,
      );
      expect(signature(h), '34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7');
    });

    test('encoding keeps only unreserved characters', () {
      expect(SigV4.encode('a b/c~d*'), 'a%20b%2Fc~d%2A');
      expect(SigV4.encode('a b/c', keepSlash: true), 'a%20b/c');
    });
  });
}
