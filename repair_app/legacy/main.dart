import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printing/printing.dart';
import 'package:http_parser/http_parser.dart';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

const teal = Color(0xFF0F766E),
    ink = Color(0xFF0F172A),
    gold = Color(0xFFF59E0B);
const defaultApi = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://10.12.227.42:8000',
);
const demoMode = bool.fromEnvironment('DEMO_MODE', defaultValue: true);
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FixNora());
}

String money(dynamic p) => '₹${((p as num? ?? 0) / 100).toStringAsFixed(2)}';

class FixNora extends StatelessWidget {
  const FixNora({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FixNora • Home, working beautifully.',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: teal),
      scaffoldBackgroundColor: const Color(0xFFF5F7F8),
      fontFamily: 'Arial',
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF5F7F8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 19),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    ),
    home: const Portal(),
  );
}

class Portal extends StatefulWidget {
  const Portal({super.key});
  @override
  State<Portal> createState() => _PortalState();
}

class _PortalState extends State<Portal> {
  String token = '', refresh = '', section = 'Overview', roleName = 'customer';
  Map<String, dynamic> data = {};
  List<dynamic> catalog = [];
  bool loading = true;
  String? error;
  Timer? timer;
  String api = defaultApi, search = '', statusFilter = 'All';
  int shown = 20;
  bool refreshing = false;
  final storage = const FlutterSecureStorage();
  Map<String, dynamic> adminCatalog = {};
  List<dynamic> get notifications => data['notifications'] ?? [];
  List<dynamic> get services =>
      catalog.expand((c) => (c['services'] as List? ?? [])).toList();
  List<String> get areas => List<String>.from(
    data['areas'] ??
        [
          'Indiranagar',
          'Koramangala',
          'Whitefield',
          'HSR Layout',
          'Marathahalli',
          'Electronic City',
        ],
  );
  Future<void> saveSession() async {
    await storage.write(
      key: 'session',
      value: jsonEncode({'token': token, 'refresh': refresh}),
    );
  }

  Future<void> acceptSession(Map j) async {
    token = j['access_token'];
    refresh = j['refresh_token'];
    roleName = j['user']['role'];
    section = 'Overview';
    await saveSession();
    await reload();
  }

  Future<void> logout() async {
    try {
      await request('/auth/logout', method: 'POST', body: {'token': refresh});
    } catch (_) {}
    await storage.delete(key: 'session');
    if (mounted) {
      setState(() {
        token = '';
        refresh = '';
        data = {};
        error = null;
      });
    }
  }

