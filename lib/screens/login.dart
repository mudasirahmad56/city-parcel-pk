import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'auth_page.dart';

/// Shows the member's own pages after login or sign up.
void finishLogin(BuildContext context, VoidCallback onDone) {
  say(context, 'Welcome.');
  Navigator.of(context).popUntil((r) => r.isFirst);
  onDone();
}

/// "Forgot password", step 1: who are you? Then the code page, then [NewPasswordPage].
class ForgotPage extends StatefulWidget {
  const ForgotPage(this.store, this.typed, {super.key, required this.onDone});
  final Store store;
  final String typed; // what the person already wrote on the login page
  final VoidCallback onDone;
  @override
  State<ForgotPage> createState() => _ForgotPageState();
}

class _ForgotPageState extends State<ForgotPage> with Busy {
  late final contact = TextEditingController(text: widget.typed);

  @override
  void dispose() {
    contact.dispose();
    super.dispose();
  }

  Future<void> _send() => run(() async {
        final s = widget.store, sentTo = await s.startReset(contact.text);
        if (!mounted) return;
        openPage(context, CodePage(s, sentTo, onDone: (page) async => Navigator.of(page).pushReplacement(MaterialPageRoute<void>(builder: (_) => NewPasswordPage(s, sentTo, onDone: widget.onDone)))));
      });

  @override
  Widget build(BuildContext context) => AuthPage.titled(context, title: 'Forgot password?', note: 'We send you a code to choose a new one', children: [
        Field(widget.store.contactLabel, contact, contact: true),
        ErrorLine(error),
        FilledButton(onPressed: busy ? null : _send, child: const Text('Send code')),
        const SizedBox(height: 10),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to log in')),
      ]);
}

/// "Forgot password", last step.
class NewPasswordPage extends StatefulWidget {
  const NewPasswordPage(this.store, this.contact, {super.key, required this.onDone});
  final Store store;
  final String contact;
  final VoidCallback onDone;
  @override
  State<NewPasswordPage> createState() => _NewPasswordPageState();
}

class _NewPasswordPageState extends State<NewPasswordPage> with Busy {
  final password = TextEditingController();

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> _save() => run(() async {
        await widget.store.enter(widget.contact, password: password.text);
        if (mounted) finishLogin(context, widget.onDone);
      });

  @override
  Widget build(BuildContext context) => AuthPage.titled(context, title: 'New password', note: 'For ${widget.contact}', children: [
        PasswordField('New password', password, isNew: true, onDone: busy ? null : _save),
        const SizedBox(height: 4),
        ErrorLine(error),
        FilledButton(onPressed: busy ? null : _save, child: const Text('Save and log in')),
      ]);
}

