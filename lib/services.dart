import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class BuildException implements Exception {
  final String message;
  BuildException(this.message);
  @override
  String toString() => message;
}

class SrcFile {
  final String path;
  final List<int> bytes;
  SrcFile(this.path, this.bytes);
}

/// يقرأ ملف ZIP ويعيد الملفات بعد إزالة المجلد الجذر الوحيد وتجاهل .git و build
List<SrcFile> readZip(List<int> data) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(data);
  } catch (_) {
    throw BuildException('ملف ZIP تالف أو غير صالح');
  }
  var files = archive.files.where((f) => f.isFile).toList();
  final names = files.map((f) => f.name.replaceAll('\\', '/')).toList();
  String prefix = '';
  if (names.isNotEmpty) {
    final first = names.first.split('/');
    if (first.length > 1 && names.every((n) => n.startsWith('${first.first}/'))) {
      prefix = '${first.first}/';
    }
  }
  final out = <SrcFile>[];
  for (var i = 0; i < files.length; i++) {
    var p = names[i].substring(prefix.length);
    if (p.isEmpty ||
        p.startsWith('.git/') ||
        p.startsWith('build/') ||
        p.startsWith('.dart_tool/') ||
        p.contains('__MACOSX/') ||
        p.endsWith('.DS_Store')) {
      continue;
    }
    out.add(SrcFile(p, files[i].content as List<int>));
  }
  if (out.isEmpty) throw BuildException('ملف ZIP فارغ');
  return out;
}

enum ProjectType { flutter, gradle, unknown }

ProjectType detectType(List<SrcFile> files) {
  final paths = files.map((f) => f.path).toSet();
  if (paths.contains('pubspec.yaml')) return ProjectType.flutter;
  if (paths.any((p) =>
      p == 'build.gradle' ||
      p == 'build.gradle.kts' ||
      p == 'settings.gradle' ||
      p == 'settings.gradle.kts')) {
    return ProjectType.gradle;
  }
  return ProjectType.unknown;
}

class RunResult {
  final String conclusion;
  final String htmlUrl;
  final String failedStep;
  RunResult(this.conclusion, this.htmlUrl, this.failedStep);
}

class GitHub {
  final String token;
  GitHub(this.token);
  static const _base = 'https://api.github.com';

  Map<String, String> get _h => {
        'Authorization': 'Bearer $token',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json',
      };

