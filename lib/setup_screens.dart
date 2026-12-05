// First-run, CSV import, view customiser and link-template editor (split out of screens.dart in v2.9-clean).
import 'backups.dart';
import 'package:flutter/material.dart';
import 'main.dart';
import 'ds.dart';
import 'screens.dart';

// 1 First run. After "Start empty": one neutral welcome. With demo data: the short demo guide.
class FirstRunScreen extends StatefulWidget {
  final bool empty;
  const FirstRunScreen({super.key, this.empty = false});
  @override
  State<FirstRunScreen> createState() => _FirstRunState();
}

class _FirstRunState extends State<FirstRunScreen> {
  int step = 0;
  final steps = const [
    ['Welcome to Black Book', 'Your offline, encrypted pocket resource. Nothing leaves this phone unless you export it.', Icons.waving_hand],
    ['Import your own CSVs', 'Lists are built entirely from your own column headers. Nothing about your stores is baked in.', Icons.upload_file],
    ['Set up RS links', 'Turn any part number into a Search RS button. Templates are editable later.', Icons.link],
    ['DEMO data is loaded', 'Placeholder machines (grinders, EDMs, robots, PLCs, CMMs), jobs and parts so you can explore. Remove them any time with Settings › Reset app › Start empty.', Icons.science],
  ];
  void done([Widget? then]) {
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const Shell()));
    if (then != null) WidgetsBinding.instance.addPostFrameCallback((_) { final c = tabKeys[0].currentContext; if (c != null) openMe(c, page: then); });
  }

  Widget _empty(BuildContext c) => Scaffold(
      body: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Spacer(),
                const Icon(Icons.waving_hand, size: 64, color: AppColors.accent),
                const SizedBox(height: 16),
                Text('Welcome to Black Book', key: const Key('welcome_empty'), style: Theme.of(c).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
                const SizedBox(height: 8),
                const Text('You\'re starting with an empty app. Everything you add stays on this phone.'),
                const SizedBox(height: 20),
                for (final t in const [
                  (Icons.calendar_month, 'Set up your shift pattern'),
                  (Icons.precision_manufacturing, 'Add your first machine or cell'),
                  (Icons.upload_file, 'Import a CSV of assets or stores'),
                ])
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [IconBadge(t.$1, AppColors.accent, size: 36), const SizedBox(width: 12), Expanded(child: Text(t.$2, style: const TextStyle(fontWeight: FontWeight.w600)))])),
                const Text('Home shows these as Get started shortcuts.', style: TextStyle(fontSize: 13)),
                const Spacer(),
                SizedBox(width: double.infinity, child: PrimaryButton('Get started', key: const Key('next'), icon: Icons.arrow_forward, onPressed: done)),
                const SizedBox(height: 8),
                SizedBox(width: double.infinity, child: SecondaryButton('Restore from backup', key: const Key('welcome_restore'), icon: Icons.restore, onPressed: () => done(const BackupsScreen()))),
              ]))));

  @override
  Widget build(BuildContext c) {
    if (widget.empty) return _empty(c);
    final s = steps[step];
    return Scaffold(
        appBar: bar('Quick tour ${step + 1}/4', actions: [TextButton(onPressed: done, child: const Text('Skip'))]),
        body: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const Spacer(),
              Icon(s[2] as IconData, size: 80, color: AppColors.accent),
              const SizedBox(height: 16),
              Text(s[0] as String, style: Theme.of(c).textTheme.headlineSmall, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(s[1] as String, textAlign: TextAlign.center),
              const Spacer(),
              LinearProgressIndicator(value: (step + 1) / 4),
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: PrimaryButton(step < 3 ? 'Next' : 'Start exploring', key: const Key('next'), onPressed: () => step < 3 ? setState(() => step++) : done())),
            ])));
  }
}

// 6 Import wizard
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});
  @override
  State<ImportScreen> createState() => _ImportState();
}

