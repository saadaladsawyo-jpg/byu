import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';

import 'build_page.dart';
import 'main.dart';
import 'services.dart';

const _tokenUrl =
    'https://github.com/settings/tokens/new?scopes=repo,workflow,delete_repo&description=Albina%20Builder';

final _tokenRe = RegExp(r'^(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})$');

// ───────────────────────── تسجيل الدخول ─────────────────────────
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> with WidgetsBindingObserver {
  final tokenC = TextEditingController();
  bool loading = false;
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    tokenC.dispose();
    super.dispose();
  }

  // عند الرجوع من GitHub: إذا كان المنسوخ توكن، ندخل تلقائياً
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !loading) paste(auto: true);
  }

  Future<void> openGithub() async {
    final ok = await launchUrl(Uri.parse(_tokenUrl), mode: LaunchMode.externalApplication);
    if (!ok && mounted) setState(() => error = 'تعذر فتح المتصفح');
  }

  Future<void> paste({bool auto = false}) async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (d?.text ?? '').trim();
    if (t.isEmpty) {
      if (!auto && mounted) setState(() => error = 'لا يوجد نص منسوخ');
      return;
    }
    if (auto && !_tokenRe.hasMatch(t)) return;
    tokenC.text = t;
    if (auto) login();
  }

  Future<void> login() async {
    final t = tokenC.text.trim();
    if (t.isEmpty) {
      setState(() => error = 'الصق التوكن أولاً');
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final u = await GitHub(t).user();
      settings.set(
        token: t,
        owner: u['login'],
        avatar: (u['avatar_url'] ?? '').toString(),
        name: (u['name'] ?? u['login']).toString(),
      );
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const LogoBox(size: 110),
              const SizedBox(height: 20),
              Text('البناء', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text('سجّل دخولك بحساب GitHub لرفع مشاريعك وبنائها',
                  textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 28),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: loading ? null : openGithub,
                  icon: const AppIcon(Icons.link, size: 20, color: Colors.white),
                  label: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12), child: Text('الربط مع GitHub')),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'سيفتح GitHub بصلاحيات جاهزة: اضغط Generate token ثم انسخ التوكن وارجع للتطبيق، وسيسجّل دخولك تلقائياً.',
                textAlign: TextAlign.center,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: tokenC,
                enabled: !loading,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'أو الصق التوكن هنا',
                  suffixIcon: IconButton(
                      icon: const AppIcon(Icons.content_paste, size: 20), onPressed: () => paste()),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: loading ? null : login,
                  child: loading
                      ? const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('دخول'),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 14),
                Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orange)),
              ],
              const SizedBox(height: 28),
              Text('حقوق التطبيق © $kCredit',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── مشاريعي ─────────────────────────
class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  List<Map<String, dynamic>> repos = [];
  bool loading = true;
  String? error;
  String q = '';

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() { loading = true; error = null; });
    try {
      final r = await GitHub(settings.token).listRepos();
      if (mounted) setState(() { repos = r; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = repos
        .where((r) => (r['name'] as String).toLowerCase().contains(q.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('مشاريعي'), actions: [
        IconButton(
            onPressed: load,
            icon: AppIcon(Icons.refresh,
                size: 22, color: settings.theme == 'white' ? Colors.white : null)),
      ]),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const NewBuild()));
          load();
        },
        child: const AppIcon(Icons.add, color: Colors.white),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            onChanged: (v) => setState(() => q = v),
            decoration: const InputDecoration(
                hintText: 'ابحث باسم المشروع...', prefixIcon: Padding(padding: EdgeInsets.all(8), child: AppIcon(Icons.search, size: 20))),
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : error != null
                  ? Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Padding(padding: const EdgeInsets.all(16), child: Text(error!)),
                      FilledButton(onPressed: load, child: const Text('إعادة المحاولة')),
                    ]))
                  : shown.isEmpty
                      ? const Center(child: Text('لا توجد مشاريع'))
                      : RefreshIndicator(
                          onRefresh: load,
                          child: ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final r = shown[i];
                              final priv = r['private'] == true;
                              final t = DateTime.tryParse(r['pushed_at'] ?? '');
                              return Card(
                                margin: const EdgeInsets.only(bottom: 10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18)),
                                child: ListTile(
                                  contentPadding: const EdgeInsets.all(12),
                                  leading: AppIcon(priv ? Icons.lock_outline : Icons.public, size: 26),
                                  title: Text(r['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
                                  subtitle: Text(
                                      '${priv ? 'خاص' : 'عام'} · الفرع: ${r['default_branch']}${t == null ? '' : ' · ${ago(t.millisecondsSinceEpoch)}'}',
                                      style: TextStyle(color: cs.onSurfaceVariant)),
                                  trailing: const Icon(Icons.chevron_left),
                                  onTap: () async {
                                    await Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => ProjectPage(repo: r)));
                                    load();
                                  },
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ]),
    );
  }
}

