import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'store.dart';

const brandColor = Color(0xff0b6e69);
const backgroundColor = Color(0xfff5f7f7);
const borderColor = Color(0xffdce3df);

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandColor,
    primary: brandColor,
    surface: Colors.white,
    onSurface: const Color(0xff172b32),
    onSurfaceVariant: const Color(0xff52636a),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: backgroundColor,
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Color(0xff172b32),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: borderColor),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: Colors.white,
      ),
    ),
    dividerTheme: const DividerThemeData(color: borderColor, space: 1),
  );
}

class PageBody extends StatelessWidget {
  const PageBody(
    this.title,
    this.children, {
    super.key,
    this.actions = const [],
    this.maxWidth = 620,
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          title,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
      ),
      toolbarHeight: MediaQuery.textScalerOf(context).scale(24) > 32 ? 100 : 64,
      actions: actions,
    ),
    body: SafeArea(
      child: LayoutBuilder(
        builder: (_, constraints) {
          final minimum = constraints.maxWidth >= 720 ? 32.0 : 16.0;

          final horizontal = math.max(
            minimum,
            (constraints.maxWidth - maxWidth) / 2,
          );

          return ListView(
            padding: EdgeInsets.symmetric(vertical: 20, horizontal: horizontal),
            children: [
              for (final child in children)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: child,
                ),
            ],
          );
        },
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = 20});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: borderColor),
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );
}

mixin Task<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String message = '';

  Future<void> run(Future<void> Function() work) async {
    if (busy || !mounted) return;

    setState(() {
      busy = true;
      message = '';
    });

    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(() => message = explain(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget primary(String title, Future<void> Function() fn) => FilledButton(
    onPressed: busy ? null : () => run(fn),
    child: Text(title, textAlign: TextAlign.center),
  );
  Widget action(String text, Future<void> Function() fn) => OutlinedButton(
    onPressed: busy ? null : () => run(fn),
    child: Text(text, textAlign: TextAlign.center),
  );

  List<Widget> get feedback => [
    if (busy) const LinearProgressIndicator(),
    if (message.isNotEmpty)
      Semantics(
        liveRegion: true,
        child: Panel(padding: 12, child: SelectableText(message)),
      ),
  ];
}

Future<List<String>?> ask(
  BuildContext context,
  String title,
  List<String> labels, {
  List<String> initial = const [],
}) async {
  final values = List.generate(
    labels.length,
    (i) => i < initial.length ? initial[i] : '',
  );

  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(title),
      content: labels.isEmpty
          ? null
          : SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: field(
                          labels[i],
                          (v) => values[i] = v.trim(),
                          initial: values[i],
                        ),
                      ),
                  ],
                ),
              ),
            ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, values),
          child: const Text('Lanjutkan'),
        ),
      ],
    ),
  );
}

Widget heading(String s) => Padding(
  padding: const EdgeInsets.only(top: 8),
  child: Text(
    s,
    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
  ),
);
Future<void> visit(BuildContext context, Widget page) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));
Widget line(
  String title,
  String subtitle, {
  IconData? icon,
  VoidCallback? tap,
}) => Column(
  children: [
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: icon == null ? null : Icon(icon, color: brandColor),
      title: Text(title),
      subtitle: subtitle.isEmpty ? null : Text(subtitle),
      onTap: tap,
      trailing: tap == null ? null : const Icon(Icons.chevron_right),
    ),
    const Divider(),
  ],
);
Widget select(
  String title,
  Map<String, String> options,
  String value,
  ValueChanged<String> change,
) => _labelled(
  title,
  (label) => DropdownButtonFormField<String>(
    itemHeight: null,
    key: ValueKey((title, value)),
    initialValue: options.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in options.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (v) {
      if (v != null) change(v);
    },
  ),
);
Future<String?> pickDay(
  BuildContext context,
  String day,
  String today, {
  bool future = false,
}) async {
  final d = await showDatePicker(
    context: context,
    initialDate: DateTime.parse(day),
    firstDate: future ? DateTime.parse(today) : DateTime(2000),
    lastDate: future
        ? DateTime.parse(today).add(const Duration(days: 1095))
        : DateTime.parse(today),
  );
  return d == null ? null : iso(d);
}

Widget field(
  String title,
  ValueChanged<String> change, {
  String initial = '',
  bool secret = false,
  TextInputType? type,
  String? hint,
}) => _KeepInput(
  key: ValueKey(title),
  child: _labelled(
    title,
    (label) => TextFormField(
      initialValue: initial,
      obscureText: secret,
      keyboardType: type,
      autocorrect: false,
      decoration: InputDecoration(labelText: label, hintText: hint),
      onChanged: change,
    ),
  ),
);

Widget _labelled(String title, Widget Function(String?) child) => Builder(
  builder: (context) {
    if (MediaQuery.textScalerOf(context).scale(16) <= 20 && title.length < 26) {
      return child(title);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: Text(title)),
        const SizedBox(height: 6),
        Semantics(label: title, child: child(null)),
      ],
    );
  },
);

class _KeepInput extends StatefulWidget {
  const _KeepInput({super.key, required this.child});
  final Widget child;
  @override
  State<_KeepInput> createState() => _KeepInputState();
}

class _KeepInputState extends State<_KeepInput>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
