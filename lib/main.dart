import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

void main() => runApp(const DKLRiderApp());

const _uuid = Uuid();

enum UserRole { rider, pettyCash, admin }
enum AccountStatus { pending, active, disabled }
enum TripStatus { draft, active, completed }
enum RequestType { advance, reimbursement }
enum RequestStatus { pending, approved, rejected, paid }

extension Label on Object {
  String get label => toString().split('.').last.replaceAllMapped(RegExp(r'[A-Z]'), (m) => ' ${m[0]}').toLowerCase();
}

class GeoPoint {
  GeoPoint(this.lat, this.lng, {this.label});
  final double lat;
  final double lng;
  final String? label;
  String get display => label?.isNotEmpty == true ? label! : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

class AppUser {
  AppUser({required this.id, required this.name, required this.phone, required this.email, required this.role, required this.accountStatus, DateTime? createdAt}) : createdAt = createdAt ?? DateTime.now();
  final String id, name, phone, email;
  final UserRole role;
  AccountStatus accountStatus;
  final DateTime createdAt;
}

class Trip {
  Trip({required this.id, required this.riderId, required this.tripType, this.customTripType, this.originGeo, this.destinationGeo, DateTime? startedAt, this.completedAt, this.status = TripStatus.active}) : startedAt = startedAt ?? DateTime.now();
  final String id, riderId, tripType;
  final String? customTripType;
  GeoPoint? originGeo, destinationGeo;
  final DateTime startedAt;
  DateTime? completedAt;
  TripStatus status;
  String get typeLabel => tripType == 'Other' && customTripType != null ? customTripType! : tripType;
}

class PaymentRequest {
  PaymentRequest({required this.id, required this.tripId, required this.riderId, required this.type, required this.amount, required this.notes, required this.photoUrls, this.status = RequestStatus.pending, this.reviewedBy, this.reviewedAt, this.mpesaMockRef, DateTime? createdAt}) : createdAt = createdAt ?? DateTime.now();
  final String id, tripId, riderId, notes;
  final RequestType type;
  final double amount;
  final List<String> photoUrls;
  RequestStatus status;
  String? reviewedBy, mpesaMockRef, rejectionReason;
  DateTime? reviewedAt;
  final DateTime createdAt;
}

class AppNotification {
  AppNotification({required this.id, required this.userId, required this.type, required this.message, this.read = false, DateTime? createdAt}) : createdAt = createdAt ?? DateTime.now();
  final String id, userId, type, message;
  bool read;
  final DateTime createdAt;
}

class MockRepository extends ChangeNotifier {
  MockRepository() { _seed(); }
  final users = <AppUser>[];
  final trips = <Trip>[];
  final requests = <PaymentRequest>[];
  final notifications = <AppNotification>[];
  AppUser? currentUser;

  void _seed() {
    users.addAll([
      AppUser(id: 'admin', name: 'Lab Admin', phone: '254700000001', email: 'admin@dkl.test', role: UserRole.admin, accountStatus: AccountStatus.active),
      AppUser(id: 'cash', name: 'Petty Cash Desk', phone: '254700000002', email: 'cash@dkl.test', role: UserRole.pettyCash, accountStatus: AccountStatus.active),
      AppUser(id: 'rider', name: 'Demo Rider', phone: '254700000003', email: 'rider@dkl.test', role: UserRole.rider, accountStatus: AccountStatus.active),
    ]);
  }

