// lib/src/features/dashboard/presentation/vendor_dashboard.dart
//
// Vendor home, rebuilt as a "command center":
//  1. Performance hero   - revenue / orders for Today, 7 days or Month, plus a 7-day sparkline
//  2. Needs attention    - new orders (accept in one tap) and low-stock alerts
//  3. Order pipeline     - how many orders are New / Preparing / Ready / On the way right now
//  4. Recent orders      - colour-striped cards with an inline Accept for pending ones
//  5. Shortcuts          - grouped by job (Sell, Grow, Operate) instead of one flat grid
//
// Every number comes from endpoints the app already used; each request fails on its own so one
// slow call never blanks the whole page.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/services/local_storage.dart';
import '../../auth/data/auth_api.dart';
import '../../../core/services/push_notification_service.dart';
import '../../../core/services/notification_watcher_service.dart';
import '../../../core/services/incoming_order_service.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../orders/data/orders_api.dart';
import 'dashboard_widgets.dart';

String _greeting() {
  final hour = DateTime.now().hour;
  if (hour < 12) return 'Good morning';
  if (hour < 17) return 'Good afternoon';
  return 'Good evening';
}

class VendorDashboardScreen extends StatefulWidget {
  const VendorDashboardScreen({super.key});
  @override
  State<VendorDashboardScreen> createState() => _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends State<VendorDashboardScreen> {
  static const _periods = ['Today', '7 days', 'Month'];

  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _orders = []; // newest first, up to 100
  int _lowStock = 0;
  Map<String, dynamic>? _week; // /analytics/sales?period=week
  Map<String, dynamic>? _month; // /analytics/sales?period=month
  String _businessName = '';
  bool _loading = true;
  bool _failed = false;
  int _period = 0;
  int _navIndex = 0;
  final Set<String> _accepting = {};

  @override
  void initState() {
    super.initState();
    _loadProfileName();
    _load();
    _refreshUnreadCount();
  }

  Future<void> _loadProfileName() async {
    final p = await LocalStorage.getVendorProfile();
    if (p == null) return;
    String pick(Map m) => (m['business_name'] ?? '').toString().trim();
    var name = pick(p);
    if (name.isEmpty) {
      for (final k in ['roleData', 'profile', 'vendor', 'user']) {
        final v = p[k];
        if (v is Map && pick(v).isNotEmpty) {
          name = pick(v);
          break;
        }
      }
    }
    if (name.isNotEmpty && mounted) setState(() => _businessName = name);
  }

  // Lightweight background fetch just to populate the badge; fails silently.
  Future<void> _refreshUnreadCount() async {
    try {
      final res = await ApiClient.dio
          .get('/vendors/notifications', queryParameters: {'page': 1, 'limit': 100});
      final data = res.data;
      final List<dynamic> raw =
          data is Map ? (data['notifications'] as List? ?? []) : (data as List? ?? []);
      notificationUnreadCount.value = raw.where((n) {
        final v = n is Map ? n['is_read'] : null;
        return !(v == 1 || v == true);
      }).length;
    } catch (_) {}
  }

  /// Runs a request; returns null instead of throwing so the others still land.
  Future<T?> _try<T>(Future<T> Function() call) async {
    try {
      return await call();
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = _orders.isEmpty && _stats.isEmpty);
    final r = await Future.wait<dynamic>([
      _try(() => ApiClient.dio.get('/vendors/dashboard/stats')),
      _try(() => ApiClient.dio.get('/vendors/orders', queryParameters: {'limit': '100', 'page': '1'})),
      _try(() => ApiClient.dio.get('/vendors/low-stock')),
      _try(() => ApiClient.dio.get('/vendors/analytics/sales', queryParameters: {'period': 'week'})),
      _try(() => ApiClient.dio.get('/vendors/analytics/sales', queryParameters: {'period': 'month'})),
    ]);
    if (!mounted) return;
    final stats = r[0]?.data;
    final orders = r[1]?.data;
    final low = r[2]?.data;
    final week = r[3]?.data;
    final month = r[4]?.data;
    setState(() {
      if (stats is Map) _stats = Map<String, dynamic>.from(stats);
      if (orders is List) {
        _orders = orders.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      if (low is List) _lowStock = low.length;
      if (week is Map) _week = Map<String, dynamic>.from(week);
      if (month is Map) _month = Map<String, dynamic>.from(month);
      _failed = r[0] == null && r[1] == null; // nothing loaded at all
      _loading = false;
    });
  }

  Future<void> _logout() async {
    // Must run BEFORE clearAll(): needs the still-present auth token. Best-effort.
    await PushNotificationService.unregisterToken();
    try {
      await VendorAuthApi.logout();
    } catch (_) {}
    NotificationWatcherService.instance.reset();
    IncomingOrderService.instance.reset();
    await LocalStorage.clearAll();
    if (mounted) context.go('/login');
  }

  Future<void> _accept(Map<String, dynamic> order) async {
    final id = (order['order_id'] ?? '').toString();
    if (id.isEmpty || _accepting.contains(id)) return;
    setState(() => _accepting.add(id));
    try {
      await OrdersApi.updateStatus(id, 'confirmed');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Order ${order['order_number'] ?? ''} accepted'),
        behavior: SnackBarBehavior.floating,
      ));
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(friendlyError(e)),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _accepting.remove(id));
    }
  }

  // ── Derived numbers ────────────────────────────────────────────────────────
  DateTime? _created(Map<String, dynamic> o) => DateTime.tryParse('${o['created_at']}')?.toLocal();

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  List<Map<String, dynamic>> get _pending =>
      _orders.where((o) => '${o['order_status']}'.toLowerCase() == 'pending').toList();

  /// Delivered revenue per day for the last 7 days, oldest first.
  List<double> get _last7 {
    final today = DateTime.now();
    final out = List<double>.filled(7, 0);
    for (final o in _orders) {
      if ('${o['order_status']}'.toLowerCase() != 'delivered') continue;
      final d = _created(o);
      if (d == null) continue;
      final days = DateTime(today.year, today.month, today.day).difference(DateTime(d.year, d.month, d.day)).inDays;
      if (days >= 0 && days < 7) out[6 - days] += dashNum(o['total_amount']);
    }
    return out;
  }

  ({double revenue, int orders, double? avg}) get _perf {
    if (_period == 0) {
      final now = DateTime.now();
      var revenue = 0.0;
      var delivered = 0;
      var count = 0;
      for (final o in _orders) {
        final d = _created(o);
        if (d == null || !_sameDay(d, now)) continue;
        final s = '${o['order_status']}'.toLowerCase();
        if (s == 'canceled' || s == 'cancelled') continue;
        count++;
        if (s == 'delivered') {
          delivered++;
          revenue += dashNum(o['total_amount']);
        }
      }
      return (revenue: revenue, orders: count, avg: delivered > 0 ? revenue / delivered : null);
    }
    final src = _period == 1 ? _week : _month;
    return (revenue: dashNum(src?['revenue']), orders: dashNum(src?['orderCount']).round(), avg: null);
  }

  int _count(Set<String> statuses) =>
      _orders.where((o) => statuses.contains('${o['order_status']}'.toLowerCase())).length;

  // ── UI ─────────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      appBar: _buildAppBar(context, cs),
      body: RefreshIndicator(
        onRefresh: _load,
        color: cs.primary,
        child: _loading
            ? const _DashboardSkeleton()
            : _failed
                ? _buildOffline()
                : _buildContent(context, cs),
      ),
      bottomNavigationBar: _buildBottomNav(context),
    );
  }

  Widget _buildOffline() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          const Icon(Icons.cloud_off_rounded, size: 56, color: AppColors.muted),
          const SizedBox(height: 16),
          const Text("Can't reach the server",
              textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Check your connection, then pull down to retry.',
              textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted)),
          const SizedBox(height: 20),
          Center(child: FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Try again'))),
        ],
      );

  Widget _buildContent(BuildContext context, ColorScheme cs) {
    final perf = _perf;
    final pending = _pending;
    final pendingCount = (_stats['pendingOrders'] is num) ? (_stats['pendingOrders'] as num).toInt() : pending.length;
    final oldestPending = pending.isEmpty ? null : pending.last; // list is newest-first
    final recent = _orders.take(6).toList();

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        PerformanceCard(
          periods: _periods,
          selected: _period,
          onSelect: (i) => setState(() => _period = i),
          revenue: perf.revenue,
          orders: perf.orders,
          avgOrder: perf.avg,
          last7Days: _last7,
          loading: false,
        ),

        // 2. Needs attention
        const DashSection(title: 'Needs your attention'),
        if (pendingCount > 0)
          AttentionCard(
            icon: Icons.notifications_active_rounded,
            color: AppColors.warning,
            title: pendingCount == 1 ? '1 new order waiting' : '$pendingCount new orders waiting',
            subtitle: oldestPending != null
                ? 'Oldest: ${oldestPending['order_number'] ?? ''} - ${dashTimeAgo('${oldestPending['created_at']}')}'
                : 'Customers are waiting for you to accept',
            actionLabel: oldestPending != null ? 'Accept oldest' : 'Review',
            busy: oldestPending != null && _accepting.contains('${oldestPending['order_id']}'),
            onAction: () => oldestPending != null ? _accept(oldestPending) : context.push('/orders'),
          ),
        if (_lowStock > 0)
          AttentionCard(
            icon: Icons.inventory_2_rounded,
            color: AppColors.danger,
            title: _lowStock == 1 ? '1 product is low on stock' : '$_lowStock products are low on stock',
            subtitle: 'Restock before customers see them as unavailable',
            actionLabel: 'Restock',
            onAction: () => context.push('/inventory'),
          ),
        if (pendingCount == 0 && _lowStock == 0) const AllClearCard(),

        // 3. Pipeline
        DashSection(title: 'Order pipeline', action: 'All orders', onAction: () => context.push('/orders')),
        PipelineRow(
          onTap: () => context.push('/orders'),
          stages: [
            PipelineStage('New', Icons.fiber_new_rounded, AppColors.warning, _count({'pending'})),
            PipelineStage('Preparing', Icons.soup_kitchen_rounded, AppColors.violet, _count({'confirmed', 'preparing', 'processing'})),
            PipelineStage('Ready', Icons.check_box_rounded, const Color(0xFF0D9488), _count({'ready'})),
            PipelineStage('On the way', Icons.delivery_dining_rounded, const Color(0xFF4F46E5),
                _count({'dispatched', 'in_transit', 'out_for_delivery'})),
          ],
        ),

        // 4. Recent orders
        DashSection(title: 'Recent orders', action: 'View all', onAction: () => context.push('/orders')),
        if (recent.isEmpty)
          const AppEmpty(icon: Icons.receipt_long_outlined, message: 'No orders yet. They will show up here.')
        else
          ...recent.map((o) {
            final isPending = '${o['order_status']}'.toLowerCase() == 'pending';
            final id = '${o['order_id']}';
            return RecentOrderTile(
              order: o,
              onTap: () => context.push('/orders/$id'),
              onAccept: isPending ? () => _accept(o) : null,
              accepting: _accepting.contains(id),
            );
          }),

        // 5. Business snapshot
        const DashSection(title: 'Business snapshot'),
        Row(children: [
          Expanded(child: _statTile(cs, Icons.receipt_long_rounded, 'All orders', '${dashNum(_stats['totalOrders']).round()}', cs.primary)),
          const SizedBox(width: 10),
          Expanded(child: _statTile(cs, Icons.payments_rounded, 'Lifetime revenue', dashKes(dashNum(_stats['revenue'])), const Color(0xFF10B981))),
          const SizedBox(width: 10),
          Expanded(child: _statTile(cs, Icons.inventory_2_rounded, 'Products', '${dashNum(_stats['totalProducts']).round()}', const Color(0xFF8B5CF6))),
        ]),

        // 6. Shortcuts
        const DashSection(title: 'Manage your business'),
        ShortcutGroup(title: 'Sell', items: [
          ShortcutItem(Icons.receipt_long_rounded, 'Orders', cs.primary, () => context.push('/orders')),
          ShortcutItem(Icons.fastfood_rounded, 'Products', const Color(0xFF06B6D4), () => context.push('/products')),
          ShortcutItem(Icons.inventory_2_rounded, 'Inventory', const Color(0xFF8B5CF6), () => context.push('/inventory')),
          ShortcutItem(Icons.local_offer_rounded, 'Promos', const Color(0xFFEC4899), () => context.push('/promotions')),
        ]),
        ShortcutGroup(title: 'Grow', items: [
          ShortcutItem(Icons.bar_chart_rounded, 'Analytics', const Color(0xFF10B981), () => context.push('/analytics')),
          ShortcutItem(Icons.payments_rounded, 'Payments', const Color(0xFF14B8A6), () => context.push('/transactions')),
          ShortcutItem(Icons.star_rounded, 'Reviews', const Color(0xFFFBBF24), () => context.push('/reviews')),
        ]),
        ShortcutGroup(title: 'Operate', items: [
          ShortcutItem(Icons.storefront_rounded, 'Outlets', const Color(0xFFF59E0B), () => context.push('/outlets')),
          ShortcutItem(Icons.delivery_dining_rounded, 'Riders', const Color(0xFFEF4444), () => context.push('/riders')),
          ShortcutItem(Icons.support_agent_rounded, 'Support', const Color(0xFF64748B), () => context.push('/support')),
        ]),
      ],
    );
  }

  Widget _statTile(ColorScheme cs, IconData icon, String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: color)),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: cs.onSurface.withValues(alpha: 0.55))),
      ]),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, ColorScheme cs) {
    final initial = _businessName.isNotEmpty ? _businessName[0].toUpperCase() : 'V';
    return AppBar(
      titleSpacing: 16,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_greeting(),
              style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6), fontWeight: FontWeight.w500)),
          Text(
            _businessName.isNotEmpty ? _businessName : 'Your business',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      actions: [
        ValueListenableBuilder<int>(
          valueListenable: notificationUnreadCount,
          builder: (_, count, __) => IconButton(
            icon: count > 0
                ? Badge(label: Text(count > 99 ? '99+' : '$count'), child: const Icon(Icons.notifications_outlined))
                : const Icon(Icons.notifications_outlined),
            onPressed: () => context.push('/notifications'),
            tooltip: 'Notifications',
          ),
        ),
        PopupMenuButton(
          icon: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xFF10B981),
            child: Text(initial, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
          ),
          itemBuilder: (_) => [
            PopupMenuItem(
              onTap: () => context.push('/settings'),
              child: const Row(children: [Icon(Icons.settings_outlined, size: 18), SizedBox(width: 12), Text('Settings')]),
            ),
            PopupMenuItem(
              onTap: _logout,
              child: const Row(children: [
                Icon(Icons.logout, size: 18, color: Color(0xFFEF4444)),
                SizedBox(width: 12),
                Text('Logout', style: TextStyle(color: Color(0xFFEF4444))),
              ]),
            ),
          ],
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    return NavigationBar(
      selectedIndex: _navIndex,
      onDestinationSelected: (i) {
        setState(() => _navIndex = i);
        switch (i) {
          case 1:
            context.push('/orders');
            break;
          case 2:
            context.push('/products');
            break;
          case 3:
            context.push('/analytics');
            break;
        }
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard_rounded), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long_rounded), label: 'Orders'),
        NavigationDestination(icon: Icon(Icons.inventory_2_outlined), selectedIcon: Icon(Icons.inventory_2_rounded), label: 'Products'),
        NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart_rounded), label: 'Analytics'),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Skeleton loader
// ─────────────────────────────────────────────────────────────────────────────
class _DashboardSkeleton extends StatefulWidget {
  const _DashboardSkeleton();

  @override
  State<_DashboardSkeleton> createState() => _DashboardSkeletonState();
}

class _DashboardSkeletonState extends State<_DashboardSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.3, end: 0.85).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _block(context, height: 240, radius: 26),
          const SizedBox(height: 18),
          _block(context, width: 160, height: 18, radius: 8),
          _block(context, height: 70, radius: 18),
          const SizedBox(height: 18),
          Row(children: List.generate(4, (i) => Expanded(child: Padding(padding: EdgeInsets.only(right: i < 3 ? 8 : 0), child: _block(context, height: 84, radius: 16))))),
          const SizedBox(height: 18),
          ...List.generate(3, (_) => _block(context, height: 92, radius: 18)),
        ],
      ),
    );
  }

  Widget _block(BuildContext context, {double? width, double height = 100, double radius = 12}) {
    final base = Theme.of(context).colorScheme.onSurface;
    return Container(
      width: width,
      height: height,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: base.withValues(alpha: _anim.value * 0.12), borderRadius: BorderRadius.circular(radius)),
    );
  }
}
