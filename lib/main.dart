import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:open_filex/open_filex.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build_page.dart';
import 'pages.dart';
import 'services.dart';

const kCredit = 'سعد حمود';

// ───────────────────────── الإعدادات ─────────────────────────
class Settings extends ChangeNotifier {
  late SharedPreferences _p;
  String theme = 'black'; // black | white | red
  bool glass = false;
  String font = 'Cairo';
  String token = '';
  String owner = '';
  String avatar = '';
  String name = '';
  List<Map<String, dynamic>> history = [];

  static const fonts = [
    'Cairo',
    'Tajawal',
    'Almarai',
    'Amiri',
    'Noto Kufi Arabic',
    'IBM Plex Sans Arabic',
    'Harmattan',
    'Lateef',
  ];

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    theme = _p.getString('theme') ?? 'black';
    glass = _p.getBool('glass') ?? false;
    font = _p.getString('font') ?? 'Cairo';
    token = _p.getString('token') ?? '';
    owner = _p.getString('owner') ?? '';
    avatar = _p.getString('avatar') ?? '';
    name = _p.getString('name') ?? '';
    try {
      history = (jsonDecode(_p.getString('history') ?? '[]') as List)
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      history = [];
    }
  }

  void set({String? theme, bool? glass, String? font, String? token, String? owner, String? avatar, String? name}) {
    if (theme != null) { this.theme = theme; _p.setString('theme', theme); }
    if (glass != null) { this.glass = glass; _p.setBool('glass', glass); }
    if (font != null) { this.font = font; _p.setString('font', font); }
    if (token != null) { this.token = token; _p.setString('token', token); }
    if (owner != null) { this.owner = owner; _p.setString('owner', owner); }
    if (avatar != null) { this.avatar = avatar; _p.setString('avatar', avatar); }
    if (name != null) { this.name = name; _p.setString('name', name); }
    notifyListeners();
  }

  void logout() {
    token = '';
    owner = '';
    avatar = '';
    name = '';
    for (final k in ['token', 'owner', 'avatar', 'name']) {
      _p.remove(k);
    }
    notifyListeners();
  }

  void addHistory(Map<String, dynamic> e) {
    history.insert(0, e);
    if (history.length > 50) history.removeLast();
    _p.setString('history', jsonEncode(history));
    notifyListeners();
  }

  void clearHistory() {
    history.clear();
    _p.setString('history', '[]');
    notifyListeners();
  }
}

final settings = Settings();

// ───────────────────────── الثيمات ─────────────────────────
ThemeData buildTheme() {
  late Color bg, surface, primary, onBg, sub;
  late Brightness br;
  switch (settings.theme) {
    case 'white':
      br = Brightness.light;
      bg = const Color(0xFFF1F3F5);
      surface = Colors.white;
      primary = const Color(0xFFD32F2F);
      onBg = const Color(0xFF111111);
      sub = const Color(0xFF707579);
      break;
    case 'red':
      br = Brightness.dark;
      bg = const Color(0xFF2A0A0D);
      surface = const Color(0xFF3B1015);
      primary = const Color(0xFFE53935);
      onBg = Colors.white;
      sub = const Color(0xFFD4A5A8);
      break;
    default:
      br = Brightness.dark;
      bg = Colors.black;
      surface = const Color(0xFF121212);
      primary = const Color(0xFFE53935);
      onBg = Colors.white;
      sub = const Color(0xFF8E8E93);
  }
  final base = ThemeData(brightness: br, useMaterial3: true);
  TextTheme tt;
  try {
    tt = GoogleFonts.getTextTheme(settings.font, base.textTheme).apply(bodyColor: onBg, displayColor: onBg);
  } catch (_) {
    tt = base.textTheme.apply(bodyColor: onBg, displayColor: onBg);
  }
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    colorScheme: ColorScheme.fromSeed(seedColor: primary, brightness: br).copyWith(
      primary: primary,
      surface: surface,
      onSurface: onBg,
      onSurfaceVariant: sub,
    ),
    textTheme: tt,
    appBarTheme: AppBarTheme(
      backgroundColor: settings.theme == 'white' ? primary : surface,
      foregroundColor: settings.theme == 'white' ? Colors.white : onBg,
      elevation: 0,
      titleTextStyle: tt.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          color: settings.theme == 'white' ? Colors.white : onBg),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: surface),
    cardColor: surface,
    dividerColor: sub.withOpacity(0.2),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primary,
      foregroundColor: Colors.white,
      shape: const CircleBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    ),
  );
}

