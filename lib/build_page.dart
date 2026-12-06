import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'main.dart';
import 'services.dart';

const _stepNames = {
  'Set up job': 'تجهيز البيئة',
  'Run actions/checkout@v4': 'تحميل ملفات المشروع',
  'Run actions/setup-java@v4': 'تثبيت Java',
  'Run subosito/flutter-action@v2': 'تثبيت Flutter',
  'Run gradle/actions/setup-gradle@v4': 'تثبيت Gradle',
  'Generate Android platform': 'تجهيز مشروع أندرويد',
  'Prepare Android': 'تجهيز مشروع أندرويد',
  'Run flutter pub get': 'تحميل المكتبات',
  'Run flutter build apk --release': 'بناء ملف APK',
  'Build': 'بناء المشروع',
  'Run actions/upload-artifact@v4': 'رفع الناتج',
  'Complete job': 'إنهاء المهمة',
};

String trStep(String n) {
  if (_stepNames.containsKey(n)) return _stepNames[n]!;
  if (n.startsWith('Post Run')) return 'تنظيف';
  return n;
}

class BuildPage extends StatefulWidget {
  final String owner;
  final String repo;
  final String? sha;
  final int? fileCount;
  const BuildPage({super.key, required this.owner, required this.repo, this.sha, this.fileCount});
  @override
  State<BuildPage> createState() => _BuildPageState();
}

class _BuildPageState extends State<BuildPage> {
  late final gh = GitHub(settings.token);
  String? sha;
  int? ignoreId;
  DateTime? ignoreSince;
  Map<String, dynamic>? run;
  List<Map<String, dynamic>> steps = [];
  String? error;
  String? apkPath;
  int apkSize = 0;
  bool downloading = false;
  bool loadingLog = false;
  int dlGot = 0;
  int dlTotal = 0;
  DateTime? dlStart;
  DateTime dlLast = DateTime.fromMillisecondsSinceEpoch(0);
  bool acting = false;
  bool logged = false;
  bool _r = false;
  int emptyPolls = 0;
  int tab = 0;
  DateTime now = DateTime.now();
  Timer? poll;
  Timer? tick;

  bool get completed => run?['status'] == 'completed';
  bool get active => run != null && !completed;
  bool get success => completed && run?['conclusion'] == 'success';

