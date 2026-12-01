// The shapes of the demo API (shared/model.ts). Each class reads a JSON
// map from the workspace snapshot. All records are synthetic.
typedef Json = Map<String, dynamic>;

List<T> _list<T>(Object? value, T Function(Json) make) =>
    (value as List? ?? const []).map((e) => make(e as Json)).toList();

class User {
  User(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get name => json['name'] as String;
  String get role => json['role'] as String;
  String get initials => json['initials'] as String? ?? '';
  String get email => json['email'] as String? ?? '';
  bool get office => role != 'driver';
  String get firstName => name.split(' ').first;
}

class Customer {
  Customer(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get name => json['name'] as String;
  String get contact => json['contact'] as String? ?? '';
  String get email => json['email'] as String? ?? '';
  String get phone => json['phone'] as String? ?? '';
  String get address => json['address'] as String? ?? '';
  double get lat => (json['lat'] as num).toDouble();
  double get lng => (json['lng'] as num).toDouble();
  String get notes => json['notes'] as String? ?? '';
}

class Vehicle {
  Vehicle(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get name => json['name'] as String;
  String get plate => json['plate'] as String? ?? '';
  String get capacity => json['capacity'] as String? ?? '';
  String get status => json['status'] as String;
}

class Asset {
  Asset(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get size => json['size'] as String;
  String get status => json['status'] as String;
  String? get customerId => json['customerId'] as String?;
}

class RoutePlan {
  RoutePlan(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get name => json['name'] as String;
  String get driverId => json['driverId'] as String;
  String get vehicleId => json['vehicleId'] as String;
  List<String> get orderIds => (json['orderIds'] as List).cast<String>();
  String get color => json['color'] as String? ?? '#205b46';
}

class Photo {
  Photo(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get kind => json['kind'] as String;
  String get uri => json['uri'] as String;
  bool get verified => json['verified'] as bool? ?? false;
}

class Order {
  Order(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get customerId => json['customerId'] as String;
  String get type => json['type'] as String;
  String get size => json['size'] as String;
  String get date => json['date'] as String;
  String get window => json['window'] as String? ?? '';
  String get priority => json['priority'] as String? ?? 'normal';
  String get status => json['status'] as String;
  String? get routeId => json['routeId'] as String?;
  String? get driverId => json['driverId'] as String?;
  String? get assetId => json['assetId'] as String?;
  String get notes => json['notes'] as String? ?? '';
  bool get containerConfirmed => json['containerConfirmed'] as bool? ?? false;
  List<Photo> get photos => _list(json['photos'], Photo.new);
  double? get weightTons => (json['weightTons'] as num?)?.toDouble();
  String? get dumpSite => json['dumpSite'] as String?;
  String? get completionNote => json['completionNote'] as String?;
  String? get completedAt => json['completedAt'] as String?;
  int get priceCents => (json['priceCents'] as num? ?? 0).toInt();
}

class Break {
  Break(this.json);
  final Json json;
  String get startedAt => json['startedAt'] as String;
  String? get endedAt => json['endedAt'] as String?;
}

class Shift {
  Shift(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get userId => json['userId'] as String;
  String get vehicleId => json['vehicleId'] as String;
  String get startedAt => json['startedAt'] as String;
  String? get endedAt => json['endedAt'] as String?;
  List<Break> get breaks => _list(json['breaks'], Break.new);
  bool get onBreak => breaks.any((b) => b.endedAt == null);
}

class Inspection {
  Inspection(this.json);
  final Json json;
  String get userId => json['userId'] as String;
  String get vehicleId => json['vehicleId'] as String;
  String get createdAt => json['createdAt'] as String;
  bool get safe => json['safe'] as bool? ?? false;
}

class Invoice {
  Invoice(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get orderId => json['orderId'] as String;
  String get customerId => json['customerId'] as String;
  int get amountCents => (json['amountCents'] as num).toInt();
  int get paidCents => (json['paidCents'] as num).toInt();
  int get balanceCents => amountCents - paidCents;
  String get status => json['status'] as String;
}

class Payment {
  Payment(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get invoiceId => json['invoiceId'] as String;
  int get amountCents => (json['amountCents'] as num).toInt();
  String get method => json['method'] as String;
  String get createdAt => json['createdAt'] as String;
}

class Message {
  Message(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get channel => json['channel'] as String;
  String get authorId => json['authorId'] as String;
  String get text => json['text'] as String;
  String get createdAt => json['createdAt'] as String;
}

class AppNotification {
  AppNotification(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get title => json['title'] as String;
  String get body => json['body'] as String;
  List<String> get readBy => (json['readBy'] as List? ?? []).cast<String>();
  String get createdAt => json['createdAt'] as String;
}

class ShopTask {
  ShopTask(this.json);
  final Json json;
  String get id => json['id'] as String;
  String get title => json['title'] as String;
  String get type => json['type'] as String;
  String? get vehicleId => json['vehicleId'] as String?;
  String get status => json['status'] as String;
}

/// The workspace that `sync.snapshot` gives for the signed-in profile.
class Snapshot {
  Snapshot(this.json)
    : users = _list(json['users'], User.new),
      customers = _list(json['customers'], Customer.new),
      vehicles = _list(json['vehicles'], Vehicle.new),
      assets = _list(json['assets'], Asset.new),
      routes = _list(json['routes'], RoutePlan.new),
      orders = _list(json['orders'], Order.new),
      shifts = _list(json['shifts'], Shift.new),
      inspections = _list(json['inspections'], Inspection.new),
      invoices = _list(json['invoices'], Invoice.new),
      payments = _list(json['payments'], Payment.new),
      messages = _list(json['messages'], Message.new),
      notifications = _list(json['notifications'], AppNotification.new),
      tasks = _list(json['tasks'], ShopTask.new);