// ───────────────────────── أيقونة (عادية / زجاجية) ─────────────────────────
class AppIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color? color;
  const AppIcon(this.icon, {super.key, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) {
    // يستمع للإعدادات مباشرة حتى لا تتجاهل const التحديث عند تغيير النمط
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final c = color ?? cs.primary;
        if (!settings.glass) return Icon(icon, size: size, color: c);
        final box = size + 18;
        final r = box * 0.32;
        return ClipRRect(
          borderRadius: BorderRadius.circular(r),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(
              width: box,
              height: box,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withOpacity(dark ? 0.28 : 0.65),
                    c.withOpacity(dark ? 0.22 : 0.30),
                  ],
                ),
                border: Border.all(color: Colors.white.withOpacity(dark ? 0.45 : 0.9), width: 1.2),
                boxShadow: [BoxShadow(color: c.withOpacity(0.35), blurRadius: 12, offset: const Offset(0, 4))],
              ),
              child: Stack(alignment: Alignment.center, children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    height: box * 0.45,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(r)),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.white.withOpacity(0.45), Colors.white.withOpacity(0)],
                      ),
                    ),
                  ),
                ),
                Icon(icon,
                    size: size,
                    color: color != null && color != cs.primary
                        ? color
                        : (dark ? Colors.white : cs.primary)),
              ]),
            ),
          ),
        );
      },
    );
  }
}

// ───────────────────────── التطبيق ─────────────────────────
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await settings.load();
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (_, __) => MaterialApp(
        title: 'البناء',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: settings.token.isEmpty ? const LoginPage() : const Home(),
      ),
    );
  }
}

String ago(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'الآن';
  if (d.inHours < 1) return 'قبل ${d.inMinutes} د';
  if (d.inDays < 1) return 'قبل ${d.inHours} س';
  return 'قبل ${d.inDays} يوم';
}

// ───────────────────────── الرئيسية ─────────────────────────
class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final h = settings.history;
    return Scaffold(
      appBar: AppBar(title: const Text('البناء')),
      drawer: Drawer(
        child: SafeArea(
          child: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              color: cs.primary.withOpacity(0.15),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: cs.primary,
                  backgroundImage:
                      settings.avatar.isEmpty ? null : NetworkImage(settings.avatar),
                  child: settings.avatar.isEmpty
                      ? const Icon(Icons.person, color: Colors.white)
                      : null,
                ),
                const SizedBox(height: 12),
                Text(settings.name.isEmpty ? settings.owner : settings.name,
                    style: Theme.of(context).textTheme.titleLarge),
                Text('@${settings.owner}', style: TextStyle(color: cs.onSurfaceVariant)),
              ]),
            ),
            ListTile(
              leading: const AppIcon(Icons.add_circle_outline),
              title: const Text('بناء جديد'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => const NewBuild()));
              },
            ),
            ListTile(
              leading: const AppIcon(Icons.folder_copy_outlined),
              title: const Text('مشاريعي'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => const ProjectsPage()));
              },
            ),
            ListTile(
              leading: const AppIcon(Icons.settings_outlined),
              title: const Text('الإعدادات'),
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsPage()));
              },
            ),
            ListTile(
              leading: const AppIcon(Icons.logout),
              title: const Text('تسجيل خروج'),
              onTap: () {
                Navigator.popUntil(context, (r) => r.isFirst);
                settings.logout();
              },
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('حقوق التطبيق © $kCredit',
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
            ),
          ]),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NewBuild())),
        child: const AppIcon(Icons.add, color: Colors.white),
      ),
      body: h.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const LogoBox(size: 96),
                const SizedBox(height: 16),
                const Text('لا توجد عمليات بناء بعد'),
                const SizedBox(height: 4),
                Text('اضغط + لرفع مشروع جديد', style: TextStyle(color: cs.onSurfaceVariant)),
              ]),
            )
          : ListView.separated(
              itemCount: h.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 78),
              itemBuilder: (_, i) {
                final e = h[i];
                final ok = e['ok'] == true;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  leading: CircleAvatar(
                    radius: 26,
                    backgroundColor: cs.primary,
                    child: Text((e['name'] as String).characters.first.toUpperCase(),
                        style: const TextStyle(color: Colors.white, fontSize: 20)),
                  ),
                  title: Text(e['name'], maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(ok ? 'تم البناء · ${e['apk'] ?? ''}' : 'فشل: ${e['error'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: cs.onSurfaceVariant)),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(ago(e['time']), style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                    const SizedBox(height: 4),
                    Icon(ok ? Icons.done_all : Icons.error_outline,
                        size: 18, color: ok ? Colors.green : Colors.orange),
                  ]),
                  onTap: ok && e['apk'] != null && File(e['apk']).existsSync()
                      ? () => OpenFilex.open(e['apk'])
                      : null,
                );
              },
            ),
    );
  }
}