  @override
  void initState() {
    super.initState();
    sha = widget.sha;
    refresh();
    poll = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
    tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && (active || run == null)) setState(() => now = DateTime.now());
    });
  }

  @override
  void dispose() {
    poll?.cancel();
    tick?.cancel();
    super.dispose();
  }

  Future<void> refresh({bool force = false}) async {
    if (_r || (completed && !force)) return;
    _r = true;
    try {
      var r = await gh.latestRun(widget.owner, widget.repo, sha: sha);
      if (r != null && ignoreId != null) {
        if (r['id'] == ignoreId && DateTime.now().difference(ignoreSince!).inSeconds < 40) {
          r = null;
        } else if (r['id'] != ignoreId) {
          ignoreId = null;
        }
      }
      var st = <Map<String, dynamic>>[];
      if (r != null) st = await gh.runSteps(widget.owner, widget.repo, r['id'] as int);
      if (!mounted) return;
      setState(() {
        run = r;
        steps = st;
        error = null;
        if (r == null) emptyPolls++;
      });
      if (r != null && r['status'] == 'completed' && !logged) {
        logged = true;
        if (r['conclusion'] != 'success') {
          settings.addHistory({
            'name': widget.repo,
            'ok': false,
            'error': 'فشل البناء',
            'time': DateTime.now().millisecondsSinceEpoch
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      _r = false;
    }
  }

  Future<void> act(Future<void> Function() f) async {
    setState(() { acting = true; error = null; });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
    if (mounted) setState(() => acting = false);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) refresh(force: true);
  }

  Future<void> download() async {
    setState(() { downloading = true; error = null; dlGot = 0; dlTotal = 0; dlStart = DateTime.now(); });
    try {
      final p = await gh.downloadApk(
          onProgress: (g, t) {
            final n = DateTime.now();
            if (n.difference(dlLast).inMilliseconds > 150 || g == t) {
              dlLast = n;
              if (mounted) setState(() { dlGot = g; dlTotal = t; });
            }
          },
          owner: widget.owner,
          repo: widget.repo,
          sha: run!['head_sha'] as String,
          projectName: widget.repo);
      final size = File(p).lengthSync();
      settings.addHistory({
        'name': widget.repo,
        'ok': true,
        'apk': p,
        'time': DateTime.now().millisecondsSinceEpoch
      });
      if (mounted) setState(() { apkPath = p; apkSize = size; });
      await OpenFilex.open(p);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
    if (mounted) setState(() => downloading = false);
  }

  String mb(num b) => (b / 1048576).toStringAsFixed(2);

  Widget dlPanel() {
    final cs = Theme.of(context).colorScheme;
    final el = DateTime.now().difference(dlStart ?? DateTime.now()).inMilliseconds / 1000;
    final speed = el > 0.5 ? dlGot / el : 0.0;
    final left = dlTotal > 0 ? (dlTotal - dlGot).clamp(0, dlTotal) : 0;
    final eta = speed > 0 && dlTotal > 0 ? (left / speed).round() : null;
    final pct = dlTotal > 0 ? (dlGot / dlTotal).clamp(0.0, 1.0) : null;
    final sub = TextStyle(color: cs.onSurfaceVariant, fontSize: 12);
    return Column(children: [
      Row(children: [
        const Text('جارٍ التنزيل...'),
        const Spacer(),
        if (pct != null)
          Text('${(pct * 100).toStringAsFixed(0)}%',
              style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(value: pct?.toDouble(), minHeight: 8)),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('تم تحميل ${mb(dlGot)}${dlTotal > 0 ? ' / ${mb(dlTotal)}' : ''} م.ب', style: sub),
        if (dlTotal > 0) Text('متبقي ${mb(left)} م.ب', style: sub),
      ]),
      const SizedBox(height: 4),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('السرعة ${mb(speed)} م.ب/ث', style: sub),
        if (eta != null) Text('الوقت المتبقي ~ $eta ث', style: sub),
      ]),
    ]);
  }

  Future<void> showLog() async {
    setState(() { loadingLog = true; error = null; });
    try {
      final failed = steps.firstWhere((s) => s['conclusion'] == 'failure', orElse: () => {});
      final t = await gh.failedLog(
          widget.owner, widget.repo, run!['id'] as int, (failed['name'] ?? '') as String);
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('سجل الخطأ'),
          content: SizedBox(
            width: double.maxFinite,
            height: 420,
            child: SingleChildScrollView(
              child: SelectableText(t,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: t));
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('تم النسخ')));
                },
                child: const Text('نسخ')),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
    if (mounted) setState(() => loadingLog = false);
  }

  String duration() {
    if (run == null) return '--:--';
    final start = DateTime.tryParse(run!['run_started_at'] ?? run!['created_at'] ?? '');
    final end = completed ? DateTime.tryParse(run!['updated_at'] ?? '') : now.toUtc();
    if (start == null || end == null) return '--:--';
    final d = end.difference(start);
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget box(Widget child, {Color? border}) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: (border ?? cs.primary).withOpacity(0.2)),
      ),
      child: child,
    );
  }

  Widget stepIcon(Map<String, dynamic> s) {
    final st = s['status'];
    final c = s['conclusion'];
    if (st == 'in_progress') {
      return const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5));
    }
    if (st == 'completed') {
      if (c == 'success') return const Icon(Icons.check_circle, color: Colors.green);
      if (c == 'skipped') return const Icon(Icons.remove_circle_outline, color: Colors.grey);
      return const Icon(Icons.cancel, color: Colors.redAccent);
    }
    return const Icon(Icons.radio_button_unchecked, color: Colors.grey);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final conclusion = run?['conclusion'];
    late String label;
    late Color color;
    late Widget lead;
    if (run == null) {
      label = emptyPolls > 40 ? 'لم يبدأ البناء' : 'بانتظار بدء البناء';
      color = Colors.orange;
      lead = const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3));
    } else if (!completed) {
      label = run!['status'] == 'queued' ? 'في الانتظار' : 'قيد التشغيل';
      color = run!['status'] == 'queued' ? Colors.orange : cs.primary;
      lead = SizedBox(
          width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: color));
    } else if (conclusion == 'success') {
      label = 'نجح';
      color = Colors.green;
      lead = const Icon(Icons.check_circle, color: Colors.green, size: 30);
    } else if (conclusion == 'cancelled') {
      label = 'أُلغي';
      color = Colors.grey;
      lead = const Icon(Icons.stop_circle_outlined, color: Colors.grey, size: 30);
    } else {
      label = 'فشل';
      color = Colors.redAccent;
      lead = const Icon(Icons.cancel, color: Colors.redAccent, size: 30);
    }

    final done = steps.where((s) => s['status'] == 'completed').length;
    final failedStep = steps.firstWhere((s) => s['conclusion'] == 'failure', orElse: () => {});
    final w = (MediaQuery.of(context).size.width - 32 - 32 - 10) / 2;

    Widget btn(String t, IconData i, VoidCallback? f, {Color? c}) => SizedBox(
          width: w,
          child: OutlinedButton.icon(
            onPressed: (acting || f == null) ? null : f,
            icon: AppIcon(i, size: 20, color: f == null ? Colors.grey : (c ?? cs.primary)),
            label: Text(t, style: TextStyle(color: f == null ? null : c)),
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: BorderSide(color: (c ?? cs.primary).withOpacity(0.5))),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text(widget.repo)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 0, label: Text('البناء'), icon: AppIcon(Icons.build_outlined, size: 18)),
            ButtonSegment(value: 1, label: Text('الملفات'), icon: AppIcon(Icons.folder_outlined, size: 18)),
          ],
          selected: {tab},
          onSelectionChanged: (s) => setState(() => tab = s.first),
        ),
        const SizedBox(height: 14),
        if (tab == 1)
          FilesTab(owner: widget.owner, repo: widget.repo)
        else ...[
          if (widget.fileCount != null)
            box(
                Text(
                    'تم رفع ${widget.fileCount} ملف إلى الفرع ${run?['head_branch'] ?? 'main'}',
                    style: const TextStyle(color: Colors.green)),
                border: Colors.green),
          box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              lead,
              const SizedBox(width: 12),
              Text(label,
                  style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text('المدة ${duration()}', style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
            if (run == null) ...[
              const SizedBox(height: 10),
              Text(
                  emptyPolls > 40
                      ? 'لم يظهر أي تشغيل. تأكد من تفعيل Actions في المستودع ثم اضغط «ابدأ بناء».'
                      : 'جارٍ انتظار بدء البناء للتعديلات الأخيرة...',
                  style: TextStyle(color: cs.onSurfaceVariant)),
            ],
            if (active && steps.isNotEmpty) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(value: done / steps.length, minHeight: 6),
              const SizedBox(height: 6),
              Text('$done / ${steps.length} خطوات',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
            ],
            if (success) ...[
              const SizedBox(height: 14),
              if (apkPath == null && downloading)
                dlPanel()
              else if (apkPath == null)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: downloading ? null : download,
                    icon: downloading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const AppIcon(Icons.download, size: 20, color: Colors.white),
                    label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(downloading ? 'جارٍ التنزيل...' : 'تنزيل وتثبيت التطبيق')),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: Colors.green.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    Row(children: [
                      const AppIcon(Icons.android, color: Colors.green, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(apkPath!.split('/').last),
                          Text('APK · ${(apkSize / 1048576).toStringAsFixed(2)} م.ب · جاهز للتثبيت',
                              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                        ]),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => OpenFilex.open(apkPath!),
                          icon: const AppIcon(Icons.install_mobile, size: 20, color: Colors.white),
                          label: const Text('تثبيت'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              Share.shareXFiles([XFile(apkPath!)], text: widget.repo),
                          icon: const AppIcon(Icons.share_outlined, size: 20),
                          label: const Text('مشاركة'),
                        ),
                      ),
                    ]),
                  ]),
                ),
            ],
            if (completed && !success && conclusion != 'cancelled') ...[
              const SizedBox(height: 12),
              Text(
                  failedStep.isEmpty
                      ? 'فشل البناء. افتح السجل في GitHub لمعرفة السبب.'
                      : 'فشل في خطوة: ${trStep(failedStep['name'])}',
                  style: const TextStyle(color: Colors.redAccent)),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: loadingLog ? null : showLog,
                  icon: loadingLog
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const AppIcon(Icons.article_outlined, size: 20, color: Colors.white),
                  label: const Text('عرض سجل الخطأ'),
                ),
              ),
            ],
          ])),
          if (steps.isNotEmpty)
            box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('خطوات البناء', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 10),
              ...steps.map((s) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(children: [
                      stepIcon(s),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(trStep(s['name']),
                            style: TextStyle(
                                color: s['status'] == 'in_progress'
                                    ? cs.primary
                                    : s['status'] == 'completed'
                                        ? cs.onSurface
                                        : cs.onSurfaceVariant)),
                      ),
                    ]),
                  )),
            ])),
          box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الإجراءات', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(spacing: 10, runSpacing: 10, children: [
              btn('ابدأ بناء', Icons.play_arrow, () {
                act(() async {
                  final old = run?['id'];
                  await gh.dispatch(widget.owner, widget.repo);
                  setState(() {
                    ignoreId = old;
                    ignoreSince = DateTime.now();
                    sha = null;
                    run = null;
                    steps = [];
                    apkPath = null;
                    logged = false;
                    emptyPolls = 0;
                  });
                });
              }),
              btn('إعادة التشغيل', Icons.replay, completed
                  ? () => act(() async {
                        await gh.rerun(widget.owner, widget.repo, run!['id'] as int);
                        setState(() { apkPath = null; logged = false; });
                      })
                  : null),
              btn('إيقاف', Icons.stop_circle_outlined, active
                  ? () => act(() => gh.cancelRun(widget.owner, widget.repo, run!['id'] as int))
                  : null,
                  c: Colors.redAccent),
              btn('حذف التشغيلة', Icons.delete_outline, completed
                  ? () => act(() async {
                        await gh.deleteRun(widget.owner, widget.repo, run!['id'] as int);
                        setState(() { run = null; steps = []; apkPath = null; });
                      })
                  : null,
                  c: Colors.redAccent),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => launchUrl(
                    Uri.parse(run?['html_url'] ??
                        'https://github.com/${widget.owner}/${widget.repo}/actions'),
                    mode: LaunchMode.externalApplication),
                icon: const AppIcon(Icons.open_in_new, size: 20),
                label: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10), child: Text('فتح في GitHub')),
              ),
            ),
          ])),
          if (error != null)
            box(SelectableText(error!), border: Colors.red),
        ],
      ]),
    );
  }
}

