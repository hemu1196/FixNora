import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:image_picker/image_picker.dart';
import 'package:printing/printing.dart';
import 'package:uuid/uuid.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/formatters.dart';
import '../../core/security/validators.dart';
import '../../models/profile.dart';
import '../../repositories/foundation_repository.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final repository = FoundationRepository(Supabase.instance.client);
  Profile? profile;
  Map<String, List<Map<String, dynamic>>> data = {};
  bool loading = true, busy = false;
  String section = 'Home';
  String? error;
  RealtimeChannel? channel;
  Timer? refreshDebounce;
  bool refreshing = false;
  List<Map<String, dynamic>> rows(String table) => data[table] ?? [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
    channel = repository.client.channel(
      'foundation-${repository.client.auth.currentUser!.id}',
    );
    for (final table in [
      'profiles',
      'technician_profiles',
      'businesses',
      'business_memberships',
      'notifications',
      'bookings',
    ]) {
      channel!.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) {
          refreshDebounce?.cancel();
          refreshDebounce = Timer(const Duration(milliseconds: 400), load);
        },
      );
    }
    channel!.subscribe();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    refreshDebounce?.cancel();
    if (channel != null) repository.client.removeChannel(channel!);
    super.dispose();
  }

  Future<void> load() async {
    if (refreshing) return;
    refreshing = true;
    try {
      final p = await repository.profile();
      final tables = [
        'service_categories',
        'service_areas',
        'services',
        if (!p.suspended) ...[
          'bookings',
          'notifications',
          'repair_estimates',
          'estimate_items',
          'demo_payments',
          'invoices',
          'support_tickets',
          'businesses',
          'business_memberships',
          'technician_profiles',
          'technician_documents',
          'business_documents',
          'technician_skills',
          'technician_service_areas',
          if (p.role == AppRole.customer) 'customer_addresses',
          if (p.role == AppRole.customer) 'customer_devices',
          if (p.role == AppRole.admin) ...['profiles', 'audit_logs'],
        ],
      ];
      final results = await Future.wait(tables.map(repository.rows));
      if (mounted) {
        setState(() {
          profile = p;
          data = {
            for (var i = 0; i < tables.length; i++) tables[i]: results[i],
          };
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = humanError(e);
        });
      }
    } finally {
      refreshing = false;
    }
  }

  String humanError(Object e) => e is AuthException
      ? e.message
      : e is PostgrestException
      ? e.message
      : e is FunctionException
      ? 'Upload could not be completed. Check image type, size and account access.'
      : 'Could not connect. Check your internet connection and retry.';
  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      await load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(humanError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> signOut() async {
    await repository.client.auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.home_repair_service, size: 48),
                SizedBox(height: 20),
                Text('Preparing FixNora…'),
                SizedBox(height: 16),
                CircularProgressIndicator(),
              ],
            ),
          ),
        ),
      );
    }
    final p = profile;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(
              Icons.home_repair_service_rounded,
              color: Color(0xFF0B7A75),
            ),
            const SizedBox(width: 10),
            Text('FixNora${p == null ? '' : ' · ${p.role.name}'}'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: busy ? null : () => run(signOut),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      drawer: p == null || p.suspended
          ? null
          : Drawer(
              child: SafeArea(
                child: ListView(
                  children: [
                    DrawerHeader(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [Color(0xFF0B7A75), Color(0xFF124E66)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Icon(
                            Icons.home_repair_service_rounded,
                            color: Color(0xFFFFD166),
                            size: 34,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'FixNora',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            p.name,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    for (final name in [
                      'Home',
                      'Profile',
                      'Settings',
                      'Notifications',
                      if (p.role == AppRole.customer) ...[
                        'Bookings',
                        'Devices',
                        'AI Help',
                        'Support',
                      ],
                      if (p.role == AppRole.technician) ...['Jobs', 'AI Help'],
                      if (p.role == AppRole.admin) ...[
                        'Dashboard',
                        'Bookings',
                        'Services',
                        'Payments',
                        'Support',
                      ],
                      if (p.role == AppRole.technician) ...[
                        'Application',
                        'Businesses',
                      ],
                      if (p.role == AppRole.customer) 'Addresses',
                      if (p.role == AppRole.admin) ...[
                        'Applications',
                        'Accounts',
                      ],
                    ])
                      ListTile(
                        title: Text(name),
                        selected: section == name,
                        onTap: () {
                          Navigator.pop(context);
                          setState(() => section = name);
                        },
                      ),
                  ],
                ),
              ),
            ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: load,
          child: ListView(
            padding: EdgeInsets.symmetric(
              horizontal: MediaQuery.sizeOf(context).width > 1100 ? 72 : 20,
              vertical: 20,
            ),
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(error!),
                  ),
                ),
              if (p != null && p.suspended)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Your account is suspended. Contact FixNora support for review.',
                    ),
                  ),
                ),
              if (p != null && !p.suspended) ...content(p),
            ],
          ),
        ),
      ),
    );
  }

  Widget heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
  );
  Widget action(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: FilledButton(onPressed: busy ? null : onPressed, child: Text(label)),
  );
  Widget info(String title, String body) => Card(
    child: ListTile(title: Text(title), subtitle: Text(body)),
  );
  List<Widget> content(Profile p) {
    switch (section) {
      case 'Profile':
        return [
          _profileHero(p),
          heading('Account details'),
          _profileTile(
            Icons.mail_outline_rounded,
            'Email',
            repository.client.auth.currentUser?.email ?? '',
          ),
          _profileTile(Icons.phone_rounded, 'Mobile', p.mobile),
          _profileTile(
            Icons.verified_user_outlined,
            'Account role',
            p.role.name.toUpperCase(),
          ),
          action('Edit profile', editProfile),
          action(
            'Upload profile photo',
            () => run(() => upload('profile-photos')),
          ),
          action('View profile photo', () => run(viewProfilePhoto)),
        ];
      case 'Settings':
        return [
          heading('Settings'),
          info('Booking time zone', 'India Standard Time (UTC +05:30)'),
          info('Payments', 'Demonstration only. No money is collected.'),
          action('Sign out', () => run(signOut)),
        ];
      case 'Notifications':
        return [
          heading('Notifications'),
          action(
            'Mark all read',
            () => run(() => repository.call('mark_notifications_read', {})),
          ),
          if (rows('notifications').isEmpty)
            const Text('You’re all caught up.'),
          ...rows('notifications')
              .map((n) => info(n['message'], indianTime(n['created_at']))),
        ];
      case 'Application':
        return technicianApplication();
      case 'Businesses':
        return businesses();
      case 'Addresses':
        return [
          heading('Saved addresses'),
          action('Add address', addAddress),
          ...rows(
            'customer_addresses',
          ).map((a) => info(a['label'], '${a['address']} · ${a['pincode']}')),
        ];
      case 'Bookings':
        return bookingSection(p);
      case 'Devices':
        return deviceSection();
      case 'AI Help':
        return aiHelpSection(p);
      case 'Jobs':
        return bookingSection(p);
      case 'Services':
        return serviceSection();
      case 'Payments':
        return paymentSection();
      case 'Support':
        return supportSection();
      case 'Dashboard':
        return adminDashboard();
      case 'Applications':
        return adminApplications();
      case 'Accounts':
        return [
          heading('Account management'),
          ...rows('profiles')
              .where((r) => r['role'] != 'admin')
              .map(
                (r) => Card(
                  child: ListTile(
                    title: Text(r['full_name']),
                    subtitle: Text(
                      '${r['role']} · ${r['suspended'] ? 'Suspended' : 'Active'}',
                    ),
                    trailing: TextButton(
                      onPressed: busy ? null : () => suspend(r),
                      child: Text(r['suspended'] ? 'Restore' : 'Suspend'),
                    ),
                  ),
                ),
              ),
        ];
      default:
        if (p.role == AppRole.customer) return _customerMarketplaceHome(p);
        return [
          if (p.role == AppRole.customer) _customerHero(p),
          if (p.role != AppRole.customer) ...[
            heading('Hello, ${p.name}'),
            const Text('Expert care, at your doorstep.'),
          ],
          if (p.role == AppRole.technician)
            ...technicianApplication(summary: true),
          if (p.role == AppRole.customer) ...[
            heading('Repair services'),
            action('Create doorstep booking', createBooking),
            ...rows('services').take(6).map(_serviceCard),
            info(
              'Your next repair',
              'Save an address to prepare for a doorstep booking.',
            ),
          ],
          if (p.role == AppRole.admin)
            info(
              'Awaiting review',
              '${rows('technician_profiles').where((t) => t['status'] == 'pending').length} technicians · ${rows('businesses').where((b) => b['status'] == 'pending').length} businesses',
            ),
          heading(
            p.role == AppRole.technician ? 'Assigned bookings' : 'Bookings',
          ),
          if (rows('bookings').isEmpty) const Text('No bookings yet.'),
          ...rows('bookings').map(
            (b) => Card(
              child: ListTile(
                title: Text(b['issue']),
                subtitle: Text(
                  '${b['status']} · ${indianTime(b['scheduled_at'])}',
                ),
                trailing:
                    p.role == AppRole.technician && b['status'] == 'assigned'
                    ? TextButton(
                        onPressed: busy
                            ? null
                            : () => run(
                                () => repository.call('accept_assignment', {
                                  'p_booking': b['id'],
                                }),
                              ),
                        child: const Text('Accept'),
                      )
                    : null,
              ),
            ),
          ),
        ];
    }
  }

  List<Widget> _customerMarketplaceHome(Profile p) {
    final categories = rows('service_categories').take(6).toList();
    final services = rows('services').take(4).toList();
    return [
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 14),
        child: Row(
          children: [
            const Icon(Icons.location_on_rounded, color: Color(0xFF0B7A75)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'DELIVERING TO',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF60706F),
                      letterSpacing: 1.2,
                    ),
                  ),
                  Text(
                    rows('customer_addresses').isEmpty
                        ? 'Add your service location'
                        : rows('customer_addresses').first['label'] ??
                              'Saved address',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => setState(() => section = 'Addresses'),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
          ],
        ),
      ),
      Text(
        'Hi, ${p.name.split(' ').first} 👋',
        style: Theme.of(context).textTheme.headlineLarge,
      ),
      const SizedBox(height: 4),
      const Text(
        'What can we fix for you today?',
        style: TextStyle(fontSize: 16, color: Color(0xFF60706F)),
      ),
      const SizedBox(height: 18),
      TextField(
        readOnly: true,
        onTap: createBooking,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search_rounded),
          hintText: 'Search for a repair or service',
          suffixIcon: Icon(Icons.tune_rounded),
        ),
      ),
      const SizedBox(height: 22),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Browse services',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          TextButton(
            onPressed: () => setState(() => section = 'Bookings'),
            child: const Text('View all'),
          ),
        ],
      ),
      SizedBox(
        height: 118,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: categories.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) => _categoryChip(categories[i]),
        ),
      ),
      const SizedBox(height: 22),
      Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xFF143B52), Color(0xFF0B7A75)],
          ),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Need help right now?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Book a trusted expert at your doorstep.',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: busy ? null : createBooking,
              child: const Text('Book now'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 22),
      Text('Popular near you', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 6),
      if (services.isEmpty)
        const Text('Services will appear here once the catalogue is loaded.'),
      ...services.map(_serviceCard),
      const SizedBox(height: 12),
      Text('Your activity', style: Theme.of(context).textTheme.titleLarge),
      if (rows('bookings').isEmpty)
        info('No bookings yet', 'Your upcoming repairs will appear here.'),
      ...rows('bookings')
          .take(3)
          .map(
            (b) => Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.build_rounded)),
                title: Text(b['issue'] ?? 'Repair booking'),
                subtitle: Text(
                  '${b['status']} · ${indianTime(b['scheduled_at'])}',
                ),
                onTap: () => bookingActions(b),
              ),
            ),
          ),
    ];
  }

  Widget _categoryChip(Map<String, dynamic> category) => Container(
    width: 104,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFDCE9E7)),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const CircleAvatar(
          radius: 25,
          backgroundColor: Color(0xFFE4F3F1),
          child: Icon(
            Icons.home_repair_service_rounded,
            color: Color(0xFF0B7A75),
          ),
        ),
        const SizedBox(height: 7),
        Text(
          category['name'] ?? 'Services',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _customerHero(Profile p) => Container(
    padding: const EdgeInsets.all(24),
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      gradient: const LinearGradient(
        colors: [Color(0xFF0B7A75), Color(0xFF124E66)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.waving_hand_rounded,
          color: Color(0xFFFFD166),
          size: 30,
        ),
        const SizedBox(height: 14),
        Text(
          'Hello, ${p.name}',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Reliable repairs, brought to your doorstep.',
          style: TextStyle(color: Colors.white70, fontSize: 16),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: busy ? null : createBooking,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Book a repair'),
        ),
      ],
    ),
  );

  Widget _serviceCard(Map<String, dynamic> s) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      leading: CircleAvatar(
        backgroundColor: const Color(0xFFE1F3F0),
        child: const Icon(Icons.build_rounded, color: Color(0xFF0B7A75)),
      ),
      title: Text(
        s['name'] ?? 'Repair service',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        s['description'] ?? 'Expert doorstep service',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );

  Widget _profileHero(Profile p) => Container(
    padding: const EdgeInsets.all(24),
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      color: const Color(0xFFE4F3F1),
      border: Border.all(color: const Color(0xFFC7E7E2)),
    ),
    child: Row(
      children: [
        CircleAvatar(
          radius: 34,
          backgroundColor: const Color(0xFF0B7A75),
          child: Text(
            p.name.trim().isEmpty ? 'F' : p.name.trim()[0].toUpperCase(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Your trusted FixNora account',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _profileTile(IconData icon, String label, String value) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      leading: CircleAvatar(
        backgroundColor: const Color(0xFFE4F3F1),
        child: Icon(icon, color: const Color(0xFF0B7A75)),
      ),
      title: Text(
        label,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Color(0xFF58706F),
        ),
      ),
      subtitle: Text(
        value,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
  );

  List<Widget> aiHelpSection(Profile p) => [
    heading(
      p.role == AppRole.customer
          ? 'AI repair guidance'
          : 'Technician assistant',
    ),
    info(
      'Privacy first',
      'Use synthetic device details only. Names, addresses, GPS and identity documents are never sent to AI.',
    ),
    action('Run rule-based guidance', () async {
      final symptoms = TextEditingController();
      await form('Describe the issue', [input(symptoms, 'Symptoms')], () async {
        final text = symptoms.text.trim();
        if (text.isEmpty) return;
        if (!mounted) return;
        setState(() => section = 'Home');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_fallbackGuidance(text))));
      });
    }),
    info(
      'Demo fallback',
      'Guidance is conservative and non-diagnostic. Dangerous electrical, gas, battery or refrigerant work must be handled by a qualified professional.',
    ),
  ];

  String _fallbackGuidance(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('smoke') ||
        lower.contains('burn') ||
        lower.contains('gas')) {
      return 'Safety first: stop using the device, disconnect power only if safe, leave the hazard area and contact a qualified professional.';
    }
    if (lower.contains('water') || lower.contains('leak')) {
      return 'Possible water or plumbing issue. Shut off the local supply if safe, avoid electrical contact and request a professional inspection.';
    }
    if (lower.contains('not cooling') || lower.contains('heat')) {
      return 'Possible appliance cooling/heating issue. Check power and vents only; do not open refrigerant or high-voltage components.';
    }
    return 'Possible general repair issue. Check power, visible connections and user-safe settings, then create a booking for inspection.';
  }

  List<Widget> serviceSection() => [
    if (profile!.role == AppRole.admin)
      action('Open admin summary', () => setState(() => section = 'Dashboard')),
    heading('Service catalogue'),
    ...rows('service_categories').map(
      (c) => ExpansionTile(
        title: Text(c['name']),
        children: rows('services')
            .where((s) => s['category_id'] == c['id'])
            .map(
              (s) => ListTile(
                title: Text(s['name']),
                subtitle: Text(s['description']),
                trailing: Text(money(s['price_paise'])),
              ),
            )
            .toList(),
      ),
    ),
  ];

  List<Widget> adminDashboard() => [
    heading('Admin dashboard'),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _metric(
          'Customers',
          rows('profiles').where((r) => r['role'] == 'customer').length,
        ),
        _metric(
          'Technicians',
          rows('profiles').where((r) => r['role'] == 'technician').length,
        ),
        _metric('Bookings', rows('bookings').length),
        _metric(
          'Active',
          rows('bookings')
              .where(
                (r) =>
                    !['closed', 'cancelled', 'refunded'].contains(r['status']),
              )
              .length,
        ),
        _metric(
          'Pending techs',
          rows('technician_profiles')
              .where((r) => r['status'] == 'pending')
              .length,
        ),
        _metric('Businesses', rows('businesses').length),
      ],
    ),
    heading('Needs attention'),
    ...rows('bookings')
        .where((b) => b['status'] == 'requested')
        .map((b) => info('Unassigned booking', b['issue'])),
    ...rows('support_tickets')
        .where((t) => t['status'] != 'resolved')
        .map((t) => info('Open support', t['subject'])),
  ];

  Widget _metric(String label, int value) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          Text('$value', style: Theme.of(context).textTheme.headlineSmall),
          Text(label),
        ],
      ),
    ),
  );

  List<Widget> deviceSection() => [
    heading('My devices'),
    action('Add device', addDevice),
    if (rows('customer_devices').isEmpty) const Text('No devices saved yet.'),
    ...rows('customer_devices').map(
      (d) => info(
        '${d['brand']} ${d['model'] ?? ''}',
        d['serial_number'] ?? 'No serial number',
      ),
    ),
  ];

  List<Widget> bookingSection(Profile p) => [
    heading(p.role == AppRole.technician ? 'Assigned jobs' : 'Bookings'),
    if (p.role == AppRole.customer)
      action('New doorstep booking', createBooking),
    if (rows('bookings').isEmpty) const Text('No bookings yet.'),
    ...rows('bookings').map(
      (b) => Card(
        child: ListTile(
          title: Text(b['issue']),
          subtitle: Text('${b['status']} · ${indianTime(b['scheduled_at'])}'),
          onTap: () => bookingActions(b),
          trailing: p.role == AppRole.technician && b['status'] == 'assigned'
              ? TextButton(
                  onPressed: busy
                      ? null
                      : () => run(
                          () => repository.call('accept_assignment', {
                            'p_booking': b['id'],
                          }),
                        ),
                  child: const Text('Accept'),
                )
              : const Icon(Icons.chevron_right),
        ),
      ),
    ),
  ];

  List<Widget> paymentSection() => [
    heading('Demo payments'),
    const Text(
      'Payments are simulated only. No card, UPI or bank credentials are collected.',
    ),
    ...rows('demo_payments')
        .map((p) => info('Payment ${p['status']}', money(p['amount_paise']))),
  ];

  List<Widget> supportSection() => [
    heading('Support'),
    action('Create support ticket', createSupportTicket),
    ...rows('support_tickets')
        .map((t) => info(t['subject'], '${t['status']} · ${t['body']}')),
  ];

  Future<void> createBooking() async {
    final services = rows('services');
    final addresses = rows('customer_addresses');
    if (services.isEmpty || addresses.isEmpty) {
      throw const PostgrestException(
        message: 'Add an address and choose an active service first',
      );
    }
    String service = services.first['id'];
    String address = addresses.first['id'];
    final issue = TextEditingController();
    final date = DateTime.now().add(const Duration(days: 1));
    await form(
      'New doorstep booking',
      [
        DropdownButtonFormField<String>(
          initialValue: service,
          decoration: const InputDecoration(labelText: 'Service'),
          items: services
              .map(
                (s) => DropdownMenuItem(
                  value: s['id'] as String,
                  child: Text(s['name']),
                ),
              )
              .toList(),
          onChanged: (v) => service = v!,
        ),
        DropdownButtonFormField<String>(
          initialValue: address,
          decoration: const InputDecoration(labelText: 'Address'),
          items: addresses
              .map(
                (a) => DropdownMenuItem(
                  value: a['id'] as String,
                  child: Text(a['label']),
                ),
              )
              .toList(),
          onChanged: (v) => address = v!,
        ),
        input(
          issue,
          'Problem description',
          validator: (v) =>
              (v?.trim().length ?? 0) < 5 ? 'Describe the problem' : null,
        ),
        Text('Scheduled: ${indianTime(date.toIso8601String())}'),
      ],
      () => repository.call('create_booking', {
        'p_service': service,
        'p_address': address,
        'p_issue': issue.text.trim(),
        'p_scheduled': date.toUtc().toIso8601String(),
        'p_key': const Uuid().v4(),
      }),
    );
    issue.dispose();
  }

  Future<void> bookingActions(Map<String, dynamic> booking) async {
    final status = booking['status'];
    final actions = <Widget>[];
    if (profile!.role == AppRole.customer &&
        ['quoted', 'quote_approved', 'completed', 'paid'].contains(status))
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            simulatePayment(booking);
          },
          child: const Text('Simulate payment'),
        ),
      );
    if (profile!.role == AppRole.customer && status == 'paid')
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            createInvoice(booking);
          },
          child: const Text('Generate invoice'),
        ),
      );
    if (profile!.role == AppRole.technician && status == 'accepted')
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            run(
              () => repository.call('transition_booking', {
                'p_booking': booking['id'],
                'p_to': 'in_transit',
              }),
            );
          },
          child: const Text('Start travel'),
        ),
      );
    if (profile!.role == AppRole.technician &&
        ['diagnosing', 'quoted', 'quote_approved'].contains(status))
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            submitEstimate(booking);
          },
          child: const Text('Submit estimate'),
        ),
      );
    if (profile!.role == AppRole.customer && status == 'quoted')
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            reviewEstimate(booking, true);
          },
          child: const Text('Approve latest estimate'),
        ),
      );
    if (profile!.role == AppRole.customer && status == 'completed')
      actions.add(
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            submitReview(booking);
          },
          child: const Text('Review repair'),
        ),
      );
    if (profile!.role == AppRole.customer &&
        !['closed', 'paid', 'cancelled', 'refunded'].contains(status))
      actions.add(
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            run(
              () => repository.call('cancel_booking', {
                'p_booking': booking['id'],
                'p_reason': 'Customer requested cancellation',
              }),
            );
          },
          child: const Text('Cancel booking'),
        ),
      );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Booking actions'),
        content: Text('Status: $status'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ...actions,
        ],
      ),
    );
  }

  Future<void> submitEstimate(Map<String, dynamic> booking) async {
    final description = TextEditingController(text: 'Inspection and repair');
    final amount = TextEditingController(text: '499');
    final notes = TextEditingController();
    await form(
      'Submit estimate',
      [
        input(description, 'Line item'),
        input(amount, 'Amount in rupees'),
        input(notes, 'Notes', required: false),
      ],
      () async {
        final rupees = int.tryParse(amount.text.trim());
        if (rupees == null || rupees <= 0)
          throw const PostgrestException(message: 'Enter a valid amount');
        await repository.call('submit_estimate', {
          'p_booking': booking['id'],
          'p_items': [
            {
              'description': description.text.trim(),
              'quantity': 1,
              'unit_price_paise': rupees * 100,
            },
          ],
          'p_notes': notes.text,
        });
      },
    );
    description.dispose();
    amount.dispose();
    notes.dispose();
  }

  Future<void> reviewEstimate(
    Map<String, dynamic> booking,
    bool approved,
  ) async {
    final estimate = rows('repair_estimates')
        .where(
          (e) => e['booking_id'] == booking['id'] && e['status'] == 'submitted',
        )
        .toList()
        .lastOrNull;
    if (estimate == null)
      throw const PostgrestException(
        message: 'No submitted estimate available',
      );
    await run(
      () => repository.call('review_estimate', {
        'p_estimate': estimate['id'],
        'p_approved': approved,
        'p_reason': approved ? null : 'Please revise',
      }),
    );
  }

  Future<void> submitReview(Map<String, dynamic> booking) async {
    final rating = TextEditingController(text: '5');
    final body = TextEditingController();
    await form(
      'Review repair',
      [input(rating, 'Rating 1–5'), input(body, 'Feedback')],
      () async {
        final value = int.tryParse(rating.text);
        if (value == null || value < 1 || value > 5)
          throw const PostgrestException(message: 'Rating must be 1–5');
        await repository.call('submit_review', {
          'p_booking': booking['id'],
          'p_rating': value,
          'p_body': body.text,
        });
      },
    );
    rating.dispose();
    body.dispose();
  }

  Future<void> simulatePayment(Map<String, dynamic> booking) async {
    await run(
      () => repository.call('simulate_payment', {
        'p_booking': booking['id'],
        'p_method': 'upi',
        'p_outcome': 'success',
        'p_key': const Uuid().v4(),
      }),
    );
  }

  Future<void> createInvoice(Map<String, dynamic> booking) async {
    await run(() async {
      await repository.call('create_invoice', {'p_booking': booking['id']});
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Column(
            children: [
              pw.Text(
                'FixNora — DEMO INVOICE',
                style: pw.TextStyle(fontSize: 22),
              ),
              pw.SizedBox(height: 18),
              pw.Text('Booking: ${booking['id']}'),
              pw.Text('This is a simulated invoice; not a tax invoice.'),
            ],
          ),
        ),
      );
      await Printing.layoutPdf(onLayout: (_) => doc.save());
    });
  }

  Future<void> createSupportTicket() async {
    final subject = TextEditingController();
    final body = TextEditingController();
    await form(
      'Support ticket',
      [input(subject, 'Subject'), input(body, 'Describe the issue')],
      () => repository.call('create_support_ticket', {
        'p_subject': subject.text,
        'p_body': body.text,
      }),
    );
    subject.dispose();
    body.dispose();
  }

  Future<void> addDevice() async {
    final brand = TextEditingController();
    final model = TextEditingController();
    final serial = TextEditingController();
    String? category = rows('service_categories').firstOrNull?['id'];
    await form(
      'Add device',
      [
        DropdownButtonFormField<String>(
          initialValue: category,
          decoration: const InputDecoration(labelText: 'Category'),
          items: rows('service_categories')
              .map(
                (c) => DropdownMenuItem(
                  value: c['id'] as String,
                  child: Text(c['name']),
                ),
              )
              .toList(),
          onChanged: (v) => category = v,
        ),
        input(brand, 'Brand'),
        input(model, 'Model', required: false),
        input(serial, 'Serial number', required: false),
      ],
      () => repository.call('create_device', {
        'p_category': category,
        'p_brand': brand.text,
        'p_model': model.text,
        'p_serial': serial.text,
      }),
    );
    brand.dispose();
    model.dispose();
    serial.dispose();
  }

  List<Widget> technicianApplication({bool summary = false}) {
    final application = rows('technician_profiles')
        .where((t) => t['technician_id'] == profile!.id)
        .firstOrNull;
    return [
      heading('Technician application'),
      info(
        'Status: ${application?['status'] ?? 'pending'}',
        application?['review_note'] ?? 'Complete your qualifications and upload a synthetic document for admin review.',
      ),
      if (!summary) ...[
        action('Edit skills and service areas', editTechnician),
        action(
          'Upload synthetic verification image',
          () => run(() => upload('technician-verification')),
        ),
        const Text(
          'Use a synthetic demo image, never a real identity document.',
        ),
        ...rows('technician_documents').map(
          (d) => ListTile(
            title: const Text('Verification image'),
            subtitle: Text(indianTime(d['created_at'])),
            trailing: IconButton(
              tooltip: 'View document',
              onPressed: () => run(
                () => viewImage('technician-verification', d['object_path']),
              ),
              icon: const Icon(Icons.visibility),
            ),
          ),
        ),
      ],
      if (summary)
        action(
          'Complete application',
          () => setState(() => section = 'Application'),
        ),
    ];
  }

  List<Widget> businesses() => [
    heading('Repair businesses'),
    const Text(
      'You can work independently or request an approved business association.',
    ),
    action('Register a business', registerBusiness),
    action('Request business association', associateBusiness),
    ...rows('businesses').map(
      (b) => Card(
        child: Column(
          children: [
            ListTile(
              title: Text(b['name']),
              subtitle: Text('${b['status']} · ${b['address']}'),
            ),
            if (b['submitted_by'] == profile!.id)
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(
                        () =>
                            upload('business-verification', business: b['id']),
                      ),
                child: const Text(
                  'Upload optional synthetic business document',
                ),
              ),
          ],
        ),
      ),
    ),
    heading('Membership requests'),
    ...rows('business_memberships')
        .map((m) => info('Business ${m['business_id']}', m['status'])),
  ];
  List<Widget> adminApplications() => [
    heading('Review applications'),
    for (final kind in ['technician', 'business', 'membership']) ...[
      heading('${kind[0].toUpperCase()}${kind.substring(1)} applications'),
      ...rows(
        {
          'technician': 'technician_profiles',
          'business': 'businesses',
          'membership': 'business_memberships',
        }[kind]!,
      ).map(
        (r) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r['name'] ?? person(r['technician_id'])),
                Text('Status: ${r['status']}'),
                if (kind == 'technician') ...[
                  Text(
                    'Experience: ${r['experience_years']} years · ${r['specialization']}',
                  ),
                  ...rows('technician_documents')
                      .where((d) => d['technician_id'] == r['technician_id'])
                      .map(
                        (d) => TextButton(
                          onPressed: () => run(
                            () => viewImage(
                              'technician-verification',
                              d['object_path'],
                            ),
                          ),
                          child: const Text(
                            'Review synthetic verification image',
                          ),
                        ),
                      ),
                ],
                if (kind == 'business') ...[
                  Text(
                    '${r['contact_name']} · ${r['email']} · ${r['mobile']}\n${r['address']}',
                  ),
                  ...rows('business_documents')
                      .where((d) => d['business_id'] == r['id'])
                      .map(
                        (d) => TextButton(
                          onPressed: () => run(
                            () => viewImage(
                              'business-verification',
                              d['object_path'],
                            ),
                          ),
                          child: const Text('Review business image'),
                        ),
                      ),
                ],
                Wrap(
                  spacing: 8,
                  children: [
                    for (final status in ['approved', 'rejected', 'suspended'])
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => review(kind, r['id'], status),
                        child: Text(status),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  ];
  String person(String? id) =>
      rows('profiles').where((p) => p['id'] == id).firstOrNull?['full_name'] ??
      id ??
      'Application';

  Future<void> editProfile() async {
    final name = TextEditingController(text: profile!.name),
        mobile = TextEditingController(text: profile!.mobile);
    await form(
      'Edit profile',
      [
        input(name, 'Full name', validator: Validators.name),
        input(mobile, 'Mobile', validator: Validators.mobile),
      ],
      () => repository.call('update_my_profile', {
        'p_name': name.text.trim(),
        'p_mobile': mobile.text.trim(),
      }),
    );
    name.dispose();
    mobile.dispose();
  }

  Future<void> editTechnician() async {
    final current = rows('technician_profiles').firstOrNull;
    final years = TextEditingController(
          text: '${current?['experience_years'] ?? 0}',
        ),
        special = TextEditingController(text: current?['specialization'] ?? '');
    final categories = rows('technician_skills')
            .map((r) => r['category_id'] as String)
            .toSet(),
        areas = rows('technician_service_areas')
            .map((r) => r['area_id'] as String)
            .toSet();
    await form(
      'Qualifications',
      [
        input(
          years,
          'Years of experience',
          validator: (v) {
            final n = int.tryParse(v ?? '');
            return n == null || n < 0 || n > 60 ? 'Enter 0–60' : null;
          },
        ),
        input(special, 'Specialization', required: false),
        choices('Skills / categories', rows('service_categories'), categories),
        choices('Service areas', rows('service_areas'), areas),
        const Text('Changes require admin review again.'),
      ],
      () async {
        if (categories.isEmpty || areas.isEmpty) {
          throw const PostgrestException(
            message: 'Choose at least one skill and area',
          );
        }
        await repository.call('submit_technician_details', {
          'p_experience': int.parse(years.text),
          'p_specialization': special.text,
          'p_categories': categories.toList(),
          'p_areas': areas.toList(),
        });
      },
    );
    years.dispose();
    special.dispose();
  }

  Future<void> registerBusiness() async {
    final values = {
      for (final key in ['Name', 'Contact name', 'Email', 'Mobile', 'Address'])
        key: TextEditingController(),
    };
    final categories = <String>{}, areas = <String>{};
    await form(
      'Register repair business',
      [
        for (final e in values.entries)
          input(
            e.value,
            e.key,
            validator: e.key == 'Email'
                ? Validators.email
                : e.key == 'Mobile'
                ? Validators.mobile
                : null,
          ),
        choices('Service categories', rows('service_categories'), categories),
        choices('Service areas', rows('service_areas'), areas),
      ],
      () async {
        if (categories.isEmpty || areas.isEmpty) {
          throw const PostgrestException(
            message: 'Select categories and areas',
          );
        }
        await repository.call('register_business', {
          'p_name': values['Name']!.text,
          'p_contact': values['Contact name']!.text,
          'p_email': values['Email']!.text,
          'p_mobile': values['Mobile']!.text,
          'p_address': values['Address']!.text,
          'p_categories': categories.toList(),
          'p_areas': areas.toList(),
        });
      },
    );
    for (final c in values.values) {
      c.dispose();
    }
  }

  Future<void> associateBusiness() async {
    await run(() async {
      final list = List<Map<String, dynamic>>.from(
        await repository.client.rpc('business_directory') as List,
      );
      if (!mounted) return;
      String? selected;
      await form(
        'Request association',
        [
          if (list.isEmpty)
            const Text(
              'No approved businesses yet. You can continue independently.',
            ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            items: list
                .map(
                  (r) => DropdownMenuItem(
                    value: r['id'] as String,
                    child: Text(r['name']),
                  ),
                )
                .toList(),
            onChanged: (v) => selected = v,
            validator: (v) => v == null ? 'Select a business' : null,
          ),
        ],
        () => repository.call('request_business_membership', {
          'p_business': selected,
        }),
      );
    });
  }

  Future<void> addAddress() async {
    final label = TextEditingController(text: 'Home'),
        address = TextEditingController(),
        pin = TextEditingController();
    String? area;
    await form(
      'Save address',
      [
        input(label, 'Label'),
        input(address, 'Full address'),
        input(
          pin,
          'Pincode',
          validator: (v) =>
              RegExp(r'^\d{6}$').hasMatch(v ?? '') ? null : 'Enter six digits',
        ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Service area'),
          items: rows('service_areas')
              .map(
                (r) => DropdownMenuItem(
                  value: r['id'] as String,
                  child: Text(r['name']),
                ),
              )
              .toList(),
          onChanged: (v) => area = v,
          validator: (v) => v == null ? 'Choose an area' : null,
        ),
      ],
      () => repository.call('add_address', {
        'p_label': label.text,
        'p_address': address.text,
        'p_area': area,
        'p_pincode': pin.text,
      }),
    );
    label.dispose();
    address.dispose();
    pin.dispose();
  }

  Future<void> review(String kind, String id, String status) async {
    final reason = TextEditingController();
    await form(
      'Mark $kind $status',
      [input(reason, 'Review reason')],
      () => repository.call('review_application', {
        'p_kind': kind,
        'p_id': id,
        'p_status': status,
        'p_note': reason.text,
      }),
    );
    reason.dispose();
  }

  Future<void> suspend(Map<String, dynamic> row) async {
    final reason = TextEditingController();
    await form(
      'Update account access',
      [Text(row['full_name']), input(reason, 'Reason')],
      () => repository.call('set_account_suspension', {
        'p_id': row['id'],
        'p_suspended': !row['suspended'],
        'p_reason': reason.text,
      }),
    );
    reason.dispose();
  }

  Widget input(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    bool required = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      validator:
          validator ??
          (required
              ? (v) =>
                    (v?.trim().length ?? 0) < 2 ? 'Complete this field' : null
              : null),
    ),
  );
  Widget choices(
    String label,
    List<Map<String, dynamic>> items,
    Set<String> selected,
  ) => StatefulBuilder(
    builder: (context, update) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label),
        Wrap(
          spacing: 6,
          children: items
              .map(
                (r) => FilterChip(
                  label: Text(r['name']),
                  selected: selected.contains(r['id']),
                  onSelected: (yes) => update(() {
                    if (yes) {
                      selected.add(r['id']);
                    } else {
                      selected.remove(r['id']);
                    }
                  }),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 16),
      ],
    ),
  );
  Future<void> form(
    String title,
    List<Widget> fields,
    Future<void> Function() save,
  ) async {
    final key = GlobalKey<FormState>();
    bool saving = false;
    String? failure;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Form(
                  key: key,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [...fields, if (failure != null) Text(failure!)],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (!key.currentState!.validate()) return;
                        update(() {
                          saving = true;
                          failure = null;
                        });
                        try {
                          await save();
                          if (ctx.mounted) Navigator.pop(ctx);
                          await load();
                        } catch (e) {
                          if (ctx.mounted) {
                            update(() {
                              saving = false;
                              failure = humanError(e);
                            });
                          }
                        }
                      },
                child: Text(saving ? 'Saving…' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> upload(String bucket, {String? business}) async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 80,
    );
    if (image == null) return;
    final bytes = await image.readAsBytes();
    if (bytes.length > (bucket == 'profile-photos' ? 2097152 : 5242880)) {
      throw const PostgrestException(
        message: 'Image exceeds the upload size limit',
      );
    }
    final png =
        bytes.length > 8 &&
        bytes[0] == 137 &&
        bytes[1] == 80 &&
        bytes[2] == 78 &&
        bytes[3] == 71;
    final result = await repository.client.functions.invoke(
      'validate-upload',
      body: bytes,
      headers: {
        'Content-Type': png ? 'image/png' : 'image/jpeg',
        'x-filename': png ? 'image.png' : 'image.jpg',
        'x-bucket': bucket,
        'x-business-id': ?business,
      },
    );
    if (result.status != 201) {
      throw const PostgrestException(message: 'Upload failed');
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Image uploaded securely.')));
    }
  }

  Future<void> viewProfilePhoto() async {
    final files = await repository.client.storage
        .from('profile-photos')
        .list(
          path: profile!.id,
          searchOptions: const SearchOptions(
            sortBy: SortBy(column: 'created_at', order: 'desc'),
            limit: 1,
          ),
        );
    if (files.isEmpty) {
      throw const PostgrestException(message: 'No profile photo uploaded yet');
    }
    await viewImage('profile-photos', '${profile!.id}/${files.first.name}');
  }

  Future<void> viewImage(String bucket, String path) async {
    final Uint8List bytes = await repository.client.storage
        .from(bucket)
        .download(path);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Private image'),
        content: Image.memory(
          bytes,
          errorBuilder: (_, error, stack) =>
              const Text('Unable to display this image'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
