import '../config.dart';

typedef Json = Map<String, dynamic>;

class City {
  City({required this.id, required this.name, this.urdu = '', this.open = true});
  City.fromRow(Json r) : this(id: r['id'], name: r['name'], urdu: r['urdu'], open: r['open']);

  final String id, name, urdu;
  bool open;

  Json toRow() => {'id': id, 'name': name, 'urdu': urdu, 'open': open};
}

/// What a seller tells the admin, so the admin can check the business is real.
class Business {
  const Business({required this.name, required this.about, required this.location, required this.link});
  Business.fromRow(Json r) : this(name: r['name'], about: r['about'], location: r['location'], link: r['link']);

  final String name, about, location, link; // link: website, Facebook, Instagram and so on

  Json toRow() => {'name': name, 'about': about, 'location': location, 'link': link};
}

enum Check { waiting, verified, refused }

class Member {
  Member({
    required this.id, required this.name, this.phone = '', this.email = '', required this.role, required this.cityId,
    this.active = true, this.business, this.check = Check.verified, this.address = '', this.avatar = '', this.notify = true,
  });
  Member.fromRow(Json r)
      : this(
          id: r['id'], name: r['name'], phone: r['phone'] ?? '', email: r['email'] ?? '', role: Role.values.byName(r['role']), cityId: r['cityId'], active: r['active'],
          business: r['business'] == null ? null : Business.fromRow(Json.from(r['business'])), check: Check.values.byName(r['check']),
          address: r['address'] ?? '', avatar: r['avatar'] ?? '', notify: r['notify'] ?? true,
        );

  final String id;
  String name, cityId, address, avatar; // avatar: a small JPEG as base64 text, or empty
  String phone, email; // people can have both; the login is the email, or the number when there is no email
  final Role role;
  bool active, notify; // notify: false means no notices for this person
  Business? business;
  Check check;

  /// The name buyers see.
  String get shopName => business?.name ?? name;

  /// The login name: the email, or the mobile number when there is no email.
  String get contact => email.isEmpty ? phone : email;
  bool get canSellNow => active && check == Check.verified;

  Json toRow() => {
        'id': id, 'name': name, 'phone': phone, 'email': email, 'role': role.name, 'cityId': cityId, 'active': active,
        'business': business?.toRow(), 'check': check.name, 'address': address, 'avatar': avatar, 'notify': notify,
      };
}

/// A message in the app for one person, for example "New order". Online the database writes it.
class Notice {
  Notice({required this.id, required this.memberId, required this.text, this.read = false, this.at = 0});
  Notice.fromRow(Json r) : this(id: r['id'], memberId: r['memberId'], text: r['text'], read: r['read'] ?? false, at: r['at'] ?? 0);

  final String id, memberId, text;
  final int at; // when it was written, in milliseconds
  bool read;

  Json toRow() => {'id': id, 'memberId': memberId, 'text': text, 'read': read, 'at': at};
}

enum ItemStatus {
  live('On sale'),
  sold('Sold'),
  back('Back with seller'),
  removed('Removed by admin');

  const ItemStatus(this.label);
  final String label;
}

/// The kind of an admin removal. It decides where the parcel goes (same as private.removal_kind in supabase/setup.sql).
/// custody: the parcel goes to rejected, so a new document and admin approval are needed before it can be listed again.
/// conduct and listing: the parcel goes back to authorized, with no new document.
enum RemovalKind {
  custody,
  conduct,
  listing;

  /// The kind of a report reason (the lists are in lib/config.dart). Null for any other text.
  static RemovalKind? ofReason(String reason) => custodyReasons.contains(reason)
      ? custody
      : conductReasons.contains(reason)
          ? conduct
          : listingReasons.contains(reason)
              ? listing
              : null;
}

class Item {
  Item({
    required this.id, required this.sellerId, required this.cityId, required this.title, required this.category,
    required this.condition, required this.oldPrice, required this.newPrice, this.photo = '', this.status = ItemStatus.live, this.liveAt = 0,
    this.parcelId,
  });
  Item.fromRow(Json r)
      : this(
          id: r['id'], sellerId: r['sellerId'], cityId: r['cityId'], title: r['title'], category: r['category'], condition: r['condition'],
          oldPrice: r['oldPrice'], newPrice: r['newPrice'], photo: r['photo'], status: ItemStatus.values.byName(r['status']), liveAt: r['liveAt'],
          parcelId: r['parcelId'] == '' ? null : r['parcelId'],
        );