/// Asks for the 6 digit code that was sent to an email or mobile number.
/// [change]: the code proves a new email of a person who is already logged in.
class CodePage extends StatefulWidget {
  const CodePage(this.store, this.contact, {super.key, required this.onDone, this.change = false});
  final Store store;
  final String contact;
  final bool change;
  final Future<void> Function(BuildContext page) onDone; // when the code is right
  @override
  State<CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<CodePage> with Busy {
  final code = TextEditingController();
  Timer? timer;
  int wait = resendSeconds;
  bool _oldStep = false; // online email change: the first code was right, now the code for the old email

  String get contact => widget.contact;
  String get _oldEmail => widget.store.me?.email ?? '';

  @override
  void initState() {
    super.initState();
    _countDown();
  }

  @override
  void dispose() {
    timer?.cancel();
    code.dispose();
    super.dispose();
  }

  void _countDown() {
    timer?.cancel();
    wait = resendSeconds;
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => wait--);
      if (wait < 1) t.cancel();
    });
  }

  Future<void> _confirm() => run(() async {
        final s = widget.store;
        if (!widget.change) {
          await s.confirm(contact, code.text);
        } else if (_oldStep) {
          await s.confirmOldEmail(code.text);
        } else if (!await s.confirmEmailChange(contact, code.text)) {
          // Online: the new email needs one more code, from the old email.
          setState(() => _oldStep = true);
          code.clear();
          _countDown();
          return;
        }
        if (mounted) await widget.onDone(context);
      });

  /// In the second step this starts again from the new email.
  Future<void> _sendAgain() => run(() async {
        await widget.store.auth.sendAgain(contact);
        setState(() => _oldStep = false);
        code.clear();
        _countDown();
      });

  @override
  Widget build(BuildContext context) {
    final demoCode = widget.store.auth.demoCode;
    return AuthPage.titled(
      context, title: _oldStep ? 'Enter the second code' : 'Enter the code', note: _oldStep ? 'Sent to $_oldEmail' : 'Sent to $contact',
      children: [
        CodeBoxes(code, onChanged: (v) {
          setState(() => error = null);
          if (v.length == 6) _confirm();
        }),
        const SizedBox(height: 20),
        ErrorLine(error),
        FilledButton(onPressed: busy ? null : _confirm, child: const Text('Verify')),
        const SizedBox(height: 18),
        if (demoCode == null) Text('The code can take a minute. Look in the spam folder too.', textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: quiet)),
        if (demoCode != null)
          Container(
            padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(14)),
            child: Row(children: [
              const Icon(Icons.info_outline, size: 22),
              const SizedBox(width: 12),
              Expanded(child: Text('This is a demo, so no message is sent.\nYour code is $demoCode', style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
            ]),
          ),
        const SizedBox(height: 10),
        TextButton(onPressed: wait > 0 || busy ? null : _sendAgain, child: Text(wait > 0 ? 'Send a new code in $wait s' : 'Send a new code')),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(contact.contains('@') ? 'Change email' : 'Change number')),
      ],
    );
  }
}

/// Six boxes over one text field, so pasting and automatic SMS codes work.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes(this.controller, {super.key, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 62,
        child: Stack(children: [
          ExcludeSemantics(
            child: ListenableBuilder(
              listenable: Listenable.merge([widget.controller, focus]),
              builder: (context, _) {
                final typed = widget.controller.text;
                return Row(children: [
                  for (var n = 0; n < 6; n++) ...[
                    if (n > 0) const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        height: 62, alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: focus.hasFocus && n == typed.length.clamp(0, 5) ? Border.all(color: accent, width: 2) : Border.all(color: const Color(0xFFC5CDC5)),
                        ),
                        child: Text(n < typed.length ? typed[n] : '', style: context.text.headlineMedium),
                      ),
                    ),
                  ],
                ]);
              },
            ),
          ),
          Positioned.fill(
            child: Semantics(
              label: 'Code',
              child: TextField(
                controller: widget.controller, focusNode: focus, autofocus: true, onChanged: widget.onChanged,
                keyboardType: TextInputType.number, autofillHints: const [AutofillHints.oneTimeCode], showCursor: false, enableInteractiveSelection: false,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                style: const TextStyle(color: Colors.transparent),
                decoration: const InputDecoration(filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
              ),
            ),
          ),
        ]),
      );
}

/// Google and Facebook buttons, one under the other, with the text in the middle.
/// Online they open the browser. If that login is off, the app says so in one line.
class SocialButtons extends StatelessWidget {
  const SocialButtons(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final app in SocialApp.values) ...[
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 54)),
            onPressed: () => attempt(context, () => store.startOAuth(app)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Image.asset('assets/brands/${app.name}.png', width: 24, height: 24, excludeFromSemantics: true),
              const SizedBox(width: 12),
              Flexible(child: Text('Continue with ${app.label}', overflow: TextOverflow.ellipsis)),
            ]),
          ),
          const SizedBox(height: 12),
        ],
      ]);
}

/// A thin line with a word in the middle.
class OrLine extends StatelessWidget {
  const OrLine(this.word, {super.key});
  final String word;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Row(children: [
          const Expanded(child: Divider()),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(word, style: context.text.bodySmall)),
          const Expanded(child: Divider()),
        ]),
      );
}