// ───────────────────────── تبويب الملفات ─────────────────────────
class FilesTab extends StatefulWidget {
  final String owner;
  final String repo;
  const FilesTab({super.key, required this.owner, required this.repo});
  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  final gh = GitHub(settings.token);
  String path = '';
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final r = await gh.contents(widget.owner, widget.repo, path);
      if (mounted) setState(() { items = r; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (loading) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    if (error != null) return Center(child: Text(error!));
    return Column(children: [
      if (path.isNotEmpty)
        ListTile(
          leading: const AppIcon(Icons.arrow_upward),
          title: Text('/$path'),
          onTap: () {
            final i = path.lastIndexOf('/');
            path = i < 0 ? '' : path.substring(0, i);
            load();
          },
        ),
      ...items.map((e) {
        final dir = e['type'] == 'dir';
        return ListTile(
          leading: AppIcon(dir ? Icons.folder_outlined : Icons.insert_drive_file_outlined),
          title: Text(e['name']),
          subtitle: dir
              ? null
              : Text('${((e['size'] ?? 0) / 1024).toStringAsFixed(1)} KB',
                  style: TextStyle(color: cs.onSurfaceVariant)),
          onTap: dir
              ? () {
                  path = e['path'];
                  load();
                }
              : null,
        );
      }),
    ]);
  }
}
