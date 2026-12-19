import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A short, navigation-only introduction. It never changes business records.
class WorkspaceTourStep {
  const WorkspaceTourStep(this.title, this.description, {this.module});
  final String title, description;
  final String? module;
}

const workspaceTourSteps = <WorkspaceTourStep>[
  WorkspaceTourStep('Welcome to InfitBooks', 'Let’s take a quick look around your new workspace. We’ll show you where everything is, so you can start with confidence.'),
  WorkspaceTourStep('Choose your company', 'This is your active company. Use this selector to work in the correct company before creating any records.'),
  WorkspaceTourStep('Your business at a glance', 'Open Dashboard to see invoices, payments and expenses. Use the period filters to review your business.', module: 'dashboard'),
  WorkspaceTourStep('Set up your company', 'Open Settings to add your company details, logo, document design and numbering before creating documents.', module: 'settings'),
  WorkspaceTourStep('Add your customers', 'Open Customers to create customer profiles and keep billing and account details together.', module: 'customers'),
  WorkspaceTourStep('Manage your projects', 'Open Projects to manage jobs, estimates, quotations, LPOs, invoices and project files.', module: 'projects'),
  WorkspaceTourStep('Track your payments', 'Open Finance to record receipts, allocate payments and review outstanding invoices.', module: 'finance'),
  WorkspaceTourStep('Record your expenses', 'Open Expenses to track material and administrative costs and keep supporting receipts.', module: 'expenses'),
  WorkspaceTourStep('Prepare electronic invoices', 'Open E-Invoicing to review eligible tax invoices and connect an approved service provider when ready.', module: 'einvoicing'),
  WorkspaceTourStep('Review your performance', 'Open Reports to understand sales, costs and balances. You’re ready to start exploring InfitBooks!', module: 'reports'),
];

String workspaceTourStorageKey(String userId, int companyId) =>
    'infit.welcome-tour.v1.$userId.$companyId.dismissed';

/// One spotlight and one small callout. The workspace remains mounted beneath
/// this layer. Only the explicit target proxy and tour actions accept taps.
class WorkspaceTourLayer extends StatefulWidget {
  const WorkspaceTourLayer({
    super.key,
    required this.index,
    required this.displayName,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
    this.targetKey,
    this.onTargetTap,
    this.targetHint,
  });

  final int index;
  final String displayName;
  final GlobalKey? targetKey;
  final VoidCallback onNext, onBack, onSkip;
  final VoidCallback? onTargetTap;
  final String? targetHint;

  @override
  State<WorkspaceTourLayer> createState() => _WorkspaceTourLayerState();
}

class _WorkspaceTourLayerState extends State<WorkspaceTourLayer> {
  final _surface = GlobalKey();
  Rect? _target;
  bool _measureScheduled = false;
  bool _revealTarget = true;
  Size? _layoutSize;

