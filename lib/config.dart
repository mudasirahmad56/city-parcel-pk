// The easy things to change are all in this file.

const appName = 'City Parcel PK';
const appVersion = '1.0.0'; // keep the same as the version in pubspec.yaml
/// The online database. Both are in the Supabase project, under Project Settings, API Keys.
/// While they are empty, the app is a demo that keeps everything on one device.
/// Only the "publishable" key belongs here. Never the secret key.
const supabaseUrl = 'https://zkzhxocziibptorsfwqt.supabase.co';
const supabaseKey = 'sb_publishable_BnHLpAR2V2Rf8Fis4wIJ7g_r9vNgVc9';

const oauthRedirect = 'cityparcelpk://login'; // also in AndroidManifest.xml and Info.plist, and in the Supabase redirect list
const feePercent = 10; // our fee on each delivered order
const holdDays = 3; // days a parcel stays on sale before it goes back
// Online, change these two in supabase/setup.sql as well (part 1), and run it again.

/// Cities that every installation starts with, with the name in Urdu.
/// The admin can add more in the app. A city added here also appears on phones that already have the app.
const starterCities = {'Karachi': 'کراچی', 'Lahore': 'لاہور', 'Islamabad': 'اسلام آباد', 'Peshawar': 'پشاور'};

/// Item types with a picture from assets/products. To add one, add a line here.
const categoryPictures = {
  'Shoes': 'running_shoes',
  'Bags': 'handbag',
  'Electronics': 'headphones',
  'Home': 'lamp',
  'Clothes': 'scarf',
  'Watches': 'watch',
  'Other': 'suitcase',
};
final categories = categoryPictures.keys.toList();
const conditions = ['Sealed, never opened', 'Opened, not used', 'Small damage'];

/// What a member is allowed to do.
enum Can { buy, sell, manage }

/// Member types. To add a new one (for example a courier), add one line here.
/// selfJoin: people can sign up for it themselves.
/// needsCheck: gives business details, and the admin verifies them once.
enum Role {
  buyer('Buyer', {Can.buy}, selfJoin: true, needsCheck: false),
  seller('Seller', {Can.sell}, selfJoin: true, needsCheck: true),
  admin('Admin', {Can.manage}, selfJoin: false, needsCheck: false);

  const Role(this.label, this.can, {required this.selfJoin, required this.needsCheck});
  final String label;
  final Set<Can> can;
  final bool selfJoin, needsCheck;
}

/// Other apps people can log in with. The picture is assets/brands, with the same name.
/// Not connected yet: the app says so and does not log anyone in.
enum SocialApp {
  google('Google'),
  facebook('Facebook');

  const SocialApp(this.label);
  final String label;
}

const passwordLength = 8; // the shortest password
const codeMinutes = 10; // how long a login code works
const codeTries = 5; // wrong codes before a new one is needed
const resendSeconds = 60; // wait before sending another code

/// Picture size limits, in bytes, before the picture is made into text. The Store checks them, and the screens use these same numbers.
const itemPhotoBytes = 400000; // the photo of a refused parcel
const profilePhotoBytes = 100000; // a profile picture, also a Facebook or Google one made small
const parcelEvidenceBytes = 400000; // a document or photo that a seller sends for a parcel (private, admin only)

/// The sample photos need this credit. It is shown at the bottom of the Help page. Remove it only together with the photos.
const photoCredit = 'Sample product photos: Amazon Berkeley Objects dataset, credit Amazon.com, CC BY 4.0, '
    'creativecommons.org/licenses/by/4.0. Cropped and resized.';