  bool login(String email) { currentUser = users.where((u) => u.email == email).cast<AppUser?>().firstOrNull; notifyListeners(); return currentUser != null; }
  void logout() { currentUser = null; notifyListeners(); }
  void signup(String name, String phone, String email) { users.add(AppUser(id: _uuid.v4(), name: name, phone: phone, email: email, role: UserRole.rider, accountStatus: AccountStatus.pending)); notifyListeners(); }
  void setAccount(String id, AccountStatus s) { users.firstWhere((u) => u.id == id).accountStatus = s; notifyListeners(); }
  Trip startTrip(String type, String? custom, GeoPoint? origin) { final t = Trip(id: _uuid.v4(), riderId: currentUser!.id, tripType: type, customTripType: custom, originGeo: origin); trips.add(t); notifyListeners(); return t; }
  void completeTrip(Trip t, GeoPoint? dest) { t.destinationGeo = dest; t.completedAt = DateTime.now(); t.status = TripStatus.completed; notifyListeners(); }
  void submitRequest(Trip t, RequestType type, double amount, String notes, List<String> photos) { final r = PaymentRequest(id: _uuid.v4(), tripId: t.id, riderId: t.riderId, type: type, amount: amount, notes: notes, photoUrls: photos); requests.add(r); for (final u in users.where((u) => u.role != UserRole.rider)) { _notify(u.id, 'new_request', 'New ${type.label} request from ${riderName(t.riderId)} for KES ${amount.toStringAsFixed(0)}'); } notifyListeners(); }
  Future<String> approveAndPay(PaymentRequest r, AppUser reviewer) async { r.status = RequestStatus.approved; r.reviewedBy = reviewer.id; r.reviewedAt = DateTime.now(); notifyListeners(); final ref = await MpesaService().initiateSTKPush(r.amount, users.firstWhere((u) => u.id == r.riderId).phone); r.status = RequestStatus.paid; r.mpesaMockRef = ref; _notify(r.riderId, 'paid', 'Your ${r.type.label} request was paid. Ref: $ref'); notifyListeners(); return ref; }
  void reject(PaymentRequest r, AppUser reviewer, String reason) { r.status = RequestStatus.rejected; r.reviewedBy = reviewer.id; r.reviewedAt = DateTime.now(); r.rejectionReason = reason; _notify(r.riderId, 'rejected', 'Your ${r.type.label} request was rejected: $reason'); notifyListeners(); }
  void _notify(String userId, String type, String message) => notifications.insert(0, AppNotification(id: _uuid.v4(), userId: userId, type: type, message: message));
  String riderName(String id) => users.firstWhere((u) => u.id == id).name;
  double totalSince(Duration d) => requests.where((r) => r.status == RequestStatus.paid && r.reviewedAt != null && r.reviewedAt!.isAfter(DateTime.now().subtract(d))).fold(0, (p, r) => p + r.amount);
  String exportCsv() => const ListToCsvConverter().convert([['Request ID','Rider','Type','Status','Amount','Created'], ...requests.map((r) => [r.id, riderName(r.riderId), r.type.label, r.status.label, r.amount, DateFormat.yMd().add_jm().format(r.createdAt)])]);
}

class MpesaService { Future<String> initiateSTKPush(double amount, String phone) async { await Future.delayed(const Duration(seconds: 2)); return 'MPESA-${DateTime.now().millisecondsSinceEpoch}'; } }
final repo = MockRepository();

class DKLRiderApp extends StatelessWidget { const DKLRiderApp({super.key}); @override Widget build(BuildContext context) => AnimatedBuilder(animation: repo, builder: (_, __) => MaterialApp(debugShowCheckedModeBanner: false, title: 'DKLRider App', theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff0b7f78)), useMaterial3: true, cardTheme: const CardThemeData(margin: EdgeInsets.all(10))), home: repo.currentUser == null ? const AuthScreen() : const RoleGate())); }

