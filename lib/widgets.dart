import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'config.dart';
import 'data/models.dart';
import 'data/store.dart';
import 'theme.dart';

/// The space does not break, so the price stays on one line.
String rupees(int n) => 'Rs\u00A0${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')}';

extension Styles on BuildContext {
  TextTheme get text => Theme.of(this).textTheme;
}

void say(BuildContext context, String message) => ScaffoldMessenger.of(context)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(message)));

const _tryAgain = 'That did not work. Check your internet and try again.';
bool _working = false;

/// Runs an action and shows a short message. Returns true if it worked.
/// A second tap does nothing while the first one is still running.
Future<bool> attempt(BuildContext context, Future<void> Function() action, [String? done]) async {
  if (_working) return false;
  _working = true;
  final bar = ScaffoldMessenger.of(context); // the page can be gone after the action
  var message = done, ok = true;
  try {
    await action();
  } on Problem catch (p) {
    (message, ok) = (p.message, false);
  } catch (_) {
    (message, ok) = (_tryAgain, false);
  } finally {
    _working = false;
  }
  if (message != null) {
    bar
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
  return ok;
}

/// For pages with one main action: turns the button off while it runs, and keeps the error text.
mixin Busy<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on Problem catch (p) {
      error = p.message;
    } catch (_) {
      error = _tryAgain;
    }
    if (mounted) setState(() => busy = false);
  }
}

void openPage(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// Opens a small panel from the bottom of the screen.
Future<void> openSheet(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet(
      context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, backgroundColor: Colors.white,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (c) => SingleChildScrollView(padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewInsetsOf(c).bottom), child: builder(c)),
    );

/// A main page: scrolls, and does not get too wide on a computer.
class PageList extends StatelessWidget {
  const PageList({super.key, required this.children, this.width = 720});
  final List<Widget> children;
  final double width;
  @override
  Widget build(BuildContext context) {
    final side = ((MediaQuery.sizeOf(context).width - width) / 2).clamp(20.0, 600.0);
    return ListView(padding: EdgeInsets.fromLTRB(side, MediaQuery.paddingOf(context).top + 20, side, 110), children: children);
  }
}

/// A page with a form and one main button that stays at the bottom.
class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, this.note, required this.children, required this.button, required this.onSave, this.error});
  final String title, button;
  final String? note, error;
  final List<Widget> children;
  final VoidCallback? onSave; // null while busy

  @override
  Widget build(BuildContext context) {
    final side = ((MediaQuery.sizeOf(context).width - 520) / 2).clamp(20.0, 600.0);
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
      body: ListView(padding: EdgeInsets.fromLTRB(side, 4, side, 24), children: [
        Text(title, style: context.text.headlineMedium),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note!, style: context.text.bodyLarge?.copyWith(color: quiet))),
        const SizedBox(height: 22),
        ...children,
      ]),
      bottomNavigationBar: BottomBar(
        side: side,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [ErrorLine(error), FilledButton(onPressed: onSave, child: Text(button))]),
      ),
    );
  }
}

class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.child, this.side = 20});
  final Widget child;
  final double side;
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: line))),
        padding: EdgeInsets.fromLTRB(side, 12, side, 12 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom),
        child: child,
      );
}

class ErrorLine extends StatelessWidget {
  const ErrorLine(this.error, {super.key});
  final String? error;
  @override
  Widget build(BuildContext context) => error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(error!, style: context.text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w700)),
        );
}

/// The item photo on a soft ground. White photo backgrounds blend into it.
class ItemPicture extends StatelessWidget {
  const ItemPicture(this.photo, {super.key, this.ground = tile, this.radius = 16, this.pad = 0});
  final String photo;
  final Color ground;
  final double radius, pad;

  @override
  Widget build(BuildContext context) {
    final sample = photo.startsWith('asset:');
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: ground,
        child: SizedBox.expand(
          child: photo.isEmpty
              ? const Icon(Icons.inventory_2_outlined, size: 32, color: quiet)
              : sample
                  ? Padding(
                      padding: EdgeInsets.all(pad),
                      child: Image.asset('assets/products/${photo.substring(6)}.jpg', fit: BoxFit.contain, color: ground, colorBlendMode: BlendMode.multiply),
                    )
                  : photo.startsWith('http')
                      ? Image.network(photo, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => const Icon(Icons.inventory_2_outlined, size: 32, color: quiet))
                      : Image.memory(base64Decode(photo), fit: BoxFit.cover, gaplessPlayback: true),
        ),
      ),
    );
  }
}