  Future<http.Response> _send(Future<http.Response> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 60));
    } on SocketException {
      throw BuildException('لا يوجد اتصال بالإنترنت');
    } on TimeoutException {
      throw BuildException('انتهت مهلة الاتصال، حاول مرة أخرى');
    } on http.ClientException {
      throw BuildException('تعذر الاتصال بـ GitHub');
    }
  }

  Future<dynamic> _get(String path) async {
    final r = await _send(() => http.get(Uri.parse('$_base$path'), headers: _h));
    return _decode(r);
  }

  Future<dynamic> _post(String path, Map body) async {
    final r = await _send(
        () => http.post(Uri.parse('$_base$path'), headers: _h, body: jsonEncode(body)));
    return _decode(r);
  }

  dynamic _decode(http.Response r) {
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return r.body.isEmpty ? {} : jsonDecode(utf8.decode(r.bodyBytes));
    }
    String msg = '';
    try {
      msg = (jsonDecode(utf8.decode(r.bodyBytes))['message'] ?? '').toString();
    } catch (_) {}
    if (r.statusCode == 401) throw BuildException('التوكن غير صحيح أو منتهي');
    if (r.statusCode == 403) {
      throw BuildException('صلاحيات التوكن غير كافية (يلزم repo و workflow) أو تجاوزت الحد. $msg');
    }
    if (r.statusCode == 404) throw BuildException('غير موجود: تأكد من صلاحيات التوكن');
    throw BuildException('خطأ ${r.statusCode}: $msg');
  }

  Future<String> login() async => (await _get('/user'))['login'] as String;

  Future<Map<String, dynamic>> user() async =>
      Map<String, dynamic>.from(await _get('/user'));

  Future<List<Map<String, dynamic>>> listRepos() async {
    final out = <Map<String, dynamic>>[];
    for (var page = 1; page <= 5; page++) {
      final res = await _get(
          '/user/repos?sort=updated&per_page=100&affiliation=owner&page=$page') as List;
      out.addAll(res.map((e) => Map<String, dynamic>.from(e)));
      if (res.length < 100) break;
    }
    return out;
  }

  Future<Map<String, dynamic>> updateRepo(String owner, String repo, Map body) async {
    final r = await _send(() => http.patch(Uri.parse('$_base/repos/$owner/$repo'),
        headers: _h, body: jsonEncode(body)));
    return Map<String, dynamic>.from(_decode(r));
  }

  Future<void> deleteRepo(String owner, String repo) async {
    final r = await _send(
        () => http.delete(Uri.parse('$_base/repos/$owner/$repo'), headers: _h));
    _decode(r);
  }

  Future<String?> latestSuccessSha(String owner, String repo) async {
    final res = await _get('/repos/$owner/$repo/actions/runs?status=success&per_page=1');
    final runs = res['workflow_runs'] as List;
    return runs.isEmpty ? null : runs.first['head_sha'] as String;
  }

  Future<Map<String, dynamic>?> latestRun(String owner, String repo, {String? sha}) async {
    final q = sha != null ? '?head_sha=$sha&per_page=1' : '?per_page=1';
    final res = await _get('/repos/$owner/$repo/actions/runs$q');
    final runs = res['workflow_runs'] as List;
    return runs.isEmpty ? null : Map<String, dynamic>.from(runs.first);
  }

  Future<List<Map<String, dynamic>>> runSteps(String owner, String repo, int runId) async {
    final res = await _get('/repos/$owner/$repo/actions/runs/$runId/jobs');
    final out = <Map<String, dynamic>>[];
    for (final j in res['jobs']) {
      for (final s in j['steps']) {
        out.add(Map<String, dynamic>.from(s));
      }
    }
    return out;
  }

  Future<void> cancelRun(String owner, String repo, int id) async =>
      _post('/repos/$owner/$repo/actions/runs/$id/cancel', {});

  Future<void> rerun(String owner, String repo, int id) async =>
      _post('/repos/$owner/$repo/actions/runs/$id/rerun', {});

  Future<void> deleteRun(String owner, String repo, int id) async {
    final r = await _send(() => http.delete(
        Uri.parse('$_base/repos/$owner/$repo/actions/runs/$id'),
        headers: _h));
    _decode(r);
  }

  Future<void> dispatch(String owner, String repo) async {
    final info = await _get('/repos/$owner/$repo');
    final wfs = await _get('/repos/$owner/$repo/actions/workflows');
    final list = (wfs['workflows'] as List).where((w) => w['state'] == 'active').toList();
    if (list.isEmpty) throw BuildException('لا يوجد ملف بناء (workflow) في المشروع');
    try {
      await _post('/repos/$owner/$repo/actions/workflows/${list.first['id']}/dispatches',
          {'ref': info['default_branch']});
    } on BuildException catch (e) {
      if (e.message.contains('422')) {
        throw BuildException(
            'ملف البناء لا يدعم التشغيل اليدوي. استخدم «إعادة التشغيل» أو ارفع السورس من جديد');
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> contents(String owner, String repo, String path) async {
    final p = path.isEmpty ? '' : '/${path.split('/').map(Uri.encodeComponent).join('/')}';
    final res = await _get('/repos/$owner/$repo/contents$p');
    final list = (res as List).map((e) => Map<String, dynamic>.from(e)).toList();
    list.sort((a, b) {
      final ad = a['type'] == 'dir' ? 0 : 1, bd = b['type'] == 'dir' ? 0 : 1;
      return ad != bd ? ad.compareTo(bd) : (a['name'] as String).compareTo(b['name']);
    });
    return list;
  }

  String safeName(String n) {
    final s = n.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return s.isEmpty ? 'project' : s;
  }

  Future<String> _ensureRepo(String owner, String repo, bool private) async {
    final r = await _send(
        () => http.get(Uri.parse('$_base/repos/$owner/$repo'), headers: _h));
    if (r.statusCode == 200) {
      final j = jsonDecode(r.body);
      if (j['private'] != private) {
        await updateRepo(owner, repo, {'private': private});
      }
      return j['default_branch'] as String;
    }
    if (r.statusCode != 404) _decode(r);
    await _post('/user/repos', {
      'name': repo,
      'private': private,
      'auto_init': true,
      'description': 'Built with البناء',
    });
    await Future.delayed(const Duration(seconds: 3));
    return (await _get('/repos/$owner/$repo'))['default_branch'] as String;
  }

  /// يرفع الملفات كـ commit واحد ويعيد sha
  Future<String> push({
    required String owner,
    required String repo,
    required List<SrcFile> files,
    required bool private,
    required void Function(double, String) onProgress,
  }) async {
    onProgress(0.02, 'تجهيز المستودع...');
    final branch = await _ensureRepo(owner, repo, private);

    String? parent;
    final ref = await _send(() => http.get(
        Uri.parse('$_base/repos/$owner/$repo/git/ref/heads/$branch'),
        headers: _h));
    if (ref.statusCode == 200) parent = jsonDecode(ref.body)['object']['sha'];

    final tree = <Map<String, dynamic>>[];
    var done = 0;
    final queue = List<SrcFile>.from(files);

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final f = queue.removeLast();
        final blob = await _post('/repos/$owner/$repo/git/blobs',
            {'content': base64Encode(f.bytes), 'encoding': 'base64'});
        tree.add({'path': f.path, 'mode': '100644', 'type': 'blob', 'sha': blob['sha']});
        done++;
        onProgress(0.05 + 0.8 * done / files.length, 'رفع الملفات $done / ${files.length}');
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));

    onProgress(0.9, 'إنشاء الـ commit...');
    final t = await _post('/repos/$owner/$repo/git/trees', {'tree': tree});
    final c = await _post('/repos/$owner/$repo/git/commits', {
      'message': 'Upload source via البناء',
      'tree': t['sha'],
      'parents': parent == null ? [] : [parent],
    });
    if (parent == null) {
      await _post('/repos/$owner/$repo/git/refs',
          {'ref': 'refs/heads/$branch', 'sha': c['sha']});
    } else {
      final r = await _send(() => http.patch(
          Uri.parse('$_base/repos/$owner/$repo/git/refs/heads/$branch'),
          headers: _h,
          body: jsonEncode({'sha': c['sha'], 'force': true})));
      _decode(r);
    }
    onProgress(1, 'تم الرفع');
    return c['sha'] as String;
  }

  /// ينتظر اكتمال تشغيل الـ workflow
  Future<RunResult> waitRun({
    required String owner,
    required String repo,
    required String sha,
    required void Function(String) onStatus,
    required bool Function() cancelled,
  }) async {
    int? runId;
    for (var i = 0; i < 40 && runId == null; i++) {
      if (cancelled()) throw BuildException('تم الإلغاء');
      onStatus('بانتظار بدء البناء...');
      final res = await _get('/repos/$owner/$repo/actions/runs?head_sha=$sha');
      final runs = res['workflow_runs'] as List;
      if (runs.isNotEmpty) {
        runId = runs.first['id'] as int;
      } else {
        await Future.delayed(const Duration(seconds: 5));
      }
    }
    if (runId == null) {
      throw BuildException(
          'لم يبدأ البناء. تأكد من تفعيل Actions في المستودع وأن التوكن يملك صلاحية workflow');
    }
    while (true) {
      if (cancelled()) throw BuildException('تم الإلغاء');
      final run = await _get('/repos/$owner/$repo/actions/runs/$runId');
      final status = run['status'];
      if (status == 'completed') {
        String failed = '';
        if (run['conclusion'] != 'success') {
          try {
            final jobs = await _get('/repos/$owner/$repo/actions/runs/$runId/jobs');
            for (final j in jobs['jobs']) {
              for (final s in j['steps']) {
                if (s['conclusion'] == 'failure' && failed.isEmpty) failed = s['name'];
              }
            }
          } catch (_) {}
        }
        return RunResult(run['conclusion'] ?? 'unknown', run['html_url'] ?? '', failed);
      }
      onStatus(status == 'queued' ? 'في الطابور...' : 'جاري البناء...');
      await Future.delayed(const Duration(seconds: 8));
    }
  }

  Future<List<int>> _fetch(String url,
      {void Function(int got, int total)? onProgress, int expected = 0}) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers.addAll(_h)
        ..followRedirects = false;
      var resp = await client.send(req).timeout(const Duration(seconds: 60));
      if (resp.statusCode >= 300 && resp.statusCode < 400) {
        final loc = resp.headers['location']!;
        resp = await client.send(http.Request('GET', Uri.parse(loc)));
      }
      if (resp.statusCode != 200) throw BuildException('فشل التحميل (${resp.statusCode})');
      final total = (resp.contentLength ?? 0) > 0 ? resp.contentLength! : expected;
      final buf = BytesBuilder(copy: false);
      var got = 0;
      await for (final c in resp.stream) {
        buf.add(c);
        got += c.length;
        onProgress?.call(got, total);
      }
      return buf.takeBytes();
    } on SocketException {
      throw BuildException('لا يوجد اتصال بالإنترنت');
    } on http.ClientException {
      throw BuildException('انقطع الاتصال أثناء التحميل');
    } finally {
      client.close();
    }
  }

  /// يحمّل الـ APK من artifacts ويعيد مساره
  Future<String> downloadApk({
    required String owner,
    required String repo,
    required String sha,
    required String projectName,
    void Function(int got, int total)? onProgress,
  }) async {
    final res = await _get('/repos/$owner/$repo/actions/artifacts?per_page=20');
    final arts = (res['artifacts'] as List)
        .where((a) => a['workflow_run']?['head_sha'] == sha && a['expired'] == false)
        .toList();
    if (arts.isEmpty) throw BuildException('اكتمل البناء لكن لم يتم العثور على ملف APK');
    final bytes = await _fetch(arts.first['archive_download_url'] as String,
        onProgress: onProgress, expected: (arts.first['size_in_bytes'] ?? 0) as int);
    final zip = ZipDecoder().decodeBytes(bytes);
    final apk = zip.files.firstWhere((f) => f.isFile && f.name.endsWith('.apk'),
        orElse: () => throw BuildException('لا يوجد APK داخل الملف الناتج'));
    final dir = (await getExternalStorageDirectory()) ?? await getApplicationDocumentsDirectory();
    final out = File('${dir.path}/${safeName(projectName)}.apk');
    await out.writeAsBytes(apk.content as List<int>);
    return out.path;
  }

  /// آخر أسطر سجل الخطوة الفاشلة
  Future<String> failedLog(String owner, String repo, int runId, String failedStep) async {
    final bytes = await _fetch('$_base/repos/$owner/$repo/actions/runs/$runId/logs');
    final zip = ZipDecoder().decodeBytes(bytes);
    final files = zip.files.where((f) => f.isFile).toList();
    ArchiveFile? pick;
    if (failedStep.isNotEmpty) {
      for (final f in files) {
        if (f.name.contains('/') && f.name.contains(failedStep)) pick = f;
      }
    }
    pick ??= files.firstWhere((f) => !f.name.contains('/'), orElse: () => files.first);
    final text = utf8.decode(pick.content as List<int>, allowMalformed: true);
    var lines = text
        .split('\n')
        .map((l) => l.replaceFirst(RegExp(r'^\d{4}-\d\d-\d\dT[\d:.]+Z\s?'), ''))
        .toList();
    if (lines.length > 150) lines = lines.sublist(lines.length - 150);
    return lines.join('\n');
  }
}

Future<List<SrcFile>> withWorkflow(List<SrcFile> files) async {
  final has = files.any((f) => f.path.startsWith('.github/workflows/'));
  if (has) return files;
  final type = detectType(files);
  if (type == ProjectType.unknown) {
    throw BuildException(
        'لم أتعرف على نوع المشروع. يجب أن يحتوي على pubspec.yaml (Flutter) أو ملفات Gradle (أندرويد)');
  }
  final asset = type == ProjectType.flutter ? 'assets/flutter_build.yml' : 'assets/gradle_build.yml';
  final yml = await rootBundle.loadString(asset);
  return [...files, SrcFile('.github/workflows/build.yml', utf8.encode(yml))];
}