class AuthScreen extends StatefulWidget { const AuthScreen({super.key}); @override State<AuthScreen> createState() => _AuthScreenState(); }
class _AuthScreenState extends State<AuthScreen> { final email = TextEditingController(text: 'rider@dkl.test'), name = TextEditingController(), phone = TextEditingController(); bool signup = false; @override Widget build(BuildContext c) => Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Card(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.local_shipping, size: 48), Text('DKLRider App', style: Theme.of(c).textTheme.headlineMedium), if (signup) TextField(controller: name, decoration: const InputDecoration(labelText: 'Full name')), if (signup) TextField(controller: phone, decoration: const InputDecoration(labelText: 'M-Pesa phone')), TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')), const SizedBox(height: 16), FilledButton(onPressed: () { signup ? repo.signup(name.text, phone.text, email.text) : repo.login(email.text); setState(() => signup = false); }, child: Text(signup ? 'Create pending rider account' : 'Login')), TextButton(onPressed: () => setState(() => signup = !signup), child: Text(signup ? 'Use login' : 'Sign up as rider')), const Text('Demo: admin@dkl.test • cash@dkl.test • rider@dkl.test')]))))); }}

class RoleGate extends StatelessWidget { const RoleGate({super.key}); @override Widget build(BuildContext c) { final u = repo.currentUser!; if (u.accountStatus == AccountStatus.pending) return Shell(title: 'Pending approval', child: const Center(child: Text('Your rider account is pending Admin approval.'))); if (u.accountStatus == AccountStatus.disabled) return Shell(title: 'Disabled', child: const Center(child: Text('This account is disabled.'))); return u.role == UserRole.rider ? const RiderHome() : u.role == UserRole.pettyCash ? const CashHome() : const AdminHome(); }}

class Shell extends StatelessWidget { const Shell({super.key, required this.title, required this.child}); final String title; final Widget child; @override Widget build(BuildContext c) => Scaffold(appBar: AppBar(title: Text(title), actions: [IconButton(onPressed: repo.logout, icon: const Icon(Icons.logout))]), body: child); }
Widget chip(RequestStatus s) => Chip(label: Text(s.label), backgroundColor: {RequestStatus.pending: Colors.amber.shade100, RequestStatus.approved: Colors.blue.shade100, RequestStatus.paid: Colors.green.shade100, RequestStatus.rejected: Colors.red.shade100}[s]);

Future<GeoPoint?> locate(BuildContext c) async { try { final p = await Geolocator.getCurrentPosition(); return GeoPoint(p.latitude, p.longitude); } catch (_) { final ctl = TextEditingController(); if (!c.mounted) return null; return showDialog<GeoPoint>(context: c, builder: (d) => AlertDialog(title: const Text('Manual location'), content: TextField(controller: ctl, decoration: const InputDecoration(hintText: 'e.g. Lancet Plaza')), actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Skip')), FilledButton(onPressed: () => Navigator.pop(d, GeoPoint(0, 0, label: ctl.text)), child: const Text('Save'))])); } }

class RiderHome extends StatefulWidget { const RiderHome({super.key}); @override State<RiderHome> createState() => _RiderHomeState(); }
class _RiderHomeState extends State<RiderHome> { Trip? trip; String type = 'Sample Pickup'; final custom = TextEditingController(); @override Widget build(BuildContext c) => Shell(title: 'Rider Home', child: ListView(padding: const EdgeInsets.all(12), children: [Card(child: ListTile(title: const Text('Start a trip'), subtitle: DropdownButton<String>(value: type, items: ['Sample Pickup','Sample Delivery','Fuel Reimbursement','Other'].map((e)=>DropdownMenuItem(value:e,child:Text(e))).toList(), onChanged: (v)=>setState(()=>type=v!)), trailing: FloatingActionButton.small(onPressed: () async => setState(() { }), child: const Icon(Icons.play_arrow)))), if (type=='Other') TextField(controller: custom, decoration: const InputDecoration(labelText: 'Custom trip type')), FilledButton(onPressed: () async { trip = repo.startTrip(type, custom.text, await locate(c)); setState((){}); }, child: const Text('Capture origin & start')), if (trip != null) ActiveTripCard(trip: trip!), const Divider(), ...repo.requests.where((r)=>r.riderId==repo.currentUser!.id).map((r)=>RequestTile(r)), const NotificationsList()])); }}
class ActiveTripCard extends StatelessWidget { const ActiveTripCard({super.key, required this.trip}); final Trip trip; @override Widget build(BuildContext c) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(trip.typeLabel, style: Theme.of(c).textTheme.titleLarge), Text('Origin: ${trip.originGeo?.display ?? 'not captured'}'), ButtonBar(children: [FilledButton.tonal(onPressed: ()=>requestSheet(c, trip, RequestType.advance), child: const Text('Cash advance')), FilledButton(onPressed: () async { repo.completeTrip(trip, await locate(c)); if (c.mounted) requestSheet(c, trip, RequestType.reimbursement); }, child: const Text('Complete & reimburse'))])]))); }}
Future<void> requestSheet(BuildContext c, Trip t, RequestType type) async { final amount=TextEditingController(), notes=TextEditingController(); final photos=<String>[]; await showModalBottomSheet(context: c, showDragHandle: true, builder: (ctx)=>Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, children: [Text('Submit ${type.label}', style: Theme.of(c).textTheme.titleLarge), TextField(controller: amount, decoration: const InputDecoration(labelText: 'Amount (KES)'), keyboardType: TextInputType.number), TextField(controller: notes, decoration: const InputDecoration(labelText: 'Notes/reason')), OutlinedButton.icon(onPressed: () async { final x = await ImagePicker().pickImage(source: ImageSource.gallery); if (x != null) photos.add(x.path); }, icon: const Icon(Icons.photo), label: const Text('Attach photo')), FilledButton(onPressed: () { repo.submitRequest(t, type, double.tryParse(amount.text) ?? 0, notes.text, photos); Navigator.pop(ctx); }, child: const Text('Submit request'))]))); }