  @override
  void didUpdateWidget(covariant WorkspaceTourLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetKey != widget.targetKey ||
        oldWidget.index != widget.index) {
      _target = null;
      _revealTarget = true;
    }
  }

  void _scheduleMeasure() {
    if (_measureScheduled) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted) return;
      final targetContext = widget.targetKey?.currentContext;
      final target = targetContext?.findRenderObject();
      final surface = _surface.currentContext?.findRenderObject();
      if (targetContext != null && _revealTarget) {
        _revealTarget = false;
        // Sidebar items can be below the visible area on shorter screens.
        Scrollable.ensureVisible(targetContext, duration: Duration.zero,
          alignment: 0.5).then((_) {
            if (!mounted) return;
            _scheduleMeasure();
            WidgetsBinding.instance.ensureVisualUpdate();
          });
      }
      Rect? rect;
      if (target is RenderBox && target.attached && target.hasSize &&
          surface is RenderBox && surface.attached && surface.hasSize) {
        final origin = surface.globalToLocal(target.localToGlobal(Offset.zero));
        final candidate = (origin & target.size).inflate(4)
            .intersect(Offset.zero & surface.size);
        if (!candidate.isEmpty && candidate.isFinite) rect = candidate;
      }
      if (_target != rect) setState(() => _target = rect);
    });
  }

  @override
  Widget build(BuildContext context) {
    final step = workspaceTourSteps[widget.index];
    final intro = widget.index == 0;
    final last = widget.index == workspaceTourSteps.length - 1;
    final name = widget.displayName.trim().split(RegExp(r'\s+')).first;
    final theme = Theme.of(context);
    _scheduleMeasure();
    return LayoutBuilder(builder: (context, constraints) {
      if (_layoutSize != constraints.biggest) {
        _layoutSize = constraints.biggest;
        _revealTarget = true;
      }
      _scheduleMeasure();
      return Stack(
        key: _surface,
        fit: StackFit.expand,
        children: [
          const ModalBarrier(dismissible: false, color: Colors.transparent),
          IgnorePointer(child: CustomPaint(
            painter: _SpotlightPainter(_target, theme.colorScheme.primary),
          )),
          if (_target != null && widget.onTargetTap != null)
            Positioned.fromRect(
              rect: _target!,
              child: Semantics(
                button: true,
                label: widget.targetHint ?? step.title,
                child: GestureDetector(
                  key: const ValueKey('welcome-tour-target'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTargetTap,
                ),
              ),
            ),
          CustomSingleChildLayout(
            delegate: _CalloutLayout(_target),
            child: FocusScope(
              autofocus: true,
              child: Material(
                key: const ValueKey('welcome-tour-card'),
                elevation: 12,
                color: theme.colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: theme.colorScheme.primary.withAlpha(45)),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (intro) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary.withAlpha(27),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(Icons.waving_hand_outlined,
                              size: 30, color: theme.colorScheme.primary),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (name.isNotEmpty)
                          Text('Hello, $name!', style: theme.textTheme.titleMedium),
                      ] else ...[
                        Text('Step ${widget.index} of ${workspaceTourSteps.length - 1}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: widget.index / (workspaceTourSteps.length - 1),
                          borderRadius: BorderRadius.circular(3),
                          minHeight: 4,
                        ),
                        const SizedBox(height: 14),
                      ],
                      Text(step.title, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text(step.description, style: theme.textTheme.bodyMedium),
                      if (widget.targetHint != null) ...[
                        const SizedBox(height: 10),
                        Text(widget.targetHint!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600)),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          TextButton(onPressed: widget.onSkip,
                            child: Text(intro ? 'Maybe later' : 'Skip tour')),
                          if (!intro)
                            TextButton(onPressed: widget.onBack, child: const Text('Back')),
                          FilledButton(
                            key: const ValueKey('welcome-tour-next'),
                            onPressed: widget.onNext,
                            child: Text(intro ? 'Start tour' : last ? 'Finish' : 'Next'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    });
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter(this.target, this.accent);
  final Rect? target;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final rect = target;
    final hole = rect == null ? null : RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final dimmed = hole == null ? full : Path.combine(
      PathOperation.difference, full, Path()..addRRect(hole),
    );
    canvas.drawPath(dimmed, Paint()..color = const Color(0x990A201B));
    if (hole != null) {
      canvas.drawRRect(hole, Paint()
        ..color = accent
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) =>
      oldDelegate.target != target || oldDelegate.accent != accent;
}

/// Prefer a callout beside a sidebar control, or above/below a header control.
/// Clamp the card into the window and let it scroll on very short displays.
class _CalloutLayout extends SingleChildLayoutDelegate {
  const _CalloutLayout(this.target);
  final Rect? target;
  static const margin = 12.0;
  static const gap = 14.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.max(0.0, math.min(348.0, constraints.maxWidth - 2 * margin));
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(0.0, constraints.maxHeight - 2 * margin),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final rect = target;
    var x = (size.width - childSize.width) / 2;
    var y = (size.height - childSize.height) / 2;
    if (rect != null) {
      if (rect.right + gap + childSize.width <= size.width - margin) {
        x = rect.right + gap;
        y = rect.center.dy - childSize.height / 2;
      } else if (rect.left - gap - childSize.width >= margin) {
        x = rect.left - gap - childSize.width;
        y = rect.center.dy - childSize.height / 2;
      } else {
        x = rect.center.dx - childSize.width / 2;
        if (rect.bottom + gap + childSize.height <= size.height - margin) {
          y = rect.bottom + gap;
        } else if (rect.top - gap - childSize.height >= margin) {
          y = rect.top - gap - childSize.height;
        } else {
          y = rect.center.dy < size.height / 2
              ? size.height - margin - childSize.height : margin;
        }
      }
    }
    return Offset(
      x.clamp(0.0, math.max(0.0, size.width - childSize.width)).toDouble(),
      y.clamp(0.0, math.max(0.0, size.height - childSize.height)).toDouble(),
    );
  }

  @override
  bool shouldRelayout(covariant _CalloutLayout oldDelegate) =>
      oldDelegate.target != target;
}