  final Json json;
  final List<User> users;
  final List<Customer> customers;
  final List<Vehicle> vehicles;
  final List<Asset> assets;
  final List<RoutePlan> routes;
  final List<Order> orders;
  final List<Shift> shifts;
  final List<Inspection> inspections;
  final List<Invoice> invoices;
  final List<Payment> payments;
  final List<Message> messages;
  final List<AppNotification> notifications;
  final List<ShopTask> tasks;

  int get revision => (json['revision'] as num? ?? 0).toInt();
  int get pendingJobs => (json['pendingJobs'] as num? ?? 0).toInt();

  Customer? customer(String? id) => _find(customers, (c) => c.id == id);
  Vehicle? vehicle(String? id) => _find(vehicles, (v) => v.id == id);
  User? user(String? id) => _find(users, (u) => u.id == id);
  Order? order(String? id) => _find(orders, (o) => o.id == id);
  Invoice? invoiceFor(String orderId) =>
      _find(invoices, (i) => i.orderId == orderId);

  Shift? activeShift(String userId) =>
      _find(shifts, (s) => s.userId == userId && s.endedAt == null);
}

T? _find<T>(List<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// A signed-in demo profile and its session token.
class Session {
  Session(this.token, this.user);
  final String token;
  final User user;

  Json toJson() => {'token': token, 'user': user.json};
  static Session fromJson(Json json) =>
      Session(json['token'] as String, User(json['user'] as Json));
}

/// A workflow command that waits for the API. The request ID stays the
/// same on each retry, because a failed response can come after the
/// server saved the change.
class QueuedAction {
  QueuedAction(this.requestId, this.command, this.createdAt, [this.error]);
  final String requestId;
  final Json command;
  final String createdAt;
  final String? error;

  String get type => command['type'] as String;
  String? get orderId => command['orderId'] as String?;

  QueuedAction withError(String message) =>
      QueuedAction(requestId, command, createdAt, message);

  Json toJson() => {
    'requestId': requestId,
    'command': command,
    'createdAt': createdAt,
    if (error != null) 'error': error,
  };
  static QueuedAction fromJson(Json json) => QueuedAction(
    json['requestId'] as String,
    json['command'] as Json,
    json['createdAt'] as String,
    json['error'] as String?,
  );
}

const List<String> inspectionChecks = [
  'Brakes',
  'Tires',
  'Lights',
  'Hydraulics',
  'Mirrors',
  'Safety equipment',
];

const List<String> dumpSites = [
  'North transfer station',
  'Harbor recycling center',
  'South recovery facility',
];

const Map<String, String> demoProfiles = {
  'driver-ava': 'Ava · Driver',
  'driver-leo': 'Leo · Driver',
  'dispatcher-sam': 'Sam · Dispatch',
  'admin-morgan': 'Morgan · Admin',
};

/// The photo kinds that an order type needs before completion.
List<String> requiredPhotos(String type) => switch (type) {
  'swap' => ['delivered', 'removed'],
  'delivery' => ['delivered'],
  'pickup' => ['removed'],
  _ => ['site'],
};

/// The API date of today (UTC), as the server seeds it.
String today() => DateTime.now().toUtc().toIso8601String().substring(0, 10);

/// `live_load` → `Live Load`.
String label(String value) => value
    .replaceAll('_', ' ')
    .split(' ')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

/// US dollars, with cents only when the amount has cents.
String money(int cents) {
  final negative = cents < 0;
  final value = cents.abs();
  final dollars = (value ~/ 100).toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final rest = value % 100;
  final text = rest == 0
      ? '\$$dollars'
      : '\$$dollars.${rest.toString().padLeft(2, '0')}';
  return negative ? '-$text' : text;
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
  'Friday', 'Saturday', 'Sunday',
];

DateTime? _parse(String? iso) =>
    iso == null ? null : DateTime.tryParse(iso)?.toLocal();

/// `09:41`
String timeOf(String? iso) {
  final d = _parse(iso);
  if (d == null) return '';
  return '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';
}

/// `Dec 1, 2026`
String dateOf(String? iso) {
  final d = _parse(iso);
  if (d == null) return '';
  return '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

/// `Dec 1, 2026 09:41`
String dateTimeOf(String? iso) => '${dateOf(iso)} ${timeOf(iso)}'.trim();

/// `MONDAY, DEC 1`
String longToday() {
  final d = DateTime.now();
  return '${_weekdays[d.weekday - 1]}, ${_months[d.month - 1]} ${d.day}';
}