  final String id, sellerId, cityId, title, category, condition;
  final String photo; // a small JPEG as base64 text, 'asset:name' for a sample picture, a web address, or empty
  final int oldPrice, newPrice;
  ItemStatus status;
  int liveAt; // when it went on sale, in milliseconds
  final String? parcelId; // null for ordinary stock. Set once, when the listing is made from a parcel

  int get saving => oldPrice - newPrice;
  int get percentOff => ((oldPrice - newPrice) * 100 / oldPrice).round();

  /// True when the 3 days on sale are over. The same test as over() in supabase/setup.sql.
  bool expiredAt(int nowMs) => liveAt <= nowMs - holdDays * Duration.millisecondsPerDay;

  /// The rule for putting an item on sale again. Same as sell_again in supabase/setup.sql, apart from the
  /// seller and the city checks, which are in Store.sellAgain: back, or live with the days over.
  bool canSellAgainAt(int nowMs) => status == ItemStatus.back || (status == ItemStatus.live && expiredAt(nowMs));

  Json toRow() => {
        'id': id, 'sellerId': sellerId, 'cityId': cityId, 'title': title, 'category': category, 'condition': condition,
        'oldPrice': oldPrice, 'newPrice': newPrice, 'photo': photo, 'status': status.name, 'liveAt': liveAt, 'parcelId': parcelId ?? '',

      };
}

/// Where a parcel comes from. The wire value is the text the database uses.
enum ParcelSource {
  codReturn('cod_return', 'Refused or returned COD parcel'),
  inventory('inventory', 'My own stock');

  const ParcelSource(this.wire, this.label);
  final String wire, label;
  static ParcelSource at(String wire) => values.firstWhere((s) => s.wire == wire);
}

/// The states of a parcel. The wire value is the text the database uses. Only the allowed moves are in
/// Store.parcelMoves and in private.parcel_go in supabase/setup.sql.
enum ParcelState {
  registered('registered', 'Registered'),
  awaitingEvidence('awaiting_evidence', 'Waiting for documents'),
  underReview('under_review', 'Under admin review'),
  authorized('authorized', 'Approved for sale'),
  rejected('rejected', 'Rejected'),
  listed('listed', 'On sale'),
  sold('sold', 'Sold'),
  returnedToSeller('returned_to_seller', 'Returned to you');

  const ParcelState(this.wire, this.label);
  final String wire, label;
  static ParcelState at(String wire) => values.firstWhere((s) => s.wire == wire);
}

class Parcel {
  Parcel({
    required this.id, required this.sellerId, required this.source, required this.title, required this.courier,
    required this.trackingRef, required this.cityId, required this.status, this.at = 0, this.declaredAt = 0, this.declaredTerms = '',
  });
  Parcel.fromRow(Json r)
      : this(
          id: r['id'], sellerId: r['sellerId'], source: ParcelSource.at(r['source']), title: r['title'], courier: r['courier'] ?? '',
          trackingRef: r['trackingRef'] ?? '', cityId: r['cityId'], status: ParcelState.at(r['status']), at: r['at'] ?? 0,
          declaredAt: r['declaredAt'] ?? 0, declaredTerms: r['declaredTerms'] ?? '',
        );

  final String id, sellerId, cityId;
  final ParcelSource source;
  String title, courier, trackingRef; // trackingRef is private: only the seller and the admin see it
  ParcelState status;
  final int at; // when it was registered, in milliseconds
  final int declaredAt; // when the seller confirmed own stock (ordinary stock only). 0 for a COD parcel
  final String declaredTerms; // the Terms version that was accepted with that confirmation. Empty for a COD parcel

  Json toRow() => {
        'id': id, 'sellerId': sellerId, 'source': source.wire, 'title': title, 'courier': courier, 'trackingRef': trackingRef,
        'cityId': cityId, 'status': status.wire, 'at': at, 'declaredAt': declaredAt, 'declaredTerms': declaredTerms,
      };
}