// ───────────────────────── الشعار ─────────────────────────
class LogoBox extends StatelessWidget {
  final double size;
  const LogoBox({super.key, required this.size});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFFFF5252), Color(0xFF8E0000)],
        ),
      ),
      child: Icon(Icons.construction_rounded, color: Colors.white, size: size * 0.55),
    );
  }
}

// ───────────────────────── بناء جديد ─────────────────────────
class NewBuild extends StatefulWidget {
  final String? initialName;
  final bool initialPrivate;
  const NewBuild({super.key, this.initialName, this.initialPrivate = true});
  @override
  State<NewBuild> createState() => _NewBuildState();
}

class _NewBuildState extends State<NewBuild> {
  final nameC = TextEditingController();
  PlatformFile? zip;
  bool busy = false;
  bool private = true;
  bool cancel = false;
  double progress = 0;
  String status = '';
  String? error;
  String? apkPath;
  String? runUrl;

  @override
  void initState() {
    super.initState();
    private = widget.initialPrivate;
    if (widget.initialName != null) nameC.text = widget.initialName!;
  }

  @override
  void dispose() {
    cancel = true;
    nameC.dispose();
    super.dispose();
  }

  Future<void> pick() async {
    final r = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['zip'], withData: true);
    if (r != null && r.files.isNotEmpty) {
      setState(() {
        zip = r.files.first;
        if (nameC.text.trim().isEmpty) {
          nameC.text = zip!.name.replaceAll(RegExp(r'\.zip$', caseSensitive: false), '');
        }
      });
    }
  }

  void upd(double p, String s) {
    if (mounted) setState(() { progress = p; status = s; });
  }

  Future<void> start() async {
    if (settings.token.isEmpty) {
      setState(() => error = 'أضف GitHub Token من الإعدادات أولاً');
      return;
    }
    if (nameC.text.trim().isEmpty) {
      setState(() => error = 'اكتب اسم المشروع');
      return;
    }
    if (zip == null || zip!.bytes == null) {
      setState(() => error = 'اختر ملف ZIP للسورس');
      return;
    }
    setState(() { busy = true; cancel = false; error = null; apkPath = null; runUrl = null; progress = 0; });
    final name = nameC.text.trim();
    try {
      final gh = GitHub(settings.token);
      upd(0.01, 'التحقق من الحساب...');
      final owner = await gh.login();
      settings.set(owner: owner);
      var files = readZip(zip!.bytes!);
      files = await withWorkflow(files);
      final repo = gh.safeName(name);
      final sha = await gh.push(owner: owner, repo: repo, files: files, private: private, onProgress: upd);
      if (!mounted) return;
      setState(() => busy = false);
      await Navigator.pushReplacement(
          context,
          MaterialPageRoute(
              builder: (_) => BuildPage(
                  owner: owner, repo: repo, sha: sha, fileCount: files.length)));
    } catch (e) {
      final msg = e is BuildException ? e.message : 'حدث خطأ: $e';
      settings.addHistory({
        'name': name,
        'ok': false,
        'error': msg.split('\n').first,
        'time': DateTime.now().millisecondsSinceEpoch
      });
      if (mounted) setState(() { error = msg; busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('بناء جديد')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
          controller: nameC,
          enabled: !busy && widget.initialName == null,
          decoration: InputDecoration(
            labelText: 'اسم المشروع (بالإنجليزية)',
            prefixIcon: const Padding(padding: EdgeInsets.all(8), child: AppIcon(Icons.folder_outlined, size: 20)),
          ),
        ),
        const SizedBox(height: 14),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('خاص'), icon: AppIcon(Icons.lock_outline, size: 18)),
            ButtonSegment(value: false, label: Text('عام'), icon: AppIcon(Icons.public, size: 18)),
          ],
          selected: {private},
          onSelectionChanged: busy ? null : (s) => setState(() => private = s.first),
        ),
        const SizedBox(height: 14),
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: busy ? null : pick,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cs.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: cs.primary.withOpacity(0.4)),
            ),
            child: Row(children: [
              const AppIcon(Icons.folder_zip_outlined, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  zip == null
                      ? 'اختر ملف السورس (ZIP)'
                      : '${zip!.name}\n${(zip!.size / 1024).toStringAsFixed(0)} KB',
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: busy ? null : start,
          icon: const AppIcon(Icons.rocket_launch_outlined, size: 20, color: Colors.white),
          label: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('ارفع وابنِ')),
        ),
        if (busy) ...[
          const SizedBox(height: 24),
          LinearProgressIndicator(value: progress >= 1 ? null : progress, minHeight: 6),
          const SizedBox(height: 10),
          Center(child: Text(status)),
          TextButton(onPressed: () => setState(() => cancel = true), child: const Text('إلغاء')),
        ],
        if (error != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
            child: SelectableText(error!),
          ),
        ],
        if (apkPath != null) ...[
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
                color: Colors.green.withOpacity(0.12), borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              const Text('تم البناء بنجاح ✅'),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => OpenFilex.open(apkPath!),
                icon: const AppIcon(Icons.install_mobile, size: 20, color: Colors.white),
                label: const Text('تثبيت APK'),
              ),
              const SizedBox(height: 6),
              SelectableText(apkPath!, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11)),
            ]),
          ),
        ],
      ]),
    );
  }
}

