import 'package:material_ui/material_ui.dart';

class PageBody extends StatelessWidget {
  const PageBody(
    this.title,
    this.children, {
    super.key,
    this.actions = const [],
  });

  final String title;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SafeArea(
      child: ListView(padding: const EdgeInsets.all(16), children: children),
    ),
  );
}

mixin Task<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String message = '';

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });

    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => message = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget action(String text, Future<void> Function() fn) =>
      OutlinedButton(onPressed: busy ? null : () => run(fn), child: Text(text));

  List<Widget> get feedback => [
    if (busy) const LinearProgressIndicator(),
    if (message.isNotEmpty) SelectableText(message),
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
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < labels.length; i++)
              TextFormField(
                initialValue: values[i],
                decoration: InputDecoration(labelText: labels[i]),
                onChanged: (v) => values[i] = v.trim(),
              ),
          ],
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
