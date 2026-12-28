import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'store.dart';

const brandColor = Color(0xff0b6e69);
const backgroundColor = Color(0xfff5f7f7);
const borderColor = Color(0xffcbd5d5);
const textPrimary = Color(0xff172b32);
const textSecondary = Color(0xff52636a);

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: brandColor,
    primary: brandColor,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xffe0f1ee),
    onPrimaryContainer: const Color(0xff164c48),
    surface: Colors.white,
    surfaceContainerLow: const Color(0xfff5faf9),
    surfaceContainer: const Color(0xffedf4f3),
    onSurface: textPrimary,
    onSurfaceVariant: textSecondary,
    outline: textSecondary,
    outlineVariant: borderColor,
    error: const Color(0xffb91c1c),
    errorContainer: const Color(0xfffeecec),
    onErrorContainer: const Color(0xff842121),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: backgroundColor,
  );
  final type = base.textTheme;
  final control = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: textSecondary),
  );
  return base.copyWith(
    textTheme: type.copyWith(
      headlineSmall: type.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleLarge: type.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: type.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodyMedium: type.bodyMedium?.copyWith(height: 1.45),
      bodySmall: type.bodySmall?.copyWith(color: textSecondary, height: 1.4),
      labelLarge: type.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xfff5faf9),
      foregroundColor: textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: brandColor, width: 2),
      ),
      hintStyle: const TextStyle(color: textSecondary),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: scheme.primary,
      selectionColor: scheme.primaryContainer,
      selectionHandleColor: scheme.primary,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: control,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: control,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        side: const BorderSide(color: textSecondary),
        shape: control,
        backgroundColor: Colors.white,
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: Colors.white, shape: control),
    expansionTileTheme: ExpansionTileThemeData(
      backgroundColor: scheme.surface,
      collapsedBackgroundColor: scheme.surface,
      textColor: scheme.onSurface,
      collapsedTextColor: scheme.onSurface,
      iconColor: scheme.primary,
      collapsedIconColor: scheme.onSurfaceVariant,
      tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedAlignment: AlignmentDirectional.centerStart,
      shape: control.copyWith(side: BorderSide(color: scheme.outlineVariant)),
      collapsedShape: control.copyWith(
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.primaryContainer,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.onPrimaryContainer,
      contentTextStyle: type.bodyMedium?.copyWith(color: Colors.white),
      actionTextColor: scheme.primaryContainer,
      shape: control,
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      backgroundColor: scheme.surface,
      indicatorColor: scheme.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 24,
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : textSecondary,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w500,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      selectedColor: scheme.primaryContainer,
      side: const BorderSide(color: textSecondary),
      shape: control,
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
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final style = Theme.of(context).textTheme.headlineSmall;
    final available =
        MediaQuery.sizeOf(context).width -
        (canPop ? 72 : 32) -
        actions.length * 48;
    final titleLayout = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 2,
    )..layout(maxWidth: math.max(0, available));
    final toolbarHeight = math
        .max(64.0, titleLayout.height + 24)
        .ceilToDouble();
    titleLayout.dispose();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          title,
          style: style,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        toolbarHeight: toolbarHeight,
        actions: actions,
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, constraints) {
            final wide = constraints.maxWidth >= 600;
            final minimum = wide ? 24.0 : 16.0;
            final horizontal = math.max(
              minimum,
              (constraints.maxWidth - maxWidth) / 2,
            );
            return ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(horizontal, 24, horizontal, 24),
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
}

class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = 20});

  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: borderColor),
      borderRadius: BorderRadius.circular(14),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: EdgeInsets.all(padding), child: child),
  );
}

enum NoticeTone { info, success, warning, error }

class InlineNotice extends StatelessWidget {
  const InlineNotice(
    this.text, {
    super.key,
    this.tone = NoticeTone.info,
    this.icon,
    this.live = false,
  });

  final String text;
  final NoticeTone tone;
  final IconData? icon;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground, symbol) = switch (tone) {
      NoticeTone.info => (
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        Icons.info_outline,
      ),
      NoticeTone.success => (
        const Color(0xffe8f5e9),
        const Color(0xff166534),
        Icons.check_circle_outline,
      ),
      NoticeTone.warning => (
        const Color(0xfffff4df),
        const Color(0xff92400e),
        Icons.schedule_outlined,
      ),
      NoticeTone.error => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Icons.error_outline,
      ),
    };
    return Semantics(
      liveRegion: live,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon ?? symbol, color: foreground, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: foreground),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

