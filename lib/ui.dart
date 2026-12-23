import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const brandColor = Color(0xff245846);
const backgroundColor = Color(0xfff5f6f5);
const borderColor = Color(0xffdce3df);

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandColor,
    primary: brandColor,
    surface: Colors.white,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: backgroundColor,
    visualDensity: VisualDensity.standard,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Color(0xff18251e),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: borderColor),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: borderColor),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
    this.maxWidth = 1000,
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title, overflow: TextOverflow.ellipsis),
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
        setState(() => message = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget action(String text, Future<void> Function() fn) => OutlinedButton(
    onPressed: busy ? null : () => run(fn),
    child: Text(text, textAlign: TextAlign.center),
  );

  List<Widget> get feedback => [
    if (busy) const LinearProgressIndicator(),
    if (message.isNotEmpty) Panel(padding: 12, child: SelectableText(message)),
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
                        child: TextFormField(
                          initialValue: values[i],
                          decoration: InputDecoration(labelText: labels[i]),
                          onChanged: (v) => values[i] = v.trim(),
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
