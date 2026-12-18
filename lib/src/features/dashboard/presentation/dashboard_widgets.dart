// lib/src/features/dashboard/presentation/dashboard_widgets.dart
//
// Building blocks for the vendor home ("command center"). Pure presentation: every widget takes
// plain values and callbacks, so the screen file stays about data and navigation.

import 'package:flutter/material.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

double dashNum(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0.0;
}

/// 1,250 -> "1.3K", 2,400,000 -> "2.4M". Small numbers stay whole.
String dashCompact(num n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 10000) return '${(n / 1000).toStringAsFixed(0)}K';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return n.toStringAsFixed(0);
}

/// "KES 12,450" with thousands separators.
String dashKes(num n) {
  final s = n.round().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return 'KES $buf';
}

String dashTimeAgo(String raw) {
  final dt = DateTime.tryParse(raw)?.toLocal();
  if (dt == null) return '';
  final d = DateTime.now().difference(dt);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 7) return '${d.inDays}d ago';
  return '${dt.day}/${dt.month}/${dt.year}';
}

// ─────────────────────────────────────────────────────────────────────────────
//  Section title
// ─────────────────────────────────────────────────────────────────────────────
class DashSection extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const DashSection({super.key, required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: cs.onSurface)),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Text(action!,
                  style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Sparkline (no chart package needed)
// ─────────────────────────────────────────────────────────────────────────────
class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  _SparklinePainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final maxV = values.reduce((a, b) => a > b ? a : b);
    final top = maxV <= 0 ? 1.0 : maxV;
    final dx = size.width / (values.length - 1);
    Offset pt(int i) => Offset(i * dx, size.height - 4 - (values[i] / top) * (size.height - 10));

    final line = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p0 = pt(i - 1), p1 = pt(i);
      final mid = (p0.dx + p1.dx) / 2;
      line.cubicTo(mid, p0.dy, mid, p1.dy, p1.dx, p1.dy);
    }
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(pt(values.length - 1), 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) => old.values != values || old.color != color;
}

class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;
  const Sparkline({super.key, required this.values, required this.color, this.height = 56});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _SparklinePainter(values, color)),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  Performance hero
// ─────────────────────────────────────────────────────────────────────────────
class PerformanceCard extends StatelessWidget {
  final List<String> periods;
  final int selected;
  final ValueChanged<int> onSelect;
  final double revenue;
  final int orders;
  final double? avgOrder; // only meaningful for "today"
  final List<double> last7Days;
  final bool loading;
  const PerformanceCard({
    super.key,
    required this.periods,
    required this.selected,
    required this.onSelect,
    required this.revenue,
    required this.orders,
    required this.avgOrder,
    required this.last7Days,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF064E3B), Color(0xFF0B7A5A), Color(0xFF10B981)],
        ),
        boxShadow: [
          BoxShadow(color: const Color(0xFF10B981).withValues(alpha: 0.30), blurRadius: 26, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            for (var i = 0; i < periods.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: GestureDetector(
                  onTap: () => onSelect(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: i == selected ? Colors.white : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      periods[i],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: i == selected ? const Color(0xFF064E3B) : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          Text('Revenue (delivered orders)',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Text(
              loading ? 'KES --' : dashKes(revenue),
              key: ValueKey('$selected-$revenue-$loading'),
              style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: -1),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            _pill(Icons.receipt_long_rounded, loading ? '--' : '$orders orders'),
            if (avgOrder != null) ...[
              const SizedBox(width: 8),
              _pill(Icons.show_chart_rounded, loading ? '--' : 'Avg ${dashKes(avgOrder!)}'),
            ],
          ]),
          const SizedBox(height: 14),
          Sparkline(values: last7Days, color: Colors.white),
          const SizedBox(height: 4),
          Text('Last 7 days',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: Colors.white),
          const SizedBox(width: 5),
          Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
//  "Needs your attention"
// ─────────────────────────────────────────────────────────────────────────────
class AttentionCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;
  final bool busy;
  const AttentionCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.6))),
          ]),
        ),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: busy ? null : onAction,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            minimumSize: const Size(0, 36),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
      ]),
    );
  }
}