class _ImportState extends State<ImportScreen> {
  int s = 0;
  String key = 'Asset No';
  String group = 'Area';
  final cols = const [
    ['Asset No', 'Text (leading zeros kept)'], ['Description', 'Text'], ['Maker', 'Text'], ['Control', 'Text'],
    ['Last Service', 'Date (DD/MM/YYYY)'], ['RS Stock No', 'Text → link'], ['Area', 'Choice (5 values)'],
  ];
  @override
  Widget build(BuildContext c) {
    final body = [
      ListView(children: [
        const ListTile(leading: Icon(Icons.insert_drive_file), title: Text('demo-assets.csv'), subtitle: Text('5 rows · 7 columns · UTF-8')),
        const ListTile(leading: Icon(Icons.grid_on), title: Text('Sheet: (CSV, single sheet)')),
        Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(onPressed: () => snack(c, 'DEMO: file picker'), child: const Text('Pick another file'))),
      ]),
      ListView(children: [
        const Padding(padding: EdgeInsets.all(12), child: Text('Detected columns from YOUR headers. Choose the key column and roles.')),
        RadioGroup<String>(groupValue: key, onChanged: (v) => setState(() => key = v!), child: Column(children: [
        for (final col in cols)
          RadioListTile<String>(value: col[0], title: Text(col[0]), subtitle: Text('${col[1]}${col[0] == key ? ' · KEY' : ''}${col[0] == 'RS Stock No' ? ' · role: link' : ''}${col[0] == group ? ' · role: parent/group' : ''}')),
        ])),
        const Divider(),
        Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String>(
                key: const Key('group_col'),
                initialValue: group,
                decoration: const InputDecoration(labelText: 'Parent / group column (optional)', helperText: 'Each value becomes a group. Use "Site > Area > Cell" for nested levels.'),
                items: [const DropdownMenuItem(value: 'None', child: Text('None – keep assets ungrouped')), for (final col in cols) DropdownMenuItem(value: col[0], child: Text(col[0]))],
                onChanged: (v) => setState(() => group = v!))),
      ]),
      ListView(children: const [
        Padding(padding: EdgeInsets.all(12), child: Text('Re-import merge preview (nothing applied yet):')),
        ListTile(leading: Icon(Icons.add_circle, color: Colors.green), title: Text('1 new'), subtitle: Text('DEMO-A006 Surface grinder → group Machine Shop › Grinding')),
        ListTile(leading: Icon(Icons.account_tree, color: Colors.lightBlueAccent), title: Text('1 group created from the parent column'), subtitle: Text('Demo Site › Machine Shop › Grinding (existing groups are reused)')),
        ListTile(leading: Icon(Icons.change_circle, color: AppColors.accent), title: Text('2 changed'), subtitle: Text('DEMO-A002 Area: Cell 2 → Cell 5\nDEMO-A005 Last Service: 01/09/2026 → 01/10/2026')),
        ListTile(leading: Icon(Icons.remove_circle, color: Colors.red), title: Text('0 missing')),
        ListTile(leading: Icon(Icons.undo), title: Text('Whole import can be undone')),
      ]),
    ];
    return Scaffold(
        appBar: bar('Import ${s + 1}/3'),
        body: Column(children: [
          HeroHeader(eyebrow: 'Step ${s + 1} of 3', title: ['Pick your file', 'Map your columns', 'Preview the merge'][s], subtitle: 'Your headers, your database', icon: Icons.upload_file, color: AppColors.assets, bottom: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (s + 1) / 3, minHeight: 6, color: Colors.white, backgroundColor: Colors.black26))),
          Expanded(child: body[s]),
        ]),
        bottomNavigationBar: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
                onPressed: () {
                  if (s < 2) {
                    setState(() => s++);
                  } else {
                    snack(c, 'DEMO: import applied');
                    Navigator.pop(c);
                  }
                },
                child: Text(['Use this file', 'Preview merge', 'Apply import'][s]))));
  }
}

// 7 View customiser
class ViewCustomiserScreen extends StatefulWidget {
  const ViewCustomiserScreen({super.key});
  @override
  State<ViewCustomiserScreen> createState() => _VCState();
}

