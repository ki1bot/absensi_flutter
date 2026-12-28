import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'ui.dart';

const activationPath = '/account/complete';
final pendingActivation = ValueNotifier<String?>(null);

String? activationKey(Uri link, {required String trustedHost}) {
  if (link.scheme != 'https' ||
      link.host != trustedHost ||
      link.port != 443 ||
      link.userInfo.isNotEmpty ||
      link.path != activationPath ||
      link.hasQuery ||
      !RegExp(r'^[a-f0-9]{48}$').hasMatch(link.fragment)) {
    return null;
  }
  return link.fragment;
}

class ActivationReceiver extends StatefulWidget {
  const ActivationReceiver({required this.child, super.key});

  final Widget child;

  @override
  State<ActivationReceiver> createState() => _ActivationReceiverState();
}

class _ActivationReceiverState extends State<ActivationReceiver> {
  String? openKey;

  @override
  void initState() {
    super.initState();
    pendingActivation.addListener(openLink);
    openLink();
  }

  @override
  void dispose() {
    pendingActivation.removeListener(openLink);
    super.dispose();
  }

  void openLink() {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final key = pendingActivation.value;
      if (!mounted || key == null) return;
      pendingActivation.value = null;
      if (key == openKey) return;
      openKey = key;
      final navigator = Navigator.of(context);
      navigator.popUntil((route) => route.isFirst);
      await navigator.push<void>(
        MaterialPageRoute(builder: (_) => ActivateAccount(linkKey: key)),
      );
      if (openKey == key) openKey = null;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class ActivateAccount extends StatefulWidget {
  const ActivateAccount({required this.linkKey, super.key});

  final String linkKey;

  @override
  State<ActivateAccount> createState() => _ActivateAccountState();
}

class _ActivateAccountState extends State<ActivateAccount>
    with Task<ActivateAccount> {
  String password = '', confirmation = '';
  String? activatedEmail;

  Future<void> finish() async {
    if (password.length < 10 || password.length > 128) {
      throw const Failure('Gunakan 10–128 karakter untuk kata sandi.');
    }
    if (password != confirmation) {
      throw const Failure('Konfirmasi kata sandi belum cocok.');
    }
    activatedEmail ??=
        (await api('activate', {
              'key': widget.linkKey,
              'password': password,
            }))['email']
            as String;
    await auth.signInWithEmailAndPassword(
      email: activatedEmail!,
      password: password,
    );
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => PageBody('Atur kata sandi', [
    const Text(
      'Tetapkan kata sandi untuk akun yang menerima tautan ini. '
      'Setelah disimpan, Anda akan masuk ke akun tersebut.',
    ),
    Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field('Kata sandi baru', (value) => password = value, secret: true),
          const SizedBox(height: 16),
          field(
            'Ulangi kata sandi',
            (value) => confirmation = value,
            secret: true,
          ),
          for (final widget in feedback)
            Padding(padding: const EdgeInsets.only(top: 12), child: widget),
          const SizedBox(height: 20),
          primary('Simpan dan masuk', finish),
        ],
      ),
    ),
  ], maxWidth: 460);
}