  Future<void> guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      notice('$e');
    }
  }

  List<dynamic> get bookings => data['bookings'] ?? [];
  Map get me => data['user'] ?? {};
  @override
  void initState() {
    super.initState();
    initialize();
    timer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (token.isNotEmpty) reload(silent: true);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map? body,
    bool retry = true,
  }) async {
    final h = {
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    final req = http.Request(method, Uri.parse('$api$path'))..headers.addAll(h);
    if (body != null) req.body = jsonEncode(body);
    final r = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 20)),
    );
    if (r.statusCode == 401 &&
        refresh.isNotEmpty &&
        retry &&
        !path.startsWith('/auth/')) {
      final rr = await http.post(
        Uri.parse('$api/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': refresh}),
      );
      if (rr.statusCode == 200) {
        final j = jsonDecode(rr.body);
        token = j['access_token'];
        refresh = j['refresh_token'];
        await saveSession();
        return request(path, method: method, body: body, retry: false);
      }
      await storage.delete(key: 'session');
      token = '';
      refresh = '';
      if (mounted) setState(() => data = {});
    }
    final result = jsonDecode(r.body);
    if (r.statusCode >= 400) {
      final d = result['detail'];
      throw Exception(
        d is List
            ? d.map((e) => '${(e['loc'] as List).last}: ${e['msg']}').join('\n')
            : d.toString(),
      );
    }
    return result;
  }

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      api =
          prefs.getString('backend') ??
          (kIsWeb ? '${Uri.base.scheme}://${Uri.base.host}:8000' : defaultApi);
      final saved = await storage.read(key: 'session');
      if (saved != null) {
        final j = jsonDecode(saved);
        token = j['token'];
        refresh = j['refresh'];
      }
      catalog = await request('/catalog');
      if (token.isNotEmpty) {
        await reload();
      } else if (mounted) {
        setState(() => loading = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> reload({bool silent = false}) async {
    if (refreshing) return;
    refreshing = true;
    try {
      final j = await request('/dashboard');
      catalog = await request('/catalog');
      if (j['user']['role'] == 'admin') {
        adminCatalog = await request('/admin/catalog');
      }
      if (mounted) {
        setState(() {
          data = j;
          roleName = j['user']['role'];
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    } finally {
      refreshing = false;
    }
  }

  void notice(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> act(
    Map b,
    String a, [
    Map<String, dynamic> extra = const {},
  ]) async {
    try {
      await request(
        '/bookings/${b['id']}/action',
        method: 'POST',
        body: {'action': a, ...extra},
      );
      await reload();
      notice('Booking updated');
    } catch (e) {
      notice('$e');
    }
  }

  Widget title(String s, [double size = 24]) => Text(
    s,
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -.6,
    ),
  );
  Widget muted(String s) => Text(
    s,
    style: const TextStyle(color: Color(0xFF64748B), height: 1.5, fontSize: 14),
  );
  Widget card(Widget child, {Color color = Colors.white}) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFE6EBED)),
    ),
    child: child,
  );
  Widget button(String s, VoidCallback fn, {bool secondary = false}) =>
      secondary
      ? OutlinedButton(onPressed: fn, child: Text(s))
      : FilledButton(onPressed: fn, child: Text(s));
  List<String> get nav => [
    'Overview',
    if (roleName == 'customer')
      'My bookings'
    else if (roleName == 'technician')
      'Assigned jobs'
    else
      'Dispatch desk',
    if (roleName == 'admin') ...[
      'Users',
      'Services',
      'Payments',
      'Reports',
      'Ledger & audit',
      'Settings',
    ],
    if (roleName == 'technician') 'Earnings',
    if (roleName == 'customer') 'Addresses',
    'Documents',
    'Notifications',
    'Reviews',
    'Support',
    'Profile',
  ];
  void navigate(String name) {
    setState(() {
      section = name;
      search = '';
      statusFilter = 'All';
      shown = 20;
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 1050;
    if (loading) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                brand(),
                const SizedBox(height: 36),
                const LinearProgressIndicator(),
                const SizedBox(height: 24),
                muted('Preparing your FixNora workspace…'),
              ],
            ),
          ),
        ),
      );
    }
    if (token.isEmpty) return authLanding();
    final main = Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Row(
            children: [
              if (!wide)
                brand()
              else
                title(
                  '${roleName[0].toUpperCase()}${roleName.substring(1)} portal',
                  18,
                ),
              const Spacer(),
              Badge(
                label: Text('${data['unread'] ?? 0}'),
                isLabelVisible: (data['unread'] ?? 0) > 0,
                child: IconButton(
                  tooltip: 'Notifications',
                  onPressed: () => navigate('Notifications'),
                  icon: const Icon(Icons.notifications_outlined),
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: () => reload(),
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Sign out',
                onPressed: () => guard(logout),
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
        ),
        if (error != null)
          MaterialBanner(
            content: Text(error!),
            actions: [
              TextButton(onPressed: () => reload(), child: const Text('Retry')),
              TextButton(
                onPressed: connectionSettings,
                child: const Text('Connection'),
              ),
            ],
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: reload,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(wide ? 32 : 16),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Container(key: ValueKey(section), child: content()),
              ),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      drawer: wide
          ? null
          : Drawer(
              child: SafeArea(
                child: ListView(
                  children: [
                    Padding(padding: const EdgeInsets.all(20), child: brand()),
                    ...nav.map(
                      (n) => ListTile(
                        selected: section == n,
                        leading: Icon(iconFor(n)),
                        title: Text(n),
                        onTap: () {
                          Navigator.pop(context);
                          navigate(n);
                        },
                      ),
                    ),
                    ListTile(
                      title: const Text('Backend connection'),
                      onTap: () {
                        Navigator.pop(context);
                        connectionSettings();
                      },
                    ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        child: Row(
          children: [
            if (wide)
              Container(
                width: 230,
                color: Colors.white,
                child: Column(
                  children: [
                    Padding(padding: const EdgeInsets.all(24), child: brand()),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: nav
                            .map(
                              (n) => ListTile(
                                selected: section == n,
                                selectedColor: teal,
                                selectedTileColor: const Color(0xFFE6F3EF),
                                leading: Icon(iconFor(n), size: 21),
                                title: Text(
                                  n,
                                  style: const TextStyle(fontSize: 14),
                                ),
                                onTap: () => navigate(n),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: muted('SAFE DEMO • NO REAL PAYMENTS'),
                    ),
                  ],
                ),
              ),
            Expanded(child: main),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : Builder(
              builder: (ctx) => NavigationBar(
                selectedIndex: section == 'Overview'
                    ? 0
                    : section == nav[1]
                    ? 1
                    : 2,
                onDestinationSelected: (i) {
                  if (i == 2) {
                    Scaffold.of(ctx).openDrawer();
                  } else {
                    navigate(nav[i]);
                  }
                },
                destinations: [
                  const NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    label: 'Home',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.handyman_outlined),
                    label: 'Bookings',
                  ),
                  const NavigationDestination(
                    icon: Icon(Icons.menu),
                    label: 'More',
                  ),
                ],
              ),
            ),
    );
  }

  IconData iconFor(String s) => switch (s) {
    'Overview' => Icons.grid_view_rounded,
    'My bookings' ||
    'Assigned jobs' ||
    'Dispatch desk' => Icons.calendar_today_outlined,
    'Invoices' || 'Ledger & audit' => Icons.receipt_long_outlined,
    'Technicians' => Icons.engineering_outlined,
    'Pricing' || 'Earnings' => Icons.account_balance_wallet_outlined,
    _ => Icons.headset_mic_outlined,
  };
  Widget brand() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: teal,
          borderRadius: BorderRadius.circular(10),
        ),
        child: const Icon(
          Icons.home_repair_service_outlined,
          color: Colors.white,
          size: 23,
        ),
      ),
      const SizedBox(width: 9),
      const Text(
        'fixnora',
        style: TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w800,
          color: ink,
          letterSpacing: -1,
        ),
      ),
    ],
  );
  Widget content() {
    switch (section) {
      case 'Overview':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (roleName == 'technician' && me['verified'] != true)
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: card(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title('Approval required', 20),
                      muted(
                        'Upload a verification document in Profile. An admin must approve your account before you can accept jobs.',
                      ),
                      button('Complete profile', () => navigate('Profile')),
                    ],
                  ),
                ),
              ),
            if (roleName == 'admin') adminSummary(),
            overview(),
          ],
        );
      case 'Users':
        return usersPage();
      case 'Services':
        return servicesPage();
      case 'Payments':
        return paymentsPage();
      case 'Reports':
        return reportsPage();
      case 'Settings':
        return settingsPage();
      case 'Notifications':
        return notificationsPage();
      case 'Addresses':
        return addressesPage();
      case 'Profile':
        return profilePage();
      case 'Documents':
        return documentsPage();
      case 'Support':
        return supportPage();
      case 'Reviews':
        return reviewsPage();
      case 'Earnings':
        return earnings();
      case 'Ledger & audit':
        return ledger();
      default:
        return bookingList();
    }
  }

  Widget overview() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                muted('YOUR HOME. OUR RESPONSIBILITY.'),
                const SizedBox(height: 8),
                title(
                  roleName == 'customer'
                      ? 'Hello, ${me['name'] ?? 'there'}'
                      : roleName == 'admin'
                      ? 'Your operations, at a glance.'
                      : 'Ready to make homes work? ',
                  30,
                ),
                const SizedBox(height: 8),
                muted(
                  roleName == 'customer'
                      ? 'A little care. A lot less worry. What can we fix today?'
                      : 'Keep every repair moving with confidence.',
                ),
              ],
            ),
          ),
          if (roleName == 'technician')
            Column(
              children: [
                muted('Availability'),
                Switch(
                  value: me['online'] ?? false,
                  onChanged: me['verified'] != true
                      ? null
                      : (v) => guard(() async {
                          await request(
                            '/technicians/${me['id']}',
                            method: 'PATCH',
                            body: {'online': v},
                          );
                          await reload();
                        }),
                ),
              ],
            ),
        ],
      ),
      const SizedBox(height: 28),
      if (roleName == 'customer') ...[
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search repair services',
          ),
          onChanged: (v) => setState(() => search = v),
        ),
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(30),
          decoration: BoxDecoration(
            color: teal,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'EXPERT HANDS. EVERYDAY PEACE OF MIND.',
                      style: TextStyle(
                        color: Color(0xFFBDE4DB),
                        fontSize: 11,
                        letterSpacing: 1.8,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Let’s get your home\nback to its best.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 36,
                        height: 1.17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Trusted appliance repairs, right at your doorstep.\nTransparent quotes. Skilled local professionals.',
                      style: TextStyle(color: Color(0xFFD5EBE7), height: 1.7),
                    ),
                    const SizedBox(height: 25),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: gold,
                        foregroundColor: ink,
                      ),
                      onPressed: () => bookDialog(),
                      child: const Text('Book a repair'),
                    ),
                  ],
                ),
              ),
              if (MediaQuery.sizeOf(context).width > 750)
                Expanded(
                  flex: 2,
                  child: Container(
                    height: 230,
                    decoration: BoxDecoration(
                      color: const Color(0xFF25877F),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: const Stack(
                      alignment: Alignment.center,
                      children: [
                        Icon(
                          Icons.home_outlined,
                          size: 190,
                          color: Color(0xFF83BFB1),
                        ),
                        Positioned(
                          bottom: 25,
                          right: 25,
                          child: CircleAvatar(
                            radius: 37,
                            backgroundColor: gold,
                            child: Icon(
                              Icons.handyman_outlined,
                              size: 39,
                              color: ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        title(bookings.isEmpty?'Explore our services':'Recommended for your devices',20),
        const SizedBox(height: 12),
        ...services.where((v)=>search.isEmpty||v['name'].toString().toLowerCase().contains(search.toLowerCase())).take(3).map((v)=>Card(child:ListTile(leading:const Icon(Icons.handyman_outlined,color:teal),title:Text(v['name']),subtitle:Text('${v['description']} • ${money(v['price'])}'),trailing:const Icon(Icons.chevron_right),onTap:()=>bookDialog(catalog.firstWhere((c)=>c['id']==v['category_id'])['name'])))),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(child: title('What needs a little care?', 21)),
            Flexible(child: muted('${catalog.length} service categories')),
          ],
        ),
        const SizedBox(height: 17),
        LayoutBuilder(
          builder: (c, box) {
            final columns = box.maxWidth > 850
                ? 4
                : box.maxWidth > 480
                ? 3
                : 2;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: catalog
                  .where(
                    (c) => c['name'].toString().toLowerCase().contains(
                      search.toLowerCase(),
                    ),
                  )
                  .toList()
                  .asMap()
                  .entries
                  .map((entry) {
                    final icons = [
                      Icons.ac_unit,
                      Icons.local_laundry_service_outlined,
                      Icons.kitchen_outlined,
                      Icons.wind_power_outlined,
                      Icons.water_drop_outlined,
                      Icons.hot_tub_outlined,
                      Icons.microwave_outlined,
                      Icons.electrical_services_outlined,
                    ];
                    final cat = entry.value;
                    return SizedBox(
                      width: (box.maxWidth - 14 * (columns - 1)) / columns,
                      child: InkWell(
                        onTap: () => bookDialog(cat['name']),
                        borderRadius: BorderRadius.circular(15),
                        child: card(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(icons[entry.key % 8], size: 29, color: teal),
                              const SizedBox(height: 17),
                              title(cat['name'], 15),
                              const SizedBox(height: 5),
                              muted('Inspection ${money(cat['fee'])}'),
                            ],
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 25),
        card(
          Row(
            children: [
              const Icon(Icons.bolt, color: gold, size: 27),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title('Unexpected breakdown?', 16),
                    muted(
                      'Choose the next available slot. We’ll help you get moving.',
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => bookDialog(),
                child: const Text('Book now →'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 30),
      ] else ...[
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            metric(
              'Active repairs',
              '${bookings.where((b) => !['PAID', 'COMPLETED'].contains(b['status'])).length}',
              Icons.handyman_outlined,
            ),
            metric(
              'Pending quotes',
              '${bookings.where((b) => b['status'] == 'QUOTED').length}',
              Icons.request_quote_outlined,
            ),
            metric(
              'Collected revenue',
              money(
                bookings
                    .where((b) => ['PAID', 'CLOSED'].contains(b['status']))
                    .fold<int>(0, (s, b) => s + (b['quote']['total'] as int)),
              ),
              Icons.payments_outlined,
            ),
          ],
        ),
        const SizedBox(height: 30),
      ],
      Row(
        children: [
          Expanded(
            child: title(
              roleName == 'customer'
                  ? 'Your recent activity'
                  : 'Live repair queue',
              21,
            ),
          ),
          TextButton(
            onPressed: () => setState(() => section = nav[1]),
            child: const Text('View all →'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (bookings.isEmpty)
        empty('All quiet at home. Book a service when you need a hand.'),
      ...bookings.reversed.take(3).map((b) => bookingCard(b)),
      const SizedBox(height: 20),
      Center(
        child: muted(
          '✓ Verified professionals     ·     ₹ Transparent pricing     ·     ♡ Care at every step',
        ),
      ),
    ],
  );
  Widget metric(String label, String value, IconData icon) => SizedBox(
    width: 245,
    child: card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: teal),
          const SizedBox(height: 15),
          title(value, 28),
          muted(label),
        ],
      ),
    ),
  );
  Widget empty(String s) => card(
    SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          const Icon(Icons.home_outlined, size: 40, color: teal),
          const SizedBox(height: 15),
          muted(s),
        ],
      ),
    ),
  );
  Widget bookingCard(Map b) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.home_repair_service_outlined, color: teal),
              const SizedBox(width: 12),
              Expanded(child: title('${b['appliance']} repair', 18)),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F3EF),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  b['status'].toString().replaceAll('_', ' '),
                  style: const TextStyle(
                    color: teal,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          muted(b['issue']),
          const SizedBox(height: 7),
          muted('${b['area']}  •  ${b['scheduled']}'),
          const SizedBox(height: 14),
          Wrap(
            spacing: 9,
            runSpacing: 9,
            children: [
              button('View details', () => details(b), secondary: true),
              ...actions(b),
            ],
          ),
        ],
      ),
    ),
  );
  List<Widget> actions(Map b) {
    final status = b['status'];
    final out = <Widget>[];
    if (roleName == 'admin' &&
        ['REQUESTED', 'ASSIGNED', 'ACCEPTED'].contains(status)) {
      out.add(
        button(
          status == 'REQUESTED' ? 'Assign expert' : 'Reassign',
          () => assign(b),
        ),
      );
    }
    if (roleName == 'customer' && status == 'QUOTED') {
      out.add(button('Review quote', () => details(b)));
    }
    if (roleName == 'customer' && status == 'COMPLETED') {
      out.add(button('Confirm & pay', () => pay(b)));
    }
    if (roleName == 'technician' && me['verified'] == true) {
      final next = {
        'ASSIGNED': ['accept', 'Accept job'],
        'ACCEPTED': ['trip', 'Start trip'],
        'IN_TRANSIT': ['arrive', 'Arrived'],
        'ARRIVED': ['diagnose', 'Start inspection'],
        'QUOTE_APPROVED': ['start', 'Start repair'],
      };
      if (next.containsKey(status)) {
        out.add(button(next[status]![1], () => act(b, next[status]![0])));
      }
      if (status == 'ASSIGNED') {
        out.add(
          button('Decline', () => confirmAction(b, 'decline'), secondary: true),
        );
      }
      if (['DIAGNOSING', 'QUOTE_REJECTED'].contains(status)) {
        out.add(button('Inspection findings', () => inspection(b)));
        if (b['inspection'] != null) {
          out.add(button('Create quote', () => quote(b)));
        }
      }
      if (status == 'WORK_IN_PROGRESS') {
        out.add(button('Complete repair', () => complete(b)));
      }
    }
    return out;
  }

  Future<void> form(
    String heading,
    List<Widget> fields,
    String label,
    Future<void> Function() submit,
  ) async {
    bool busy = false;
    String? err;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text(heading),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...fields,
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        err!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      update(() => busy = true);
                      try {
                        await submit();
                        if (ctx.mounted) Navigator.pop(ctx);
                      } catch (e) {
                        update(() {
                          err = '$e';
                          busy = false;
                        });
                      }
                    },
              child: Text(busy ? 'Saving…' : label),
            ),
          ],
        ),
      ),
    );
  }

  Widget field(TextEditingController c, String label, {bool secret = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: secret
            ? StatefulBuilder(
                builder: (ctx, update) {
                  return PasswordInput(controller: c, label: label);
                },
              )
            : TextField(
                controller: c,
                decoration: InputDecoration(labelText: label),
              ),
      );

  Future<void> bookDialog([String? selected]) async {
    final options = services
        .where(
          (v) =>
              selected == null ||
              catalog.any(
                (c) => c['name'] == selected && c['id'] == v['category_id'],
              ),
        )
        .toList();
    if (options.isEmpty) {
      notice('No available services in this category.');
      return;
    }
    String service = options.first['id'],
        area = areas.first,
        type = 'Home visit',
        slot = '09:00';
    DateTime date = DateTime.now();
    final brandC = TextEditingController(),
        model = TextEditingController(),
        issue = TextEditingController(),
        description = TextEditingController(),
        address = TextEditingController();
    final photos = <String>[];
    final key = DateTime.now().microsecondsSinceEpoch.toString();
    await form(
      'Book expert care',
      [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: service,
          items: options
              .map(
                (v) => DropdownMenuItem<String>(
                  value: v['id'],
                  child: Text(
                    '${v['name']} • ${money(v['price'])}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => service = v!,
        ),
        const SizedBox(height: 16),
        field(brandC, 'Device brand'),
        field(model, 'Model (optional)'),
        field(issue, 'Problem / fault'),
        field(description, 'Detailed issue description'),
        dropdown(type, [
          'Home visit',
          'Pickup & return',
          'Workshop',
        ], (v) => type = v),
        const SizedBox(height: 14),
        if ((data['addresses'] as List? ?? []).isNotEmpty)
          DropdownButtonFormField<String>(
            decoration: const InputDecoration(labelText: 'Use a saved address'),
            items: (data['addresses'] as List)
                .map(
                  (a) => DropdownMenuItem<String>(
                    value: a['id'],
                    child: Text(a['label']),
                  ),
                )
                .toList(),
            onChanged: (v) {
              final a = (data['addresses'] as List).firstWhere(
                (a) => a['id'] == v,
              );
              address.text = a['address'];
              area = a['area'];
            },
          ),
        field(address, 'Complete service address'),
        dropdown(area, areas, (v) => area = v),
        datePicker(() => date, (d) => date = d),
        dropdown(slot, [
          '09:00',
          '11:00',
          '14:00',
          '16:00',
          '18:00',
        ], (v) => slot = v),
        uploadPicker(photos, 'device'),
        muted(
          data['config']?['booking_notice']??'Inspection price is an estimate. Approve the final itemized quote before repair begins.',
        ),
      ],
      'Confirm booking',
      () async {
        final b = await request(
          '/bookings',
          method: 'POST',
          body: {
            'service_id': service,
            'brand': brandC.text,
            'model': model.text,
            'issue': issue.text,
            'description': description.text,
            'service_type': type,
            'address': address.text,
            'area': area,
            'scheduled': '${date.toIso8601String().substring(0, 10)}T$slot:00',
            'photos': photos,
            'request_key': key,
          },
        );
        await reload();
        notice('Booking confirmed: ${b['reference']}');
      },
    );
  }

  Future<void> details(Map b) async {
    try {
      b = await request('/bookings/${b['id']}');
    } catch (e) {
      notice('$e');
      return;
    }
    if (!mounted) return;
    final q = b['quote'];
    final docs = (data['documents'] as List? ?? []).where(
      (d) => d['booking_id'] == b['id'],
    );
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${b['appliance']} • ${b['reference']}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(b['service_name'] ?? b['appliance'], 18),
                muted('${b['brand'] ?? ''} ${b['model'] ?? ''}'),
                Text(b['issue']),
                muted(b['description'] ?? ''),
                muted(b['address']),
                muted('Scheduled: ${b['scheduled']}'),
                if (b['technician_name'] != null)
                  muted('Expert: ${b['technician_name']}'),
                const Divider(height: 28),
                title('Service timeline', 18),
                ...((b['timeline'] as List? ??
                        (b['history'] as List)
                            .map((h) => {'status': h})
                            .toList())
                    .map(
                      (h) => ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.check_circle_outline,
                          color: teal,
                        ),
                        title: Text(
                          h['status'].toString().replaceAll('_', ' '),
                        ),
                        subtitle: h['time'] == null
                            ? null
                            : Text(h['time'].toString().substring(0, 16)),
                      ),
                    )),
                if (q != null) ...[
                  const Divider(),
                  title('Itemized estimate', 18),
                  line('Labour', money(q['labour'])),
                  ...(q['parts'] as List).map(
                    (p) => line(p['name'], money(p['amount'])),
                  ),
                  line('Total', money(q['total'])),
                ],
                if (b['inspection'] != null) ...[
                  const Divider(),
                  title('Inspection findings', 17),
                  Text(b['inspection']['notes']),
                  fileButtons(b['inspection']['photos']),
                ],
                if (b['completion'] != null) ...[
                  const Divider(),
                  title('Completion', 17),
                  Text(b['completion']['notes']),
                  fileButtons(b['completion']['photos']),
                ],
                if ((b['photos'] as List? ?? []).isNotEmpty)
                  fileButtons(b['photos']),
                const Divider(),
                muted(
                  'Warranty: ${b['warranty_days'] ?? 30} days. Covers the same repaired fault, excluding accidental damage and unrelated faults.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: docs
                      .map(
                        (d) => button(
                          d['kind'].toString().replaceAll('_', ' '),
                          () => openDocument(b, d['kind']),
                          secondary: true,
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (b['technician'] != null)
                      button('Messages', () {
                        Navigator.pop(ctx);
                        messages(b);
                      }, secondary: true),
                    if (['customer', 'admin'].contains(roleName) &&
                        [
                          'REQUESTED',
                          'ASSIGNED',
                          'ACCEPTED',
                        ].contains(b['status'])) ...[
                      button('Reschedule', () {
                        Navigator.pop(ctx);
                        reschedule(b);
                      }, secondary: true),
                      button('Cancel booking', () {
                        Navigator.pop(ctx);
                        confirmAction(b, 'cancel');
                      }, secondary: true),
                    ],
                    if (roleName == 'customer' &&
                        ['PAID', 'CLOSED'].contains(b['status']) &&
                        !((data['reviews'] as List? ?? []).any(
                          (r) => r['booking_id'] == b['id'],
                        )))
                      button('Rate service', () {
                        Navigator.pop(ctx);
                        reviewDialog(b);
                      }),
                    if (roleName == 'customer' && b['status'] == 'PAID')
                      button('Close service', () {
                        Navigator.pop(ctx);
                        confirmAction(b, 'close');
                      }, secondary: true),
                    if (roleName == 'admin' &&
                        ['PAID', 'CLOSED'].contains(b['status']))
                      button('Demo refund', () {
                        Navigator.pop(ctx);
                        confirmAction(b, 'refund');
                      }, secondary: true),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          if (roleName == 'customer' && b['status'] == 'QUOTED') ...[
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                act(b, 'reject');
              },
              child: const Text('Reject quote'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                act(b, 'approve');
              },
              child: const Text('Approve quote'),
            ),
          ],
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget line(String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        Expanded(child: Text(a)),
        Text(b, style: const TextStyle(fontWeight: FontWeight.bold)),
      ],
    ),
  );
  Future<void> assign(Map b) async {
    final ts = (data['technicians'] as List)
        .where(
          (t) =>
              t['active'] == true &&
              t['verified'] == true &&
              t['online'] == true &&
              (t['skills'] as List).contains(b['appliance']) &&
              (t['areas'] as List).contains(b['area']),
        )
        .toList();
    if (ts.isEmpty) {
      notice('No qualified online technician in this area.');
      return;
    }
    String id = ts.first['id'];
    await form(
      'Assign a verified expert',
      [
        DropdownButtonFormField<String>(
          initialValue: id,
          items: ts
              .map(
                (t) => DropdownMenuItem<String>(
                  value: t['id'],
                  child: Text(t['name']),
                ),
              )
              .toList(),
          onChanged: (v) => id = v!,
        ),
      ],
      'Assign job',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {
            'action': b['status'] == 'REQUESTED' ? 'assign' : 'reassign',
            'technician': id,
          },
        );
        await reload();
      },
    );
  }

  int paise(String s) {
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) {
      throw Exception('Enter a valid price with up to 2 decimal places');
    }
    final p = s.split('.');
    return int.parse(p[0]) * 100 +
        (p.length > 1 ? int.parse(p[1].padRight(2, '0')) : 0);
  }

  Future<void> quote(Map b) async {
    final labour = TextEditingController(text: '499'),
        part = TextEditingController(),
        cost = TextEditingController(text: '0');
    final parts = <Map<String, dynamic>>[];
    await form(
      'Build an itemized quote',
      [
        field(labour, 'Labour charge (₹)'),
        StatefulBuilder(
          builder: (ctx, update) => Column(
            children: [
              ...parts.map((p) => line(p['name'], money(p['amount']))),
              field(part, 'Spare part description'),
              field(cost, 'Part price (₹)'),
              TextButton(
                onPressed: () {
                  try {
                    if (part.text.trim().isEmpty) {
                      throw Exception('Add a part description');
                    }
                    final amount = paise(cost.text);
                    update(
                      () => parts.add({'name': part.text, 'amount': amount}),
                    );
                    part.clear();
                    cost.text = '0';
                  } catch (e) {
                    notice('$e');
                  }
                },
                child: const Text('+ Add spare part'),
              ),
            ],
          ),
        ),
      ],
      'Send quotation',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {
            'action': 'quote',
            'labour': paise(labour.text),
            'parts': parts,
          },
        );
        await reload();
      },
    );
  }

  Future<void> inspection(Map b) async {
    final notes = TextEditingController(text: b['inspection']?['notes'] ?? '');
    final photos = <String>[];
    await form(
      'Inspection findings',
      [
        field(notes, 'Describe diagnosis'),
        uploadPicker(photos, 'inspection', booking: b['id']),
      ],
      'Save findings',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {'action': 'inspection', 'notes': notes.text, 'photos': photos},
        );
        await reload();
      },
    );
  }

  Future<void> complete(Map b) async {
    final notes = TextEditingController();
    final photos = <String>[];
    await form(
      'Complete repair',
      [
        field(notes, 'Repair completion notes'),
        muted('Upload before and after photos (two required).'),
        uploadPicker(photos, 'completion', booking: b['id']),
      ],
      'Confirm completion',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {'action': 'complete', 'notes': notes.text, 'photos': photos},
        );
        await reload();
      },
    );
  }

  Future<void> pay(Map b) async {
    String method = 'UPI', outcome = 'success';
    final key = DateTime.now().microsecondsSinceEpoch.toString();
    await form(
      'Demo payment',
      [
        title(money(b['quote']['total']), 30),
        muted(
          'SIMULATION ONLY. No money is moved. Do not enter real card details, banking credentials, or UPI PINs.',
        ),
        const SizedBox(height: 20),
        dropdown(method, [
          'UPI',
          'Card',
          'Cash',
          'NetBanking',
        ], (v) => method = v),
        const SizedBox(height: 12),
        dropdown(outcome, ['success', 'failure', 'cancel'], (v) => outcome = v),
      ],
      'Simulate payment',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {
            'action': 'pay',
            'method': method,
            'outcome': outcome,
            'request_key': key,
          },
        );
        await reload();
        notice(
          outcome == 'success'
              ? 'Demo payment successful. Invoice ready.'
              : 'Payment $outcome recorded. You can retry.',
        );
      },
    );
  }

  Future<void> invite() async {
    final name = TextEditingController(), email = TextEditingController();
    String skill = 'AC', area = 'Indiranagar';
    String? result;
    await form(
      'Invite a technician',
      [
        field(name, 'Full name'),
        field(email, 'Email'),
        DropdownButtonFormField<String>(
          initialValue: skill,
          items: catalog
              .map(
                (c) => DropdownMenuItem<String>(
                  value: c['name'],
                  child: Text(c['name']),
                ),
              )
              .toList(),
          onChanged: (v) => skill = v!,
        ),
        DropdownButtonFormField<String>(
          initialValue: area,
          items: [
            'Indiranagar',
            'Koramangala',
            'Whitefield',
          ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: (v) => area = v!,
        ),
      ],
      'Generate 72-hour invitation',
      () async {
        final j = await request(
          '/technicians/invite',
          method: 'POST',
          body: {
            'name': name.text,
            'email': email.text,
            'skills': [skill],
            'areas': [area],
          },
        );
        result = j['token'];
      },
    );
    if (result != null && mounted) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Invitation ready'),
          content: SelectableText(
            'Single-use token. Valid for 72 hours.\n\n$result\n\nThe technician can activate it from the sign-in menu.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    }
  }

  Widget ledger() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Financial ledger'),
      muted(
        'Customer debits = platform credits + technician credits. All values stored in paise.',
      ),
      const SizedBox(height: 20),
      ...(data['ledger'] as List).map(
        (l) => card(
          Column(
            children: [
              line('Booking', l['booking']),
              line('Customer payment (debit)', money(l['debit'])),
              line('State', l['state'] ?? 'SUCCESS'),
              line('Platform fee (credit)', money(l['platform_credit'])),
              line(
                'Technician payable (credit)',
                money(l['technician_credit']),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 30),
      title('Audit trail', 20),
      ...(data['audit'] as List).reversed
          .take(30)
          .map(
            (a) => ListTile(
              title: Text('${a['action']} • ${a['details'] ?? ''}'),
              subtitle: Text('${a['actor']} • ${a['time']}'),
            ),
          ),
    ],
  );
  Widget earnings() {
    final paid = bookings.where(
      (b) => ['PAID', 'CLOSED'].contains(b['status']),
    );
    final gross = paid.fold<int>(0, (s, b) => s + (b['quote']['total'] as int)),
        fees = paid.fold<int>(0, (s, b) => s + (b['commission'] as int));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('Your hard work, accounted for.'),
        const SizedBox(height: 25),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            metric('Completed & paid jobs', '${paid.length}', Icons.task_alt),
            metric('Gross earnings', money(gross), Icons.payments),
            metric('Platform commission', money(fees), Icons.receipt),
            metric('Net payable', money(gross - fees), Icons.account_balance),
          ],
        ),
        const SizedBox(height: 20),
        muted('Sandbox ledger. Payout transfers are not enabled.'),
      ],
    );
  }

  Widget dropdown(
    String value,
    List<String> values,
    void Function(String) change,
  ) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: values.contains(value) ? value : values.first,
    items: values
        .map(
          (v) => DropdownMenuItem(
            value: v,
            child: Text(v, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: (v) {
      if (v != null) change(v);
    },
  );
  Widget datePicker(DateTime Function() read, void Function(DateTime) write) =>
      StatefulBuilder(
        builder: (ctx, update) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Date: ${read().toIso8601String().substring(0, 10)}'),
          trailing: const Icon(Icons.calendar_month),
          onTap: () async {
            final d = await showDatePicker(
              context: ctx,
              initialDate: read(),
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 90)),
            );
            if (d != null) update(() => write(d));
          },
        ),
      );
  Widget authLanding() => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: card(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  brand(),
                  const SizedBox(height: 28),
                  title('Expert care. One trusted place.', 30),
                  const SizedBox(height: 12),
                  muted(
                    'Book a repair, manage your jobs, or keep operations moving. Sign in to your own secure portal.',
                  ),
                  const SizedBox(height: 26),
                  ...['customer', 'technician', 'admin'].map(
                    (r) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: button(
                          '${r[0].toUpperCase()}${r.substring(1)} sign in',
                          () => authDialog(r),
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 30),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      button(
                        'Create customer account',
                        () => registerDialog(false),
                        secondary: true,
                      ),
                      button(
                        'Join as technician',
                        () => registerDialog(true),
                        secondary: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: forgotDialog,
                        child: const Text('Forgot password?'),
                      ),
                      TextButton(
                        onPressed: resetDialog,
                        child: const Text('Use reset code'),
                      ),
                      TextButton(onPressed:activateDialog,child:const Text('Activate invitation')),
                      TextButton(
                        onPressed: connectionSettings,
                        child: const Text('Backend connection'),
                      ),
                    ],
                  ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                  muted('Demonstration environment • No real payments'),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Future<void> activateDialog() async {
    final code = TextEditingController(),
        pass = TextEditingController(),
        payout = TextEditingController();
    await form(
      'Activate technician invitation',
      [
        field(code, 'Invitation token'),
        field(pass, 'Password', secret: true),
        field(payout, 'Demo payout identifier'),
      ],
      'Activate',
      () async {
        await acceptSession(
          await request(
            '/auth/activate',
            method: 'POST',
            body: {
              'token': code.text,
              'password': pass.text,
              'payout': payout.text,
            },
          ),
        );
      },
    );
  }

  Future<void> authDialog(String portal) async {
    final email = TextEditingController(), password = TextEditingController();
    await form(
      '${portal[0].toUpperCase()}${portal.substring(1)} sign in',
      [
        field(email, 'Email address'),
        field(password, 'Password', secret: true),
        muted(
          'Use the credentials for this portal. Other roles cannot sign in here.',
        ),
      ],
      'Sign in',
      () async {
        await acceptSession(
          await request(
            '/auth/login',
            method: 'POST',
            body: {
              'email': email.text.trim(),
              'password': password.text,
              'portal': portal,
            },
          ),
        );
      },
    );
  }

  Future<void> registerDialog(bool technician) async {
    final name = TextEditingController(),
        email = TextEditingController(),
        mobile = TextEditingController(),
        pass = TextEditingController(),
        confirm = TextEditingController(),
        address = TextEditingController(),
        experience = TextEditingController(text: '0'),
        special = TextEditingController();
    final skills = <String>{}, zones = <String>{};
    await form(
      technician ? 'Join our expert network' : 'Create your customer account',
      [
        field(name, 'Full name'),
        field(email, 'Email'),
        field(mobile, '10-digit Indian mobile'),
        field(pass, 'Password (10+ characters)', secret: true),
        field(confirm, 'Confirm password', secret: true),
        if (technician) ...[
          field(address, 'Address'),
          field(experience, 'Years of experience'),
          field(special, 'Specializations'),
          choiceChips(
            'Repair skills',
            catalog.map<String>((c) => c['name']).toList(),
            skills,
          ),
          choiceChips('Service areas', areas, zones),
          muted(
            'After registration, upload your photo and verification document in Profile. Admin approval is required before accepting jobs.',
          ),
        ],
      ],
      'Create account',
      () async {
        if (pass.text != confirm.text) {
          throw Exception('Passwords do not match');
        }
        await acceptSession(
          await request(
            technician ? '/auth/register-technician' : '/auth/register',
            method: 'POST',
            body: {
              'name': name.text.trim(),
              'email': email.text.trim(),
              'mobile': mobile.text.trim(),
              'password': pass.text,
              'confirm_password': confirm.text,
              'address': address.text,
              'experience': int.tryParse(experience.text) ?? 0,
              'specialization': special.text,
              'skills': skills.toList(),
              'areas': zones.toList(),
            },
          ),
        );
      },
    );
  }

  Widget choiceChips(String label, List<String> values, Set<String> selected) =>
      StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
              Wrap(
                spacing: 6,
                children: values
                    .map(
                      (v) => FilterChip(
                        label: Text(v),
                        selected: selected.contains(v),
                        onSelected: (yes) => update(() {
                          if (yes) {
                            selected.add(v);
                          } else {
                            selected.remove(v);
                          }
                        }),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      );
  Future<void> forgotDialog() async {
    final email = TextEditingController();
    await form(
      'Request a demo reset code',
      [
        field(email, 'Account email'),
        muted(
          'The code appears only in the admin portal notifications. Ask the demo administrator for it. Codes expire in 15 minutes.',
        ),
      ],
      'Request code',
      () async {
        final r = await request(
          '/auth/forgot',
          method: 'POST',
          body: {'email': email.text},
        );
        notice(r['message']);
      },
    );
  }

  Future<void> resetDialog() async {
    final code = TextEditingController(),
        pass = TextEditingController(),
        confirm = TextEditingController();
    await form(
      'Reset password',
      [
        field(code, 'Demo reset code'),
        field(pass, 'New password', secret: true),
        field(confirm, 'Confirm new password', secret: true),
      ],
      'Reset password',
      () async {
        await request(
          '/auth/reset',
          method: 'POST',
          body: {
            'token': code.text.trim(),
            'password': pass.text,
            'confirm_password': confirm.text,
          },
        );
        notice('Password reset. Sign in with your new password.');
      },
    );
  }

  Future<void> connectionSettings() async {
    final c = TextEditingController(text: api);
    await form(
      'Backend connection',
      [
        field(c, 'Backend URL'),
        muted(
          'Phone: use your Mac Wi-Fi address, e.g. http://10.12.227.42:8000. Both devices must share a network. Emulator: http://10.0.2.2:8000. Future public hosting must use HTTPS.',
        ),
      ],
      'Check & save',
      () async {
        final uri = Uri.tryParse(c.text.trim());
        if (uri == null ||
            !['http', 'https'].contains(uri.scheme) ||
            uri.host.isEmpty) {
          throw Exception('Enter a valid HTTP(S) URL');
        }
        final r = await http
            .get(uri.resolve('/health'))
            .timeout(const Duration(seconds: 12));
        if (r.statusCode != 200 || jsonDecode(r.body)['status'] != 'ok') {
          throw Exception('Backend health check failed');
        }
        api = c.text.trim().replaceAll(RegExp(r'/$'), '');
        await (await SharedPreferences.getInstance()).setString('backend', api);
        await storage.delete(key: 'session');
        token = '';
        refresh = '';
        data = {};
        catalog = await request('/catalog');
        if (mounted) setState(() => error = null);
      },
    );
  }

  Future<String?> uploadPhoto(String purpose, {String? booking}) async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1800,
      imageQuality: 85,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > 5000000) throw Exception('Maximum upload size is 5 MB');
    final req = http.MultipartRequest('POST', Uri.parse('$api/uploads'))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields['purpose'] = purpose;
    if (booking != null) req.fields['booking_id'] = booking;
    final mime =
        file.mimeType ??
        (file.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg');
    req.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: file.name,
        contentType: MediaType.parse(mime),
      ),
    );
    final r = await http.Response.fromStream(await req.send());
    final j = jsonDecode(r.body);
    if (r.statusCode >= 400) throw Exception(j['detail']);
    return j['id'];
  }

  Widget uploadPicker(List<String> ids, String purpose, {String? booking}) =>
      StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              muted('${ids.length} image(s) uploaded'),
              TextButton.icon(
                onPressed: () => guard(() async {
                  final id = await uploadPhoto(purpose, booking: booking);
                  if (id != null) update(() => ids.add(id));
                }),
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Choose image'),
              ),
            ],
          ),
        ),
      );
  Widget fileButtons(dynamic files) => Wrap(
    spacing: 8,
    children: (files as List? ?? [])
        .asMap()
        .entries
        .map(
          (e) => TextButton.icon(
            onPressed: () => viewFile(e.value),
            icon: const Icon(Icons.image_outlined),
            label: Text('View attachment ${e.key + 1}'),
          ),
        )
        .toList(),
  );
  Future<void> viewFile(String id) async {
    if(id.startsWith('data:image/')){await showDialog(context:context,builder:(ctx)=>AlertDialog(content:Image.memory(base64Decode(id.split(',').last)),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Close'))]));return;}
    await guard(() async {
      final r = await http.get(
        Uri.parse('$api/uploads/$id'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (r.statusCode != 200) throw Exception('Unable to open file');
      if (r.headers['content-type']?.contains('pdf') == true) {
        await showPdf(r.bodyBytes, 'Verification document');
      } else if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            content: InteractiveViewer(child: Image.memory(r.bodyBytes)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    });
  }

  Future<void> showPdf(Uint8List bytes, String name) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(name)),
          body: PdfPreview(
            build: (_) => bytes,
            allowPrinting: true,
            allowSharing: true,
            canChangePageFormat: false,
            canChangeOrientation: false,
            pdfFileName: 'FixNora-${name.replaceAll(' ', '-')}.pdf',
          ),
        ),
      ),
    );
  }

  Future<void> openDocument(Map b, String kind) async {
    await guard(() async {
      final r = await http.get(
        Uri.parse('$api/bookings/${b['id']}/documents/$kind'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (r.statusCode != 200) throw Exception('Document unavailable');
      await showPdf(
        r.bodyBytes,
        '${b['reference']} ${kind.replaceAll('_', ' ')}',
      );
    });
  }

  Widget bookingList() {
    final filtered = bookings.reversed
        .where(
          (b) =>
              (statusFilter == 'All' || b['status'] == statusFilter) &&
              jsonEncode(b).toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title(section),
        const SizedBox(height: 14),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText:
                'Search booking reference, appliance, customer or locality',
          ),
          onChanged: (v) => setState(() {
            search = v;
            shown = 20;
          }),
        ),
        const SizedBox(height: 14),
        dropdown(
          statusFilter,
          ['All', ...bookings.map<String>((b) => b['status']).toSet()],
          (v) => setState(() {
            statusFilter = v;
            shown = 20;
          }),
        ),
        const SizedBox(height: 20),
        muted('${filtered.length} bookings'),
        const SizedBox(height: 12),
        ...filtered.take(shown).map((b) => bookingCard(b)),
        if (filtered.isEmpty) empty('No bookings match your search.'),
        if (filtered.length > shown)
          button('Load more', () => setState(() => shown += 20)),
      ],
    );
  }

  Future<void> confirmAction(Map b, String action) async {
    final notes = TextEditingController();
    await form(
      'Confirm ${action.replaceAll('_', ' ')}',
      [
        muted(
          'Booking ${b['reference']}. ${action == 'refund' ? 'This reverses a demo payment only.' : ''}',
        ),
        field(notes, 'Reason / notes'),
      ],
      'Confirm',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {'action': action, 'notes': notes.text},
        );
        await reload();
      },
    );
  }

  Future<void> reschedule(Map b) async {
    DateTime date = DateTime.now();
    String slot = '09:00';
    await form(
      'Reschedule repair',
      [
        datePicker(() => date, (d) => date = d),
        dropdown(slot, [
          '09:00',
          '11:00',
          '14:00',
          '16:00',
          '18:00',
        ], (v) => slot = v),
      ],
      'Save schedule',
      () async {
        await request(
          '/bookings/${b['id']}/action',
          method: 'POST',
          body: {
            'action': 'reschedule',
            'scheduled': '${date.toIso8601String().substring(0, 10)}T$slot:00',
          },
        );
        await reload();
      },
    );
  }

  Widget notificationsPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 14,
        children: [
          title('Notifications'),
          button(
            'Mark all read',
            () => guard(() async {
              await request('/notifications/all', method: 'PATCH');
              await reload();
            }),
            secondary: true,
          ),
          if (roleName == 'admin') button('Send announcement', broadcastDialog),
        ],
      ),
      const SizedBox(height: 20),
      if (notifications.isEmpty) empty('You’re all caught up.'),
      ...notifications.map(
        (n) => Card(
          child: ListTile(
            leading: Icon(
              n['read'] == true
                  ? Icons.notifications_none
                  : Icons.notifications_active,
              color: teal,
            ),
            title: SelectableText(n['message']),
            subtitle: Text(n['created'].toString().substring(0, 16)),
            trailing: IconButton(
              tooltip: 'Open notification',
              icon: const Icon(Icons.arrow_forward),
              onPressed: () => guard(() async {
                await request('/notifications/${n['id']}', method: 'PATCH');
                await reload();
                if (n['booking_id'] != null) {
                  final matches = bookings.where(
                    (b) => b['id'] == n['booking_id'],
                  );
                  if (matches.isNotEmpty) await details(matches.first);
                }
              }),
            ),
          ),
        ),
      ),
    ],
  );
  Future<void> broadcastDialog() async {
    final text = TextEditingController();
    String role = 'all';
    await form(
      'Send in-app announcement',
      [
        field(text, 'Message'),
        dropdown(role, ['all', 'customer', 'technician'], (v) => role = v),
      ],
      'Send',
      () async {
        final r = await request(
          '/notifications/broadcast',
          method: 'POST',
          body: {'text': text.text, 'role': role},
        );
        await reload();
        notice('Sent to ${r['recipients']} accounts');
      },
    );
  }

  Future<void> messages(Map b) async {
    final text = TextEditingController();
    Map conversation = await request('/bookings/${b['id']}');
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: Text('Messages • ${b['reference']}'),
          content: SizedBox(
            width: 520,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    children: [
                      if ((conversation['messages'] as List).isEmpty)
                        muted(
                          'Start a conversation with your service partner.',
                        ),
                      ...(conversation['messages'] as List).map(
                        (m) => ListTile(
                          title: Text(m['text']),
                          subtitle: Text(
                            '${m['name']} • ${m['created'].toString().substring(0, 16)}',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextField(
                  controller: text,
                  decoration: const InputDecoration(
                    labelText: 'Message',
                    hintText: 'Keep messages related to this repair',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => guard(() async {
                final j = await request('/bookings/${b['id']}');
                update(() => conversation = j);
              }),
              child: const Text('Refresh'),
            ),
            FilledButton(
              onPressed: () => guard(() async {
                await request(
                  '/bookings/${b['id']}/messages',
                  method: 'POST',
                  body: {'text': text.text},
                );
                text.clear();
                final j = await request('/bookings/${b['id']}');
                update(() => conversation = j);
              }),
              child: const Text('Send'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget addressesPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 18,
        children: [
          title('Saved addresses'),
          button('Add address', () => addressDialog()),
        ],
      ),
      const SizedBox(height: 24),
      if ((data['addresses'] as List? ?? []).isEmpty)
        empty('Add an address to book faster.'),
      ...(data['addresses'] as List? ?? []).map(
        (a) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(a['label'], 18),
                muted('${a['address']} • ${a['area']} • ${a['pincode']}'),
                Wrap(
                  spacing: 10,
                  children: [
                    TextButton(
                      onPressed: () => addressDialog(a),
                      child: const Text('Edit'),
                    ),
                    TextButton(
                      onPressed: () => deleteConfirm(
                        '/addresses/${a['id']}',
                        'Delete this saved address?',
                      ),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
  Future<void> addressDialog([Map? a]) async {
    final label = TextEditingController(text: a?['label'] ?? 'Home'),
        address = TextEditingController(text: a?['address']),
        pin = TextEditingController(text: a?['pincode']);
    String area = a?['area'] ?? areas.first;
    await form(
      a == null ? 'Add address' : 'Edit address',
      [
        field(label, 'Label'),
        field(address, 'Full address'),
        dropdown(area, areas, (v) => area = v),
        const SizedBox(height: 14),
        field(pin, '6-digit pincode'),
      ],
      'Save address',
      () async {
        await request(
          a == null ? '/addresses' : '/addresses/${a['id']}',
          method: a == null ? 'POST' : 'PATCH',
          body: {
            'label': label.text,
            'address': address.text,
            'area': area,
            'pincode': pin.text,
          },
        );
        await reload();
      },
    );
  }

  Future<void> deleteConfirm(String path, String heading) async {
    await form(
      heading,
      [
        muted(
          'Please confirm this change. Referenced services are archived to preserve booking history.',
        ),
      ],
      'Confirm',
      () async {
        await request(path, method: 'DELETE');
        await reload();
      },
    );
  }

  Widget profilePage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Your profile'),
      const SizedBox(height: 20),
      card(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title(me['name'] ?? '', 22),
            muted(me['email'] ?? ''),
            muted(me['mobile'] ?? ''),
            muted(me['address'] ?? ''),
            muted('Portal: $roleName'),
            if (roleName == 'technician') ...[
              muted(
                'Approval: ${me['approval'] ?? (me['verified'] == true ? 'APPROVED' : 'PENDING')}',
              ),
              muted('Working hours: ${me['working_hours'] ?? 'Not set'}'),
              muted('Skills: ${(me['skills'] as List? ?? []).join(', ')}'),
              muted('Areas: ${(me['areas'] as List? ?? []).join(', ')}'),
            ],
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                button('Edit profile', editProfile),
                button(
                  'Upload photo',
                  () => guard(() async {
                    await uploadPhoto('profile');
                    await reload();
                  }),
                  secondary: true,
                ),
                if (me['profile_photo'] != null)
                  button(
                    'View photo',
                    () => viewFile(me['profile_photo']),
                    secondary: true,
                  ),
                if (roleName == 'technician')
                  button(
                    'Upload verification document',
                    () => guard(() async {
                      await uploadPhoto('verification');
                      await reload();
                      notice('Document uploaded. Admin can now review it.');
                    }),
                    secondary: true,
                  ),
              ],
            ),
            if (roleName == 'technician')
              muted(
                'Use a simulated verification image for this demo. Do not upload real identity documents.',
              ),
          ],
        ),
      ),
    ],
  );
  Future<void> editProfile() async {
    final name = TextEditingController(text: me['name']),
        mobile = TextEditingController(text: me['mobile']),
        address = TextEditingController(text: me['address']),
        exp = TextEditingController(text: '${me['experience'] ?? 0}'),
        hours = TextEditingController(
          text: me['working_hours'] ?? '09:00 - 18:00',
        ),
        special = TextEditingController(text: me['specialization']);
    final skills = Set<String>.from(me['skills'] ?? []),
        zones = Set<String>.from(me['areas'] ?? []);
    await form(
      'Edit profile',
      [
        field(name, 'Name'),
        field(mobile, 'Mobile'),
        field(address, 'Address'),
        if (roleName == 'technician') ...[
          field(exp, 'Experience (years)'),
          field(hours, 'Working hours'),
          field(special, 'Specialization'),
          choiceChips(
            'Skills',
            catalog.map<String>((c) => c['name']).toList(),
            skills,
          ),
          choiceChips('Service areas', areas, zones),
        ],
      ],
      'Save profile',
      () async {
        await request(
          '/profile',
          method: 'PATCH',
          body: {
            'name': name.text,
            'mobile': mobile.text,
            'address': address.text,
            'experience': int.tryParse(exp.text) ?? 0,
            'working_hours': hours.text,
            'specialization': special.text,
            'skills': skills.toList(),
            'areas': zones.toList(),
          },
        );
        await reload();
      },
    );
  }

  Widget documentsPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Documents & invoices'),
      muted('Open, print, download or share your service documents.'),
      const SizedBox(height: 20),
      if ((data['documents'] as List? ?? []).isEmpty)
        empty('Documents appear as your booking progresses.'),
      ...(data['documents'] as List? ?? []).reversed.map((d) {
        final b = bookings.where((b) => b['id'] == d['booking_id']);
        return Card(
          child: ListTile(
            leading: const Icon(Icons.picture_as_pdf, color: teal),
            title: Text(
              d['kind'].toString().replaceAll('_', ' ').toUpperCase(),
            ),
            subtitle: Text(d['number']),
            trailing: IconButton(
              tooltip: 'Open PDF',
              icon: const Icon(Icons.open_in_new),
              onPressed: b.isEmpty
                  ? null
                  : () => openDocument(b.first, d['kind']),
            ),
          ),
        );
      }),
    ],
  );
  Widget supportPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 16,
        children: [
          title('How can we help?'),
          button('New support request', ticketDialog),
        ],
      ),
      const SizedBox(height: 20),
      ...(data['tickets'] as List? ?? []).reversed.map(
        (t) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title(t['subject'], 18),
                muted('${t['state']} • ${t['name']}'),
                Text(t['text']),
                ...(t['replies'] as List).map(
                  (r) => ListTile(
                    leading: const Icon(Icons.support_agent),
                    title: Text(r['text']),
                    subtitle: Text(r['time'].toString().substring(0, 16)),
                  ),
                ),
                if (roleName == 'admin')
                  TextButton(
                    onPressed: () => replyTicket(t),
                    child: const Text('Reply / resolve'),
                  ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      title('Frequently asked questions', 20),
      const ExpansionTile(
        title: Text('When do I pay?'),
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Approve the estimate after inspection, then confirm completion before making a demo payment. No real money is collected.',
            ),
          ),
        ],
      ),
      const ExpansionTile(
        title: Text('What does the warranty cover?'),
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'The warranty period shown on your booking covers the same repaired fault. Accidental damage and unrelated faults are excluded. Download your warranty document after completion.',
            ),
          ),
        ],
      ),
      const ExpansionTile(
        title: Text('Can I cancel or reschedule?'),
        children: [
          Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Before the technician starts travelling, use your booking details to cancel or reschedule. After that, open a support request so an admin can review your case.',
            ),
          ),
        ],
      ),
    ],
  );
  Future<void> ticketDialog() async {
    final subject = TextEditingController(), text = TextEditingController();
    String? booking;
    await form(
      'New support request',
      [
        field(subject, 'Subject'),
        field(text, 'Describe your issue'),
        DropdownButtonFormField<String>(
          decoration: const InputDecoration(
            labelText: 'Related booking (optional)',
          ),
          items: bookings
              .map(
                (b) => DropdownMenuItem<String>(
                  value: b['id'],
                  child: Text(b['reference']),
                ),
              )
              .toList(),
          onChanged: (v) => booking = v,
        ),
      ],
      'Submit request',
      () async {
        await request(
          '/tickets',
          method: 'POST',
          body: {
            'subject': subject.text,
            'text': text.text,
            'booking_id': booking,
          },
        );
        await reload();
      },
    );
  }

  Future<void> replyTicket(Map t) async {
    final text = TextEditingController();
    String status = 'IN_PROGRESS';
    await form(
      'Support response',
      [
        field(text, 'Reply'),
        dropdown(status, [
          'OPEN',
          'IN_PROGRESS',
          'RESOLVED',
        ], (v) => status = v),
      ],
      'Send response',
      () async {
        await request(
          '/tickets/${t['id']}',
          method: 'PATCH',
          body: {'text': text.text, 'state': status},
        );
        await reload();
      },
    );
  }

  Future<void> reviewDialog(Map b) async {
    String rating = '5';
    final text = TextEditingController();
    await form(
      'How was your repair?',
      [
        dropdown(rating, ['5', '4', '3', '2', '1'], (v) => rating = v),
        field(text, 'Your review'),
      ],
      'Submit review',
      () async {
        await request(
          '/bookings/${b['id']}/review',
          method: 'POST',
          body: {'rating': int.parse(rating), 'text': text.text},
        );
        await reload();
      },
    );
  }

  Widget reviewsPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Ratings & reviews'),
      const SizedBox(height: 20),
      if ((data['reviews'] as List? ?? []).isEmpty)
        empty('Reviews appear after a paid service.'),
      ...(data['reviews'] as List? ?? []).map(
        (r) => Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${r['rating']}★')),
            title: Text(r['text']),
            subtitle: Text(
              '${r['customer_name']} • ${r['visible'] == true ? 'Visible' : 'Hidden'}',
            ),
            trailing: roleName == 'admin'
                ? TextButton(
                    onPressed: () => guard(() async {
                      await request(
                        '/reviews/${r['id']}',
                        method: 'PATCH',
                        body: {'visible': r['visible'] != true},
                      );
                      await reload();
                    }),
                    child: Text(r['visible'] == true ? 'Hide' : 'Restore'),
                  )
                : null,
          ),
        ),
      ),
    ],
  );
  Widget adminSummary() {
    final m = data['metrics'] ?? {};
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final pair in [
            ['Customers', 'customers'],
            ['Technicians', 'technicians'],
            ['Pending approvals', 'pending_approvals'],
            ['Total bookings', 'bookings'],
            ['Active bookings', 'active'],
            ['Completed', 'completed'],
            ['Cancelled', 'cancelled'],
            ['Open support', 'support'],
          ])
            metric(pair[0], '${m[pair[1]] ?? 0}', Icons.insights_outlined),
        ],
      ),
    );
  }

  Widget usersPage() {
    final users = (data['users'] as List? ?? [])
        .where(
          (u) =>
              u['role'] != 'admin' &&
              (statusFilter == 'All' || u['role'] == statusFilter) &&
              jsonEncode(u).toLowerCase().contains(search.toLowerCase()),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 14,
          children: [
            title('People & verification'),
            button('Invite technician', invite, secondary: true),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search name, email or skills',
          ),
          onChanged: (v) => setState(() => search = v),
        ),
        const SizedBox(height: 12),
        dropdown(statusFilter, [
          'All',
          'customer',
          'technician',
        ], (v) => setState(() => statusFilter = v)),
        const SizedBox(height: 18),
        ...users
            .take(shown)
            .map(
              (u) => Card(
                child: ListTile(
                  title: Text(u['name']),
                  subtitle: Text(
                    '${u['email']} • ${u['role']} • ${u['active'] == true ? 'Active' : 'Inactive'}${u['role'] == 'technician' ? ' • ${u['verified'] == true ? 'Approved' : 'Unverified'}' : ''}',
                  ),
                  trailing: TextButton(
                    onPressed: () => userDetails(u),
                    child: const Text('Manage'),
                  ),
                ),
              ),
            ),
        if (users.length > shown)
          button('Load more', () => setState(() => shown += 20)),
      ],
    );
  }

  Future<void> userDetails(Map u) async {
    await guard(() async {
      final info = await request('/users/${u['id']}');
      if (!mounted) return;
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(info['name']),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  muted(info['email']),
                  muted(info['mobile'] ?? ''),
                  muted(info['address'] ?? ''),
                  muted('Experience: ${info['experience'] ?? 0} years'),
                  muted(
                    'Skills: ${(info['skills'] as List? ?? []).join(', ')}',
                  ),
                  muted('Areas: ${(info['areas'] as List? ?? []).join(', ')}'),
                  muted('Specialization: ${info['specialization'] ?? ''}'),
                  const SizedBox(height: 16),
                  if (info['profile_photo'] != null)
                    TextButton(
                      onPressed: () => viewFile(info['profile_photo']),
                      child: const Text('View profile photo'),
                    ),
                  if (info['role'] == 'technician') ...[
                    title('Verification documents', 17),
                    ...(info['verification_files'] as List).map(
                      (f) => TextButton(
                        onPressed: () => viewFile(f['id']),
                        child: Text(f['name']),
                      ),
                    ),
                    if ((info['verification_files'] as List).isEmpty)
                      muted('No documents uploaded yet.'),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      button(
                        info['active'] == true ? 'Deactivate' : 'Activate',
                        () {
                          Navigator.pop(ctx);
                          changeAccount(info, {
                            'active': info['active'] != true,
                          });
                        },
                        secondary: true,
                      ),
                      if (info['role'] == 'technician') ...[
                        button('Approve', () {
                          Navigator.pop(ctx);
                          changeAccount(info, {'approval': 'APPROVED'});
                        }),
                        button('Reject', () {
                          Navigator.pop(ctx);
                          changeAccount(info, {'approval': 'REJECTED'});
                        }, secondary: true),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> changeAccount(Map u, Map change) async {
    final reason = TextEditingController();
    await form(
      'Confirm account change',
      [muted('${u['name']} • ${jsonEncode(change)}'), field(reason, 'Reason')],
      'Apply change',
      () async {
        await request(
          '/users/${u['id']}',
          method: 'PATCH',
          body: {...change, 'reason': reason.text},
        );
        await reload();
      },
    );
  }

  Widget servicesPage() {
    final cats = adminCatalog['categories'] as List? ?? [],
        svs = adminCatalog['services'] as List? ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            title('Service catalog'),
            button('Add category', () => categoryDialog()),
            button('Add service', () => serviceDialog(), secondary: true),
          ],
        ),
        const SizedBox(height: 20),
        ...cats.map(
          (c) => ExpansionTile(
            title: Text(c['name']),
            subtitle: Text(
              '${c['active'] == true ? 'Available' : 'Archived'} • ${c['commission']}% commission',
            ),
            trailing: IconButton(
              tooltip: 'Edit category',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => categoryDialog(c),
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => deleteConfirm(
                    '/catalog/${c['id']}',
                    'Archive category and its services?',
                  ),
                  child: const Text('Archive category'),
                ),
              ),
              ...svs
                  .where((v) => v['category_id'] == c['id'])
                  .map(
                    (v) => ListTile(
                      title: Text(v['name']),
                      subtitle: Text(
                        '${money(v['price'])} • ${v['warranty_days']} day warranty • ${v['active'] == true ? 'Available' : 'Archived'}',
                      ),
                      trailing: Wrap(
                        children: [
                          IconButton(
                            tooltip: 'Edit service',
                            onPressed: () => serviceDialog(v),
                            icon: const Icon(Icons.edit),
                          ),
                          IconButton(
                            tooltip: 'Archive service',
                            onPressed: () => deleteConfirm(
                              '/services/${v['id']}',
                              'Archive this service?',
                            ),
                            icon: const Icon(Icons.archive_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> categoryDialog([Map? c]) async {
    final name = TextEditingController(text: c?['name']),
        fee = TextEditingController(text: '${(c?['fee'] ?? 19900) / 100}'),
        commission = TextEditingController(text: '${c?['commission'] ?? 10}');
    bool active = c?['active'] ?? true;
    await form(
      c == null ? 'Create category' : 'Edit category',
      [
        field(name, 'Category name'),
        field(fee, 'Inspection fee (₹)'),
        field(commission, 'Commission (%)'),
        StatefulBuilder(
          builder: (ctx, update) => SwitchListTile(
            title: const Text('Available'),
            value: active,
            onChanged: (v) => update(() => active = v),
          ),
        ),
      ],
      'Save category',
      () async {
        await request(
          c == null ? '/catalog' : '/catalog/${c['id']}',
          method: c == null ? 'POST' : 'PATCH',
          body: {
            'name': name.text,
            'fee': paise(fee.text),
            'commission': int.parse(commission.text),
            'active': active,
          },
        );
        await reload();
      },
    );
  }

  Future<void> serviceDialog([Map? v]) async {
    final cats = adminCatalog['categories'] as List? ?? [];
    if (cats.isEmpty) {
      notice('Create a category first');
      return;
    }
    String category = v?['category_id'] ?? cats.first['id'];
    final name = TextEditingController(text: v?['name']),
        description = TextEditingController(text: v?['description']),
        price = TextEditingController(text: '${(v?['price'] ?? 19900) / 100}'),
        warranty = TextEditingController(text: '${v?['warranty_days'] ?? data['config']?['warranty_days'] ?? 30}');
    bool active = v?['active'] ?? true;
    final images = <String>[];
    await form(
      v == null ? 'Create service' : 'Edit service',
      [
        DropdownButtonFormField<String>(
          initialValue: category,
          items: cats
              .map(
                (c) => DropdownMenuItem<String>(
                  value: c['id'],
                  child: Text(c['name']),
                ),
              )
              .toList(),
          onChanged: (v) => category = v!,
        ),
        const SizedBox(height: 14),
        field(name, 'Service name'),
        field(description, 'Description'),
        field(price, 'Base inspection price (₹)'),
        field(warranty, 'Warranty days'),
        uploadPicker(images, 'service'),
        StatefulBuilder(
          builder: (ctx, update) => SwitchListTile(
            title: const Text('Available'),
            value: active,
            onChanged: (v) => update(() => active = v),
          ),
        ),
      ],
      'Save service',
      () async {
        await request(
          v == null ? '/services' : '/services/${v['id']}',
          method: v == null ? 'POST' : 'PATCH',
          body: {
            'category_id': category,
            'name': name.text,
            'description': description.text,
            'price': paise(price.text),
            'warranty_days': int.parse(warranty.text),
            'active': active,
            'image': images.isNotEmpty ? images.last : v?['image'],
          },
        );
        await reload();
      },
    );
  }

  Widget paymentsPage() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      title('Demo transactions'),
      muted('No real payment details are collected.'),
      const SizedBox(height: 20),
      ...(data['payments'] as List? ?? []).reversed.map(
        (p) => Card(
          child: ListTile(
            leading: const Icon(Icons.payments_outlined, color: teal),
            title: Text('${money(p['amount'])} • ${p['state']}'),
            subtitle: Text('${p['method']} • ${p['id']}'),
            trailing: p['state'] == 'SUCCESS'
                ? TextButton(
                    onPressed: () {
                      final b = bookings.firstWhere(
                        (b) => b['id'] == p['booking_id'],
                      );
                      confirmAction(b, 'refund');
                    },
                    child: const Text('Demo refund'),
                  )
                : null,
          ),
        ),
      ),
    ],
  );
  Widget reportsPage() {
    final counts = <String, int>{};
    for (final b in bookings) {
      counts[b['status']] = (counts[b['status']] ?? 0) + 1;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('Operations report'),
        const SizedBox(height: 20),
        metric(
          'Net demo revenue',
          money(data['metrics']?['revenue'] ?? 0),
          Icons.payments_outlined,
        ),
        const SizedBox(height: 24),
        title('Booking status distribution', 20),
        ...counts.entries.map(
          (e) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                line(e.key.replaceAll('_', ' '), '${e.value}'),
                LinearProgressIndicator(
                  value: e.value / (bookings.isEmpty ? 1 : bookings.length),
                  minHeight: 12,
                  borderRadius: BorderRadius.circular(10),
                ),
              ],
            ),
          ),
        ),
        if (bookings.isEmpty) empty('Reports update as bookings are created.'),
        const SizedBox(height: 20),
        muted(
          'All metrics come from stored bookings and transactions. Refunded payments are excluded from net revenue.',
        ),
      ],
    );
  }

  Widget settingsPage() => card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title('Application configuration'),
        const SizedBox(height: 20),
        muted('Support hours: ${data['config']?['support_hours']}'),
        muted('Default warranty: ${data['config']?['warranty_days']} days'),
        muted(data['config']?['booking_notice'] ?? ''),
        const SizedBox(height: 20),
        button('Edit configuration', () async {
          final hours = TextEditingController(
                text: data['config']['support_hours'],
              ),
              days = TextEditingController(
                text: '${data['config']['warranty_days']}',
              ),
              noticeC = TextEditingController(
                text: data['config']['booking_notice'],
              );
          await form(
            'Application settings',
            [
              field(hours, 'Support hours'),
              field(days, 'Default warranty days'),
              field(noticeC, 'Booking notice'),
            ],
            'Save settings',
            () async {
              await request(
                '/config',
                method: 'PATCH',
                body: {
                  'support_hours': hours.text,
                  'warranty_days': int.parse(days.text),
                  'booking_notice': noticeC.text,
                },
              );
              await reload();
            },
          );
        }),
        const SizedBox(height: 12),
        button('Backend connection', connectionSettings, secondary: true),
      ],
    ),
  );
}

class PasswordInput extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  const PasswordInput({
    super.key,
    required this.controller,
    required this.label,
  });
  @override
  State<PasswordInput> createState() => _PasswordInputState();
}

class _PasswordInputState extends State<PasswordInput> {
  bool hidden = true;
  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    obscureText: hidden,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: hidden ? 'Show password' : 'Hide password',
        onPressed: () => setState(() => hidden = !hidden),
        icon: Icon(
          hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
      ),
    ),
  );
}