// ───────────────────────── صفحة مشروع / تعديله ─────────────────────────
class ProjectPage extends StatefulWidget {
  final Map<String, dynamic> repo;
  const ProjectPage({super.key, required this.repo});
  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  late Map<String, dynamic> repo = Map.of(widget.repo);
  bool busy = false;
  String? msg;
  late final gh = GitHub(settings.token);

  String get name => repo['name'];

  void snack(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> run(Future<void> Function() f) async {
    setState(() { busy = true; msg = null; });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => msg = e.toString());
    }
    if (mounted) setState(() => busy = false);
  }

  Future<String?> ask(String title, String initial) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    return r;
  }

  Future<void> patch(Map body) async {
    final r = await gh.updateRepo(settings.owner, name, body);
    repo = r;
    snack('تم الحفظ');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final priv = repo['private'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(children: [
          if (busy) const LinearProgressIndicator(),
          ListTile(
            leading: const AppIcon(Icons.description_outlined),
            title: const Text('الوصف'),
            subtitle: Text((repo['description'] ?? '').toString().isEmpty
                ? 'بدون وصف'
                : repo['description']),
            trailing: const AppIcon(Icons.edit_outlined, size: 18),
            onTap: () async {
              final v = await ask('وصف المشروع', (repo['description'] ?? '').toString());
              if (v != null) run(() => patch({'description': v}));
            },
          ),
          ListTile(
            leading: const AppIcon(Icons.drive_file_rename_outline),
            title: const Text('اسم المشروع'),
            subtitle: Text(name),
            trailing: const AppIcon(Icons.edit_outlined, size: 18),
            onTap: () async {
              final v = await ask('اسم جديد (بالإنجليزية)', name);
              if (v != null && v.isNotEmpty && v != name) {
                run(() => patch({'name': gh.safeName(v)}));
              }
            },
          ),
          SwitchListTile(
            secondary: AppIcon(priv ? Icons.lock_outline : Icons.public),
            title: Text(priv ? 'خاص' : 'عام'),
            subtitle: const Text('فعّل الخيار ليكون المشروع خاصاً'),
            value: priv,
            onChanged: (v) => run(() => patch({'private': v})),
          ),
          const Divider(),
          ListTile(
            leading: const AppIcon(Icons.cloud_upload_outlined),
            title: const Text('تحديث السورس وإعادة البناء'),
            subtitle: const Text('ارفع ZIP جديد على نفس المشروع'),
            onTap: () async {
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => NewBuild(initialName: name, initialPrivate: priv)));
            },
          ),
          ListTile(
            leading: const AppIcon(Icons.android),
            title: const Text('حالة البناء وآخر APK'),
            subtitle: const Text('متابعة البناء وتنزيل التطبيق'),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => BuildPage(owner: settings.owner, repo: name))),
          ),
          ListTile(
            leading: const AppIcon(Icons.open_in_new),
            title: const Text('فتح على GitHub'),
            onTap: () => launchUrl(Uri.parse(repo['html_url']), mode: LaunchMode.externalApplication),
          ),
          const Divider(),
          ListTile(
            leading: const AppIcon(Icons.delete_forever, color: Colors.redAccent),
            title: const Text('حذف المشروع', style: TextStyle(color: Colors.redAccent)),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('حذف المشروع'),
                  content: Text('سيُحذف "$name" نهائياً من GitHub. لا يمكن التراجع.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true), child: const Text('حذف')),
                  ],
                ),
              );
              if (ok != true) return;
              await run(() async {
                try {
                  await gh.deleteRepo(settings.owner, name);
                } on BuildException catch (e) {
                  throw BuildException('${e.message}\nيلزم أن يملك التوكن صلاحية delete_repo');
                }
                if (mounted) Navigator.pop(context);
              });
            },
          ),
          if (msg != null)
            Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
              child: SelectableText(msg!, style: TextStyle(color: cs.onSurface)),
            ),
        ]),
      ),
    );
  }
}