mixin Task<T extends StatefulWidget> on State<T> {
  bool busy = false;
  bool _failed = false;
  String message = '';

  Future<void> run(Future<void> Function() work) async {
    if (busy || !mounted) return;

    setState(() {
      busy = true;
      _failed = false;
      message = '';
    });

    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          message = explain(e);
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget primary(String title, Future<void> Function() fn, {IconData? icon}) =>
      FilledButton(
        onPressed: busy ? null : () => run(fn),
        child: _actionLabel(title, icon),
      );
  Widget action(String text, Future<void> Function() fn, {IconData? icon}) =>
      OutlinedButton(
        onPressed: busy ? null : () => run(fn),
        child: _actionLabel(text, icon),
      );

  List<Widget> get feedback => [
    if (busy) const LinearProgressIndicator(semanticsLabel: 'Memuat'),
    if (message.isNotEmpty)
      InlineNotice(
        message,
        tone: _failed ? NoticeTone.error : NoticeTone.info,
        live: true,
      ),
  ];
}

Widget _actionLabel(String text, IconData? icon) {
  final label = Text(text, textAlign: TextAlign.center);
  if (icon == null) return label;
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 8),
      Flexible(child: label),
    ],
  );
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

Widget heading(String s) => Builder(
  builder: (context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      header: true,
      child: Text(s, style: Theme.of(context).textTheme.titleLarge),
    ),
  ),
);
Future<void> visit(BuildContext context, Widget page) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));
Widget line(
  String title,
  String subtitle, {
  IconData? icon,
  Color? accent,
  VoidCallback? tap,
}) => Builder(
  builder: (context) {
    final type = Theme.of(context).textTheme;
    return Column(
      children: [
        InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          icon,
                          color: accent ?? brandColor,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: type.titleMedium),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            subtitle,
                            style: type.bodyMedium?.copyWith(
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (tap != null) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, color: textSecondary),
                  ],
                ],
              ),
            ),
          ),
        ),
        const Divider(),
      ],
    );
  },
);
Widget select(
  String title,
  Map<String, String> options,
  String value,
  ValueChanged<String> change,
) => _labelled(
  title,
  DropdownButtonFormField<String>(
    itemHeight: null,
    key: ValueKey((title, value)),
    initialValue: options.containsKey(value) ? value : null,
    isExpanded: true,
    decoration: const InputDecoration(),
    items: [
      for (final e in options.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    disabledHint: const Text('Belum ada pilihan'),
    onChanged: options.isEmpty
        ? null
        : (v) {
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
  Iterable<String>? autofillHints,
}) => _InputField(
  key: ValueKey(title),
  title: title,
  change: change,
  initial: initial,
  secret: secret,
  type: type,
  hint: hint,
  autofillHints: autofillHints,
);

Widget _labelled(String title, Widget child) => Builder(
  builder: (context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(title, style: Theme.of(context).textTheme.labelLarge),
        ),
        const SizedBox(height: 8),
        Semantics(label: title, child: child),
      ],
    );
  },
);

class _InputField extends StatefulWidget {
  const _InputField({
    super.key,
    required this.title,
    required this.change,
    required this.initial,
    required this.secret,
    this.type,
    this.hint,
    this.autofillHints,
  });

  final String title;
  final ValueChanged<String> change;
  final String initial;
  final bool secret;
  final TextInputType? type;
  final String? hint;
  final Iterable<String>? autofillHints;

  @override
  State<_InputField> createState() => _InputFieldState();
}

class _InputFieldState extends State<_InputField>
    with AutomaticKeepAliveClientMixin {
  bool revealed = false;

  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _labelled(
      widget.title,
      TextFormField(
        initialValue: widget.initial,
        obscureText: widget.secret && !revealed,
        keyboardType: widget.type,
        autofillHints: widget.autofillHints,
        autocorrect: false,
        enableSuggestions: !widget.secret,
        decoration: InputDecoration(
          hintText: widget.hint,
          suffixIcon: widget.secret
              ? IconButton(
                  tooltip: revealed
                      ? 'Sembunyikan kata sandi'
                      : 'Tampilkan kata sandi',
                  icon: Icon(
                    revealed
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                  onPressed: () => setState(() => revealed = !revealed),
                )
              : null,
        ),
        onChanged: widget.change,
      ),
    );
  }
}