class CashHome extends StatelessWidget { const CashHome({super.key}); @override Widget build(BuildContext c) => Shell(title: 'Petty Cash', child: ListView(children: [Summary(), ...repo.requests.where((r)=>r.status==RequestStatus.pending).map((r)=>RequestTile(r, actionable: true)), const NotificationsList()])); }
class AdminHome extends StatelessWidget { const AdminHome({super.key}); @override Widget build(BuildContext c) => Shell(title: 'Admin', child: ListView(children: [Summary(), const Padding(padding: EdgeInsets.all(12), child: Text('Pending rider approvals')), ...repo.users.where((u)=>u.role==UserRole.rider).map((u)=>Card(child: ListTile(title: Text(u.name), subtitle: Text('${u.email} • ${u.accountStatus.label}'), trailing: Wrap(children: [IconButton(onPressed:()=>repo.setAccount(u.id, AccountStatus.active), icon: const Icon(Icons.check)), IconButton(onPressed:()=>repo.setAccount(u.id, AccountStatus.disabled), icon: const Icon(Icons.block))]))), Padding(padding: const EdgeInsets.all(12), child: SelectableText(repo.exportCsv())), ...repo.requests.map((r)=>RequestTile(r, actionable: true))])); }}
class Summary extends StatelessWidget { @override Widget build(BuildContext c) => Row(children: [metric('Today', repo.totalSince(const Duration(days: 1))), metric('Week', repo.totalSince(const Duration(days: 7))), metric('Month', repo.totalSince(const Duration(days: 30)))]); Widget metric(String label, double v)=>Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text(label), Text('KES ${v.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold))])))); }
class RequestTile extends StatelessWidget { const RequestTile(this.r, {super.key, this.actionable=false}); final PaymentRequest r; final bool actionable; @override Widget build(BuildContext c) { final t=repo.trips.firstWhere((x)=>x.id==r.tripId); return Card(child: ListTile(title: Text('${repo.riderName(r.riderId)} • ${r.type.label} • KES ${r.amount.toStringAsFixed(0)}'), subtitle: Text('${t.typeLabel}\n${r.notes}\nPhotos: ${r.photoUrls.length} • ${DateFormat.yMd().add_jm().format(r.createdAt)}'), isThreeLine: true, trailing: actionable && r.status==RequestStatus.pending ? Wrap(children: [IconButton(onPressed: () async { final ok = await showDialog<bool>(context: c, builder: (d)=>AlertDialog(title: const Text('Confirm mocked M-Pesa payment?'), content: Text('Pay ${repo.riderName(r.riderId)} KES ${r.amount.toStringAsFixed(0)} to linked phone.'), actions: [TextButton(onPressed:()=>Navigator.pop(d,false), child: const Text('Cancel')), FilledButton(onPressed:()=>Navigator.pop(d,true), child: const Text('Approve & Pay'))])); if (ok==true) await repo.approveAndPay(r, repo.currentUser!); }, icon: const Icon(Icons.payments)), IconButton(onPressed: () => repo.reject(r, repo.currentUser!, 'Not approved for prototype review'), icon: const Icon(Icons.close))]) : chip(r.status), onTap: actionable && r.status==RequestStatus.pending ? () async { final ok = await showDialog<bool>(context: c, builder: (d)=>AlertDialog(title: const Text('Confirm mocked M-Pesa payment?'), content: Text('Pay ${repo.riderName(r.riderId)} KES ${r.amount.toStringAsFixed(0)} to linked phone.'), actions: [TextButton(onPressed:()=>Navigator.pop(d,false), child: const Text('Cancel')), FilledButton(onPressed:()=>Navigator.pop(d,true), child: const Text('Approve & Pay'))])); if (ok==true) await repo.approveAndPay(r, repo.currentUser!); } : null)); }}
class NotificationsList extends StatelessWidget { const NotificationsList({super.key}); @override Widget build(BuildContext c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Padding(padding: EdgeInsets.all(12), child: Text('Notifications')), ...repo.notifications.where((n)=>n.userId==repo.currentUser!.id).map((n)=>ListTile(leading: const Icon(Icons.notifications), title: Text(n.message), subtitle: Text(DateFormat.yMd().add_jm().format(n.createdAt))))]); }