class Prices extends StatelessWidget {
  const Prices(this.item, {super.key, this.size = 17});
  final Item item;
  final double size;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(rupees(item.newPrice), style: context.text.titleMedium?.copyWith(fontSize: size, fontWeight: FontWeight.w800, letterSpacing: -.3)),
        Text(rupees(item.oldPrice), style: context.text.bodySmall?.copyWith(fontSize: 13 + (size - 17) * .25, decoration: TextDecoration.lineThrough)),
      ]);
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color = ink, this.soft = false, this.icon});
  final String label;
  final Color color;
  final bool soft;
  final IconData? icon;
  Color get front => soft ? color : (color == sun ? ink : Colors.white);

  Tag.item(ItemStatus s, {super.key})
      : label = s.label, soft = true, icon = null,
        color = switch (s) { ItemStatus.live => good, ItemStatus.back || ItemStatus.removed => warn, _ => quiet };
  Tag.order(OrderStatus s, {super.key})
      : label = s.label, soft = true, icon = null,
        color = switch (s) { OrderStatus.delivered => good, OrderStatus.ordered => accent, OrderStatus.returned || OrderStatus.cancelled => quiet, _ => ink };

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: soft ? color.withValues(alpha: .1) : color, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 15, color: front), const SizedBox(width: 4)],
          Text(label, style: context.text.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w700, color: front)),
        ]),
      );
}

/// A round badge with the first letter of a name.
class Initial extends StatelessWidget {
  const Initial(this.name, {super.key, this.size = 46});
  final String name;
  final double size;
  static const _grounds = [Color(0xFFCDE7D7), Color(0xFFFFE6A8), Color(0xFFDDE3EE), Color(0xFFE6E2D3), Color(0xFFD3E6E6)];
  @override
  Widget build(BuildContext context) => Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: BoxDecoration(color: _grounds[name.codeUnits.fold(0, (a, b) => a + b) % _grounds.length], shape: BoxShape.circle),
        child: Text(name.characters.first.toUpperCase(), style: context.text.titleMedium?.copyWith(fontSize: size * .4, fontWeight: FontWeight.w800)),
      );
}

/// The picture of a person, or the first letter when there is no picture.
class Avatar extends StatelessWidget {
  const Avatar(this.member, {super.key, this.size = 46});
  final Member member;
  final double size;
  @override
  Widget build(BuildContext context) => member.avatar.isEmpty
      ? Initial(member.shopName, size: size)
      : ClipOval(child: SizedBox.square(dimension: size, child: Image.memory(base64Decode(member.avatar), fit: BoxFit.cover, gaplessPlayback: true)));
}

/// A white card with a thin edge.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.pad = 16});
  final Widget child;
  final double pad;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14), padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: line)),
        child: child,
      );
}

/// A label on the left and its value on the right.
class Fact extends StatelessWidget {
  const Fact(this.label, this.value, {super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(label, style: context.text.bodyMedium?.copyWith(color: quiet))),
          Expanded(child: Text(value, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Two buttons next to each other.
class TwoButtons extends StatelessWidget {
  const TwoButtons({super.key, this.main, this.onMain, this.other, this.onOther});
  final String? main, other;
  final VoidCallback? onMain, onOther;
  static const _small = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(48, 48)), padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)), textStyle: WidgetStatePropertyAll(TextStyle(fontFamily: 'Manrope', fontSize: 15, fontWeight: FontWeight.w700)));
  @override
  Widget build(BuildContext context) => Row(children: [
        if (other != null) Expanded(child: OutlinedButton(style: _small, onPressed: onOther, child: Text(other!))),
        if (main != null && other != null) const SizedBox(width: 10),
        if (main != null) Expanded(child: FilledButton(style: _small, onPressed: onMain, child: Text(main!))),
      ]);
}

