import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../data/models.dart';
import '../data/store.dart';
import '../picture.dart';
import '../theme.dart';
import '../widgets.dart';
import 'login.dart';
import 'member_form.dart';

/// Your own details: picture, name, email, mobile number, address, city and, for a seller, the shop.
class ProfilePage extends StatefulWidget {
  const ProfilePage(this.store, {super.key});
  final Store store;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> with Busy {
  late final Member me = widget.store.me!;
  late final name = TextEditingController(text: me.name);
  late final email = TextEditingController(text: me.email);
  late final phone = TextEditingController(text: me.phone);
  late final address = TextEditingController(text: me.address);
  late final shop = BusinessFields(me.business);
  late String cityId = me.cityId;
  bool _photoBusy = false; // a picture is being saved: show a small loading sign

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform == TargetPlatform.android) _recoverPicture();
  }

  @override
  void dispose() {
    for (final c in [name, email, phone, address]) {
      c.dispose();
    }
    shop.dispose();
    super.dispose();
  }

  /// Saves the details. A new email is saved only after its code is typed.
  Future<void> _save() => run(() async {
        final s = widget.store;
        await s.updateProfile(name: name.text, phone: phone.text, address: address.text, cityId: cityId);
        if (me.role.needsCheck) await s.updateShop(shop.value);
        final typed = email.text.trim().toLowerCase();
        if (typed.isEmpty || typed == s.me!.email) {
          if (mounted) say(context, 'Your profile is saved.');
          return;
        }
        final sentTo = await s.startEmailChange(typed);
        if (!mounted) return;
        openPage(context, CodePage(s, sentTo, change: true, onDone: (page) async {
          Navigator.of(page).pop();
          if (mounted) say(context, 'Your new email is saved.');
        }));
      });

  /// The choices for the picture. Cancelling the sheet changes nothing.
  void _pictureChoices() {
    final s = widget.store;
    final facebook = s.auth.socialPicture(SocialApp.facebook), google = s.auth.socialPicture(SocialApp.google);
    final hasPicture = (s.me ?? me).avatar.isNotEmpty;
    openSheet(context, (c) {
      Widget row(Widget icon, String text, VoidCallback action) => InkWell(
            onTap: () {
              Navigator.pop(c);
              action();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 58), decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
              child: Row(children: [
                SizedBox(width: 30, child: icon),
                const SizedBox(width: 14),
                Expanded(child: Text(text, style: c.text.titleMedium)),
              ]),
            ),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Your picture', style: c.text.headlineMedium),
        const SizedBox(height: 8),
        row(const Icon(Icons.photo_camera_outlined, size: 24), 'Take a photo', () => _fromPicker(ImageSource.camera)),
        row(const Icon(Icons.photo_library_outlined, size: 24), 'Choose from gallery', () => _fromPicker(ImageSource.gallery)),
        if (facebook != null) row(Image.asset('assets/brands/facebook.png', width: 24, height: 24), 'Use my Facebook photo', () => _fromWeb(facebook)),
        if (google != null) row(Image.asset('assets/brands/google.png', width: 24, height: 24), 'Use my Google photo', () => _fromWeb(google)),
        if (hasPicture)
          row(const Icon(Icons.delete_outline, size: 24), 'Remove picture', () => _savePicture(() async => '', failed: 'The picture could not be removed. Try again.', done: 'Picture removed.')),
      ]);
    });
  }

  /// Camera or gallery. The picker makes the picture small already.
  Future<void> _fromPicker(ImageSource source) async {
    XFile? file;
    try {
      file = await ImagePicker().pickImage(source: source, maxWidth: 240, maxHeight: 240, imageQuality: 70);
    } catch (_) {
      if (mounted) say(context, source == ImageSource.camera ? 'The camera could not be opened. Try again.' : 'The gallery could not be opened. Try again.');
      return;
    }
    final picked = file;
    if (picked == null) return; // cancelled: nothing changes
    await _savePicture(() => _base64Of(picked), failed: 'The picture could not be opened. Try another one.');
  }

  /// Facebook or Google photo: downloaded, made small, and saved like any other picture. Never kept as a link.
  Future<void> _fromWeb(String url) => _savePicture(
        () async => smallPicture(await downloadPicture(url)),
        failed: 'That photo could not be copied. Try again.',
      );

  /// Android can close the app while the camera is open. Then the picture is given back here.
  Future<void> _recoverPicture() async {
    try {
      final lost = await ImagePicker().retrieveLostData();
      final file = lost.file;
      if (lost.exception != null) {
        if (mounted) say(context, 'The picture could not be opened. Try another one.');
        return;
      }
      if (file == null) return;
      await _savePicture(() => _base64Of(file), failed: 'The picture could not be opened. Try another one.');
    } catch (_) {
      // The picker is not available here, so there is nothing to recover.
    }
  }

  /// The size is checked by the Store (in setPhoto), which shows the message.
  Future<String> _base64Of(XFile file) async => base64Encode(await file.readAsBytes());

  /// Runs one picture change, with a loading sign. Says one short message if it fails.
  Future<void> _savePicture(Future<String> Function() make, {required String failed, String done = 'Picture saved.'}) async {
    setState(() => _photoBusy = true);
    try {
      await widget.store.setPhoto(await make());
      if (mounted) say(context, done);
    } on Problem catch (p) {
      if (mounted) say(context, p.message);
    } catch (_) {
      if (mounted) say(context, failed);
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return FormPage(
      title: 'My profile', button: 'Save changes', onSave: busy ? null : _save, error: error,
      children: [
        ListenableBuilder(listenable: s, builder: (context, _) => _picture(context)),
        const SizedBox(height: 22),
        Field('Full name', name),
        Field('Email', email, contact: true),
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text('To change your email, codes go to both emails: one to the new email and one to the old email.', style: context.text.bodySmall),
        ),
        Field('Mobile number', phone, number: true),
        Field('Address', address, lines: 2),
        Choice('City', cityId, [for (final c in s.cities) if (c.open || c.id == cityId) c.id], (id) => s.city(id).name, (v) => setState(() => cityId = v)),
        if (me.role.needsCheck) ...[
          const SizedBox(height: 8),
          Text('Your shop', style: context.text.headlineSmall),
          const SizedBox(height: 6),
          Text('If you change the shop name or the link, the admin checks the shop again. Only the admin sees the location and link.', style: context.text.bodyMedium?.copyWith(color: quiet)),
          const SizedBox(height: 16),
          ...shop.fields(),
        ],
        const SizedBox(height: 8),
        ListenableBuilder(listenable: s, builder: (context, _) => _notifications(context)),
      ],
    );
  }

  /// The round picture. Tapping it or the green pencil opens the choices.
  Widget _picture(BuildContext context) {
    final now = widget.store.me ?? me;
    return Center(
      child: SizedBox(
        width: 128, height: 128,
        child: Stack(clipBehavior: Clip.none, children: [
          InkWell(customBorder: const CircleBorder(), onTap: _photoBusy ? null : _pictureChoices, child: Avatar(now, size: 128)),
          if (_photoBusy)
            const Positioned.fill(
              child: ClipOval(
                child: ColoredBox(
                  color: Color(0x8010211A),
                  child: Center(child: SizedBox.square(dimension: 30, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))),
                ),
              ),
            ),
          Positioned(
            right: 0, bottom: 0,
            child: Material(
              color: accent, shape: const CircleBorder(side: BorderSide(color: Colors.white, width: 3)),
              child: InkWell(
                customBorder: const CircleBorder(), onTap: _photoBusy ? null : _pictureChoices,
                child: const SizedBox(width: 48, height: 48, child: Icon(Icons.edit, color: Colors.white, size: 22)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _notifications(BuildContext context) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Notifications in the app', style: context.text.titleMedium),
            Text('News about orders, shop checks and reports. Shown inside the app only.', style: context.text.bodySmall),
          ]),
        ),
        Switch(value: widget.store.me?.notify ?? true, onChanged: (v) => attempt(context, () => widget.store.setNotify(v))),
      ]);
}