// ───────────────────────── الإعدادات ─────────────────────────
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final tokenC = TextEditingController(text: settings.token);
  bool hide = true;

  @override
  void dispose() {
    tokenC.dispose();
    super.dispose();
  }

  Widget section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(t,
            style: TextStyle(
                color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (_, __) => ListView(children: [
          section('الحساب'),
          ListTile(
            leading: CircleAvatar(
              backgroundImage: settings.avatar.isEmpty ? null : NetworkImage(settings.avatar),
            ),
            title: Text('@${settings.owner}'),
            subtitle: const Text('متصل بـ GitHub'),
            trailing: TextButton(
              onPressed: () {
                Navigator.popUntil(context, (r) => r.isFirst);
                settings.logout();
              },
              child: const Text('تسجيل خروج'),
            ),
          ),
          section('الثيم'),
          ...[
            ['black', 'أسود'],
            ['white', 'أبيض'],
            ['red', 'أحمر غامق'],
          ].map((t) => RadioListTile<String>(
                value: t[0],
                groupValue: settings.theme,
                title: Text(t[1]),
                onChanged: (v) => settings.set(theme: v),
              )),
          section('الأيقونات'),
          RadioListTile<bool>(
              value: false,
              groupValue: settings.glass,
              title: const Text('عادية'),
              onChanged: (v) => settings.set(glass: v)),
          RadioListTile<bool>(
              value: true,
              groupValue: settings.glass,
              title: const Text('زجاجية'),
              onChanged: (v) => settings.set(glass: v)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: const [
              AppIcon(Icons.folder_outlined),
              AppIcon(Icons.settings_outlined),
              AppIcon(Icons.rocket_launch_outlined),
            ]),
          ),
          section('الخط'),
          ...Settings.fonts.map((f) {
            TextStyle st;
            try {
              st = GoogleFonts.getFont(f, fontSize: 18);
            } catch (_) {
              st = const TextStyle(fontSize: 18);
            }
            return RadioListTile<String>(
                value: f,
                groupValue: settings.font,
                title: Text('$f  —  البناء بسهولة', style: st),
                onChanged: (v) => settings.set(font: v));
          }),
          section('البيانات'),
          ListTile(
            leading: const AppIcon(Icons.delete_outline),
            title: const Text('مسح سجل العمليات'),
            onTap: () {
              settings.clearHistory();
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('تم المسح')));
            },
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const LogoBox(size: 56),
              const SizedBox(height: 10),
              const Text('البناء · الإصدار 1.0.0'),
              const SizedBox(height: 4),
              Text('حقوق التطبيق © $kCredit', style: TextStyle(color: cs.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
    );
  }
}