class _VCState extends State<ViewCustomiserScreen> {
  final f = ['Description', 'Asset No', 'Control', 'Area', 'RS Stock No', 'Last Service'];
  final shown = {'Description', 'Asset No', 'Control', 'Area'};
  @override
  Widget build(BuildContext c) => Scaffold(
      appBar: bar('Customise view'),
      body: ListView(children: [
        const HeroHeader(eyebrow: 'Data setup', title: 'Customise view', subtitle: 'Choose which of your columns show, and in what order', icon: Icons.tune, color: AppColors.assets),
        sect('CARD FIELDS (order, show/hide)'),
        for (var i = 0; i < f.length; i++)
          ListTile(
              leading: Checkbox(value: shown.contains(f[i]), onChanged: (v) => setState(() => v! ? shown.add(f[i]) : shown.remove(f[i]))),
              title: Text(f[i]),
              subtitle: Text(f[i] == 'Description' ? 'Label: "Machine"' : 'Group: ${i < 4 ? 'Identity' : 'Details'}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: const Icon(Icons.arrow_upward), onPressed: i == 0 ? null : () => setState(() => f.insert(i - 1, f.removeAt(i)))),
                IconButton(icon: const Icon(Icons.arrow_downward), onPressed: i == f.length - 1 ? null : () => setState(() => f.insert(i + 1, f.removeAt(i)))),
              ])),
        sect('HIGHLIGHT RULES'),
        const ListTile(leading: Icon(Icons.square, color: AppColors.accent), title: Text('Control contains "TBC" → amber')),
        Padding(padding: const EdgeInsets.all(16), child: PrimaryButton('Save view', icon: Icons.save, onPressed: () => snack(c, 'DEMO: view saved and pinned to Home'))),
      ]));
}

// 8 Link editor + Search RS
class LinkEditorScreen extends StatefulWidget {
  const LinkEditorScreen({super.key});
  @override
  State<LinkEditorScreen> createState() => _LEState();
}

class _LEState extends State<LinkEditorScreen> {
  final tpl = TextEditingController(text: 'https://uk.rs-online.com/web/c/?searchTerm={value}');
  final val = TextEditingController(text: 'M8 cap screw');
  @override
  void initState() {
    super.initState();
    tpl.addListener(() => setState(() {}));
    val.addListener(() => setState(() {}));
  }
  @override
  Widget build(BuildContext c) {
    final url = tpl.text.replaceAll('{value}', Uri.encodeQueryComponent(val.text));
    return Scaffold(
        appBar: bar('Links & Search RS'),
        body: ListView(padding: const EdgeInsets.fromLTRB(0, 0, 0, 16), children: [
          const HeroHeader(eyebrow: 'Data setup', title: 'Link templates', subtitle: 'Turn a column into a tappable link, e.g. RS search', icon: Icons.link, color: AppColors.ref),
          const Text('Templates'),
          Wrap(spacing: 8, children: [
            ActionChip(label: const Text('RS search'), onPressed: () => tpl.text = 'https://uk.rs-online.com/web/c/?searchTerm={value}'),
            ActionChip(label: const Text('RS stock no'), onPressed: () => tpl.text = 'https://uk.rs-online.com/web/p/{value}'),
          ]),
          const SizedBox(height: 12),
          AppField(controller: tpl, label: 'URL template', icon: Icons.link),
          const SizedBox(height: 12),
          AppField(controller: val, label: 'Test value / selected text', icon: Icons.text_fields),
          const SizedBox(height: 12),
          const Text('Live preview:'),
          SelectableText(url, style: const TextStyle(fontFamily: 'monospace')),
          const SizedBox(height: 16),
          FilledButton.icon(key: const Key('searchrs'), onPressed: () => searchRs(val.text), icon: const Icon(Icons.open_in_browser), label: const Text('Search RS (opens browser)')),
          const SizedBox(height: 8),
          SecondaryButton('Save template', icon: Icons.save, onPressed: () => snack(c, 'DEMO: template saved')),
        ]));
  }
}