/// Switches between two or more lists.
class Tabs extends StatelessWidget {
  const Tabs(this.names, this.at, this.onPick, {super.key});
  final List<String> names;
  final int at;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4), margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          for (final (n, name) in names.indexed)
            Expanded(
              child: Semantics(
                button: true, selected: n == at,
                child: InkWell(
                  onTap: () => onPick(n), borderRadius: BorderRadius.circular(11),
                  child: Container(
                    height: 44, alignment: Alignment.center,
                    decoration: BoxDecoration(color: n == at ? Colors.white : null, borderRadius: BorderRadius.circular(11), border: n == at ? Border.all(color: line) : null),
                    child: Text(name, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: n == at ? ink : quiet)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.title, this.note, {super.key, this.icon = Icons.inventory_2_outlined});
  final String title, note;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 16),
        child: Column(children: [
          Container(width: 76, height: 76, decoration: const BoxDecoration(color: tile, shape: BoxShape.circle), child: Icon(icon, size: 32, color: ink)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Text(note, textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: quiet)),
        ]),
      );
}

/// A box with its name inside. The name moves up when the person types.
class Field extends StatelessWidget {
  const Field(this.label, this.controller, {super.key, this.number = false, this.contact = false, this.lines = 1});
  final String label;
  final TextEditingController controller;
  final bool number, contact; // contact: an email or a mobile number
  final int lines;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: controller, maxLines: lines, autocorrect: !contact, style: context.text.bodyLarge,
          keyboardType: number ? TextInputType.number : contact ? TextInputType.emailAddress : null,
          autofillHints: contact ? const [AutofillHints.username] : null,
          decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
        ),
      );
}

/// Hides the letters. The eye button shows them.
class PasswordField extends StatefulWidget {
  const PasswordField(this.label, this.controller, {super.key, this.isNew = false, this.onDone});
  final String label;
  final TextEditingController controller;
  final bool isNew; // choosing a password, not typing an old one
  final VoidCallback? onDone;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool hidden = true;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: widget.controller, obscureText: hidden, autocorrect: false, enableSuggestions: false, style: context.text.bodyLarge,
          autofillHints: [widget.isNew ? AutofillHints.newPassword : AutofillHints.password],
          onSubmitted: (_) => widget.onDone?.call(),
          decoration: InputDecoration(
            labelText: widget.label, helperText: widget.isNew ? '$passwordLength letters or numbers, or more' : null,
            suffixIcon: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: IconButton(
                tooltip: hidden ? 'Show password' : 'Hide password', color: quiet,
                icon: Icon(hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                onPressed: () => setState(() => hidden = !hidden),
              ),
            ),
          ),
        ),
      );
}

class Choice<T> extends StatelessWidget {
  const Choice(this.label, this.value, this.options, this.name, this.onPick, {super.key});
  final String label;
  final T? value;
  final List<T> options;
  final String Function(T) name;
  final ValueChanged<T> onPick;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: DropdownButtonFormField<T>(
          initialValue: value, isExpanded: true, style: context.text.bodyLarge, borderRadius: BorderRadius.circular(14), dropdownColor: Colors.white,
          icon: const Icon(Icons.keyboard_arrow_down), decoration: InputDecoration(labelText: label),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(name(o)))],
          onChanged: (v) => v == null ? null : onPick(v),
        ),
      );
}

/// Choices shown as small boxes, for short lists.
class Pills extends StatelessWidget {
  const Pills(this.label, this.value, this.options, this.onPick, {super.key});
  final String label, value;
  final List<String> options;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in options)
            ChoiceChip(
              label: Text(o), selected: o == value, showCheckmark: false, onSelected: (_) => onPick(o),
              backgroundColor: Colors.white, selectedColor: ink, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
              side: BorderSide(color: o == value ? ink : const Color(0xFFC5CDC5)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              labelStyle: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600, color: o == value ? Colors.white : ink),
            ),
        ]),
        const SizedBox(height: 18),
      ]);
}

/// A tick box with a sentence. The seller's own-stock declaration uses it. Ticking it is a promise, not proof.
class Agree extends StatelessWidget {
  const Agree({super.key, required this.value, required this.onChanged, required this.text});
  final bool value;
  final ValueChanged<bool> onChanged;
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        checked: value,
        child: InkWell(
          onTap: () => onChanged(!value),
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
              const SizedBox(width: 6),
              Expanded(child: Padding(padding: const EdgeInsets.only(top: 12, bottom: 8), child: Text(text, style: context.text.bodyMedium))),
            ]),
          ),
        ),
      );
}