class AllClearCard extends StatelessWidget {
  const AllClearCard({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.success.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        const Icon(Icons.check_circle_rounded, color: AppColors.success),
        const SizedBox(width: 12),
        Expanded(
          child: Text('You are all caught up. No new orders or low stock.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: cs.onSurface.withValues(alpha: 0.75))),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Order pipeline
// ─────────────────────────────────────────────────────────────────────────────
class PipelineStage {
  final String label;
  final IconData icon;
  final Color color;
  final int count;
  const PipelineStage(this.label, this.icon, this.color, this.count);
}

class PipelineRow extends StatelessWidget {
  final List<PipelineStage> stages;
  final VoidCallback onTap;
  const PipelineRow({super.key, required this.stages, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      for (var i = 0; i < stages.length; i++) ...[
        Expanded(
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: stages[i].color.withValues(alpha: stages[i].count > 0 ? 0.12 : 0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: stages[i].color.withValues(alpha: stages[i].count > 0 ? 0.4 : 0.15)),
              ),
              child: Column(children: [
                Icon(stages[i].icon, size: 18, color: stages[i].color),
                const SizedBox(height: 6),
                Text('${stages[i].count}',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: stages[i].color)),
                const SizedBox(height: 1),
                Text(stages[i].label,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: stages[i].color.withValues(alpha: 0.9))),
              ]),
            ),
          ),
        ),
        if (i < stages.length - 1) const SizedBox(width: 8),
      ],
    ]);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Shortcuts, grouped by job
// ─────────────────────────────────────────────────────────────────────────────
class ShortcutItem {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const ShortcutItem(this.icon, this.label, this.color, this.onTap);
}

class ShortcutGroup extends StatelessWidget {
  final String title;
  final List<ShortcutItem> items;
  const ShortcutGroup({super.key, required this.title, required this.items});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 8),
          child: Text(title.toUpperCase(),
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: cs.onSurface.withValues(alpha: 0.5))),
        ),
        Row(children: [
          for (var i = 0; i < items.length; i++) ...[
            Expanded(
              child: InkWell(
                onTap: items[i].onTap,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(color: items[i].color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(12)),
                      child: Icon(items[i].icon, size: 20, color: items[i].color),
                    ),
                    const SizedBox(height: 7),
                    Text(items[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
            if (i < items.length - 1) const SizedBox(width: 8),
          ],
          // Keep tiles the same width when a row has fewer than four.
          for (var k = items.length; k < 4; k++) ...[const SizedBox(width: 8), const Expanded(child: SizedBox())],
        ]),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Recent order
// ─────────────────────────────────────────────────────────────────────────────
class RecentOrderTile extends StatelessWidget {
  final Map<String, dynamic> order;
  final VoidCallback onTap;
  final VoidCallback? onAccept; // shown only for pending orders
  final bool accepting;
  const RecentOrderTile({super.key, required this.order, required this.onTap, this.onAccept, this.accepting = false});

  String _summary() {
    final items = order['items'] ?? order['order_items'];
    if (items is List && items.isNotEmpty) {
      final first = items.first;
      final name = first is Map ? (first['product_name'] ?? '').toString() : '';
      final qty = first is Map ? (first['quantity'] ?? 1).toString() : '1';
      final more = items.length > 1 ? ' +${items.length - 1} more' : '';
      if (name.isNotEmpty) return '$qty x $name$more';
    }
    final addr = (order['delivery_address'] ?? '').toString();
    return addr.isNotEmpty ? addr : 'Order details';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final status = (order['order_status'] ?? 'pending').toString();
    final color = AppTheme.statusColor(status);
    final number = (order['order_number'] ?? '#--').toString();
    final amount = dashNum(order['total_amount']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 5, color: color), // status stripe: scan the list by colour
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(number, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    ),
                    Text(dashKes(amount), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: cs.primary)),
                  ]),
                  const SizedBox(height: 4),
                  Text(_summary(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: cs.onSurface.withValues(alpha: 0.65))),
                  const SizedBox(height: 10),
                  Row(children: [
                    StatusBadge(status: status),
                    const SizedBox(width: 8),
                    Text(dashTimeAgo((order['created_at'] ?? '').toString()),
                        style: TextStyle(fontSize: 11.5, color: cs.onSurface.withValues(alpha: 0.5))),
                    const Spacer(),
                    if (onAccept != null)
                      FilledButton(
                        onPressed: accepting ? null : onAccept,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          minimumSize: const Size(0, 32),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: accepting
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Accept', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                      ),
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