/// One step in the history of a parcel. Never changed or deleted.
class ParcelEvent {
  ParcelEvent({required this.id, required this.parcelId, required this.from, required this.to, required this.note, required this.at});
  ParcelEvent.fromRow(Json r)
      : this(id: r['id'], parcelId: r['parcelId'], from: r['from'], to: ParcelState.at(r['to']), note: r['note'] ?? '', at: r['at'] ?? 0);

  final String id, parcelId, from, note;
  final ParcelState to;
  final int at; // in milliseconds

  Json toRow() => {'id': id, 'parcelId': parcelId, 'from': from, 'to': to.wire, 'note': note, 'at': at};
}

/// What a document proves. A courier refusal or failed delivery notice is not a kind: it never allows resale on its own.
/// courierRelease: the courier released or redirected the parcel to the seller. parcelPhoto: the seller has the parcel, with its label.
enum EvidenceKind {
  courierRelease('courier_release', 'Courier release or redirection letter'),
  parcelPhoto('parcel_photo', 'Photo of the parcel with its label');

  const EvidenceKind(this.wire, this.label);
  final String wire, label;
  static EvidenceKind at(String wire) => values.firstWhere((k) => k.wire == wire);
}

enum ReviewStatus { pending, approved, rejected }

/// A document or photo that a seller sends for a parcel. Only the seller and the admin see it.
class ParcelEvidence {
  ParcelEvidence({
    required this.id, required this.parcelId, required this.uploaderId, required this.kind, required this.file,
    this.review = ReviewStatus.pending, this.reviewNote = '', this.at = 0,
  });
  ParcelEvidence.fromRow(Json r)
      : this(
          id: r['id'], parcelId: r['parcelId'], uploaderId: r['uploaderId'], kind: EvidenceKind.at(r['kind']), file: r['file'],
          review: ReviewStatus.values.byName(r['review']), reviewNote: r['reviewNote'] ?? '', at: r['at'] ?? 0,
        );

  final String id, parcelId, uploaderId, file; // file: a small picture as base64 text (demo), or a place in Storage (online)
  final EvidenceKind kind;
  ReviewStatus review;
  String reviewNote;
  final int at;

  Json toRow() => {
        'id': id, 'parcelId': parcelId, 'uploaderId': uploaderId, 'kind': kind.wire, 'file': file,
        'review': review.name, 'reviewNote': reviewNote, 'at': at,
      };
}

enum OrderStatus {
  ordered('New order'),
  accepted('Accepted'),
  sent('Sent'),
  delivered('Delivered'),
  returned('Returned'),
  cancelled('Cancelled');

  const OrderStatus(this.label);
  final String label;

  /// Which status can come after this one.
  List<OrderStatus> get next => switch (this) {
        ordered => [accepted, cancelled],
        accepted => [sent, cancelled],
        sent => [delivered, returned],
        _ => [],
      };
}

class Order {
  Order({required this.id, required this.itemId, required this.buyerId, required this.buyerName, this.phone = '', required this.address, required this.price, required this.fee, this.status = OrderStatus.ordered});
  Order.fromRow(Json r)
      : this(
          id: r['id'], itemId: r['itemId'], buyerId: r['buyerId'], buyerName: r['buyerName'] ?? '', phone: r['phone'] ?? '', address: r['address'], price: r['price'], fee: r['fee'],
          status: OrderStatus.values.byName(r['status']),
        );

  final String id, itemId, buyerId, buyerName, address;
  final String phone; // the seller calls it for the delivery
  final int price, fee;
  OrderStatus status;

  Json toRow() => {'id': id, 'itemId': itemId, 'buyerId': buyerId, 'buyerName': buyerName, 'phone': phone, 'address': address, 'price': price, 'fee': fee, 'status': status.name};
}

/// A buyer's complaint about an item. The admin looks only at these.
class Report {
  Report({required this.id, required this.itemId, required this.memberId, required this.reason, this.done = false});
  Report.fromRow(Json r) : this(id: r['id'], itemId: r['itemId'], memberId: r['memberId'], reason: r['reason'], done: r['done']);

  final String id, itemId, memberId, reason;
  bool done;

  Json toRow() => {'id': id, 'itemId': itemId, 'memberId': memberId, 'reason': reason, 'done': done};
}
