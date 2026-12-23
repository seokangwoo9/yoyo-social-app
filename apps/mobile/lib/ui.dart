import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart'
    show CupertinoIcons, CupertinoPageRoute, CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'client.dart';

export 'dart:async';
export 'package:flutter/cupertino.dart'
    show
        CupertinoIcons,
        CupertinoActivityIndicator,
        CupertinoSwitch,
        CupertinoSearchTextField,
        CupertinoSlidingSegmentedControl,
        CupertinoButton;
export 'package:flutter/material.dart';
export 'package:flutter/services.dart';
export 'client.dart';

part 'wardrobe_art.dart';

class DiamondAmount extends StatelessWidget {
  const DiamondAmount(
    this.amount, {
    super.key,
    this.color,
    this.size = 16,
    this.signed = false,
  });
  final int amount;
  final Color? color;
  final double size;
  final bool signed;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        'assets/brand/diamond.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => Icon(
          Icons.diamond,
          size: size,
          color: color ?? const Color(0xffc08a2c),
        ),
      ),
      const SizedBox(width: 3),
      Text(
        '${signed && amount > 0 ? '+' : ''}$amount',
        style: TextStyle(color: color),
      ),
    ],
  );
}

const blue = Color(0xFF0099FF);
const red = Color(0xFFFF4142);
const green = Color(0xFF04CE83);
const muted = Color(0xFF858891);
const faint = Color(0xFFA6A9B1);
const white = Colors.white;
const maxScreenWidth = 760.0;
typedef CI = CupertinoIcons;
OverlayEntry? _noticeEntry;
Timer? _noticeTimer;

String shortTime(String value, {bool full = false}) {
  final stamp = DateTime.tryParse(value)?.toLocal();
  if (stamp == null) return value;
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(stamp.hour)}:${two(stamp.minute)}';
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(stamp.year, stamp.month, stamp.day)).inDays;
  if (days < 1) return time;
  final date = days == 1
      ? '昨天'
      : days < 7
      ? '星期${'一二三四五六日'[stamp.weekday - 1]}'
      : stamp.year == now.year
      ? '${two(stamp.month)}-${two(stamp.day)}'
      : '${stamp.year}-${two(stamp.month)}-${two(stamp.day)}';
  return full ? '$date $time' : date;
}

String durationText(int n) =>
    '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
String fileSize(int bytes) => bytes < 1024
    ? '$bytes B'
    : bytes < 1048576
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1048576).toStringAsFixed(1)} MB';
String nameOf(Data person) =>
    person.s('title', person.s('displayName', 'YOYO 用户'));
Widget officialName(
  Data person, {
  String prefix = '',
  String? label,
  TextStyle? style,
  int maxLines = 1,
  TextOverflow overflow = TextOverflow.ellipsis,
}) => Text.rich(
  TextSpan(
    children: [
      TextSpan(text: '$prefix${label ?? nameOf(person)}'),
      if (person.yes('official')) ...[
        const TextSpan(text: '  '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: SizedBox.square(
            dimension: 16,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Image.asset(
                  'assets/brand/verified.png',
                  width: 16,
                  height: 16,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
                Opacity(
                  opacity: 0,
                  child: Icon(Icons.workspace_premium_rounded, size: 16),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  ),
  maxLines: maxLines,
  overflow: overflow,
  style: style,
);
Color statusColor(String status) => switch (status) {
  '隐身' || '离线' => faint,
  '忙碌' || '请勿打扰' => red,
  '离开' => Colors.orange,
  _ => green,
};
String urlPart(String value) => Uri.encodeComponent(value);
bool matches(
  String q,
  Data row, [
  List<String> fields = const [
    'title',
    'displayName',
    'note',
    'number',
    'id',
    'bio',
    'body',
  ],
]) =>
    fields.any((k) => row.s(k).toLowerCase().contains(q.trim().toLowerCase()));

class Session extends InheritedNotifier<Client> {
  const Session({required Client client, required super.child, super.key})
    : super(notifier: client);
}

extension UI on BuildContext {
  Client get api => getInheritedWidgetOfExactType<Session>()!.notifier!;
  Client get app => dependOnInheritedWidgetOfExactType<Session>()!.notifier!;
  bool get dark => Theme.of(this).brightness == Brightness.dark;
  Color get paper => dark ? const Color(0xFF1D1D1F) : white;
  Color get ink => dark ? const Color(0xFFF0F0F1) : const Color(0xFF101116);
  Color get canvas => dark ? const Color(0xFF101012) : const Color(0xFFF1F2F5);
  Color get field => dark ? const Color(0xFF2C2C30) : const Color(0xFFF3F5F9);
  Color get line => dark ? const Color(0xFF313235) : const Color(0xFFEBEBED);
  Color get sky => dark ? const Color(0xFF181A21) : const Color(0xFFEDF3FF);
  Color get sub => dark ? const Color(0xFFA2A4AC) : const Color(0xFF80838C);
  Future<T?> go<T>(Widget page, {bool modal = false}) =>
      Navigator.of(this).push<T>(
        CupertinoPageRoute<T>(builder: (_) => page, fullscreenDialog: modal),
      );
  void back<T>([T? value]) => Navigator.of(this).pop<T>(value);
  void notice(String message, {OverlayState? target}) {
    if (!mounted) return;
    final overlay = target ?? Overlay.maybeOf(this, rootOverlay: true);
    if (overlay == null || !overlay.mounted) return;
    _noticeTimer?.cancel();
    _noticeEntry?.remove();
    _noticeEntry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 72, left: 24, right: 24),
              child: Material(
                color: const Color(0xEB23242A),
                elevation: 8,
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: white, fontSize: 14),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_noticeEntry!);
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      _noticeEntry?.remove();
      _noticeEntry = null;
    });
  }

  Future<T?> attempt<T>(Future<T> Function() task, {String? success}) async {
    try {
      final value = await task();
      if (mounted && success != null) notice(success);
      return value;
    } catch (e) {
      if (mounted) notice(displayError(e));
      return null;
    }
  }

  Future<Data?> submit(String path, [Data body = const {}, String? success]) =>
      attempt(() => api.run(path, body), success: success);
  Future<bool> confirm(
    String title, {
    String? detail,
    String action = '确定',
    bool danger = false,
  }) async =>
      await _overlay<bool>(
        this,
        _ConfirmPanel(
          title: title,
          detail: detail,
          action: action,
          danger: danger,
        ),
      ) ??
      false;
  Future<String?> ask(
    String title, {
    String initial = '',
    String hint = '',
    String action = '确定',
    int limit = 60,
    int lines = 1,
    bool empty = false,
    bool obscure = false,
  }) => _overlay<String>(
    this,
    _InputPanel(
      title: title,
      hint: hint,
      action: action,
      initial: initial,
      limit: limit,
      lines: lines,
      empty: empty,
      obscure: obscure,
    ),
    layout: _OverlayLayout.input,
  );

  Future<String?> choose(
    List<String> labels, {
    String? title,
    Set<String> destructive = const {},
  }) => _overlay<String>(
    this,
    _ChoicePanel(labels: labels, title: title, destructive: destructive),
    layout: _OverlayLayout.sheet,
  );
  Future<T?> sheet<T>(Widget child, {bool full = false, bool safe = true}) =>
      _overlay<T>(
        this,
        full ? FractionallySizedBox(heightFactor: .89, child: child) : child,
        layout: _OverlayLayout.sheet,
        safe: safe,
      );
}

enum _OverlayLayout { dialog, sheet, input }

Future<T?> _overlay<T>(
  BuildContext context,
  Widget child, {
  _OverlayLayout layout = _OverlayLayout.dialog,
  bool safe = true,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: '关闭',
  barrierColor: Colors.black.withValues(alpha: .42),
  transitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (ctx, _, _) {
    if (layout == _OverlayLayout.input) {
      // Anchor the surface to the whole screen. The keyboard only shortens the scrollable area.
      final height = MediaQuery.sizeOf(ctx).height;
      final panelHeight = (height * .75).clamp(480.0, double.infinity);
      return SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: 430,
            height: panelHeight,
            child: Material(
              key: const ValueKey('input-panel'),
              color: ctx.paper,
              clipBehavior: Clip.antiAlias,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: SafeArea(top: false, child: child),
              ),
            ),
          ),
        ),
      );
    }
    final bottom = layout == _OverlayLayout.sheet;
    final panel = Material(
      color: ctx.paper,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(bottom ? 20 : 18),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: child,
      ),
    );
    return SafeArea(
      top: !bottom || safe,
      bottom: safe,
      minimum: bottom
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 20),
      child: Align(
        alignment: bottom ? Alignment.bottomCenter : Alignment.center,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 430,
            maxHeight: bottom
                ? MediaQuery.sizeOf(ctx).height * (safe ? .9 : .94)
                : MediaQuery.sizeOf(ctx).height * .82,
          ),
          child: panel,
        ),
      ),
    );
  },
  transitionBuilder: (_, animation, _, child) {
    if (layout == _OverlayLayout.input) {
      return FadeTransition(opacity: animation, child: child);
    }
    final curve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: layout == _OverlayLayout.sheet
              ? const Offset(0, .12)
              : const Offset(0, .03),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      ),
    );
  },
);

class _ConfirmPanel extends StatelessWidget {
  const _ConfirmPanel({
    required this.title,
    this.detail,
    required this.action,
    required this.danger,
  });
  final String title;
  final String? detail;
  final String action;
  final bool danger;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        if (detail != null) ...[
          const SizedBox(height: 10),
          Text(
            detail!,
            style: TextStyle(
              color: context.dark ? context.sub : const Color(0xff606571),
              height: 1.45,
            ),
          ),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Primary(
                '取消',
                () => context.back(false),
                secondary: true,
                accent: context.dark ? blue : const Color(0xff006bc4),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Primary(
                action,
                () => context.back(true),
                accent: danger
                    ? const Color(0xffd12c39)
                    : const Color(0xff006fc9),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _InputPanel extends StatefulWidget {
  const _InputPanel({
    required this.title,
    required this.hint,
    required this.action,
    required this.initial,
    required this.limit,
    required this.lines,
    required this.empty,
    required this.obscure,
  });
  final String title, hint, action, initial;
  final int limit, lines;
  final bool empty, obscure;

  @override
  State<_InputPanel> createState() => _InputPanelState();
}

class _InputPanelState extends State<_InputPanel> {
  late final controller = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initial,
      selection: TextSelection.collapsed(offset: widget.initial.length),
    ),
  );

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  bool get valid => widget.empty || controller.text.trim().isNotEmpty;

  void submit() {
    if (valid && ModalRoute.isCurrentOf(context) == true) {
      context.back(controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: context.line),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: context.ink,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            autofocus: true,
            maxLines: widget.lines,
            maxLength: widget.limit,
            obscureText: widget.obscure,
            textInputAction: widget.lines > 1
                ? TextInputAction.newline
                : TextInputAction.done,
            style: TextStyle(color: context.ink, fontSize: 16),
            decoration: InputDecoration(
              hintText: widget.hint,
              counterText: '',
              filled: true,
              fillColor: context.field,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 13,
              ),
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: blue.withValues(alpha: .62)),
              ),
            ),
            onSubmitted: (_) => submit(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Primary('取消', () => context.back(), secondary: true),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (_, value, _) =>
                      Primary(widget.action, valid ? submit : null),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChoicePanel extends StatelessWidget {
  const _ChoicePanel({
    required this.labels,
    this.title,
    required this.destructive,
  });
  final List<String> labels;
  final String? title;
  final Set<String> destructive;
  @override
  Widget build(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
    children: [
      Center(
        child: Container(
          width: 34,
          height: 4,
          decoration: BoxDecoration(
            color: context.line,
            borderRadius: BorderRadius.circular(5),
          ),
        ),
      ),
      if (title != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Text(
            title!,
            style: TextStyle(color: context.sub, fontSize: 13),
          ),
        ),
      for (final label in labels)
        Cell(
          label,
          arrow: false,
          height: 48,
          titleStyle: TextStyle(
            fontSize: 16,
            color: destructive.contains(label) ? red : context.ink,
          ),
          onTap: () => context.back(label),
        ),
      const SizedBox(height: 4),
      Cell('取消', arrow: false, height: 48, onTap: () => context.back()),
    ],
  );
}

Future<DateTime?> pickDay(
  BuildContext context, {
  DateTime? initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
}) => _overlay<DateTime>(
  context,
  _DateChooser(
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
  ),
  layout: _OverlayLayout.sheet,
);

class _DateChooser extends StatefulWidget {
  const _DateChooser({this.initialDate, this.firstDate, this.lastDate});
  final DateTime? initialDate, firstDate, lastDate;
  @override
  State<_DateChooser> createState() => _DateChooserState();
}

class _DateChooserState extends State<_DateChooser> {
  late DateTime month;
  late DateTime selected;
  late final DateTime first;
  late final DateTime last;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final rawFirst = widget.firstDate ?? DateTime(1999);
    final rawLast = widget.lastDate ?? now;
    first = DateTime(rawFirst.year, rawFirst.month, rawFirst.day);
    last = DateTime(rawLast.year, rawLast.month, rawLast.day);
    selected = _clampDay(widget.initialDate ?? last);
    month = DateTime(selected.year, selected.month);
  }

  DateTime _clampDay(DateTime value) {
    final day = DateTime(value.year, value.month, value.day);
    if (day.isBefore(first)) return first;
    if (day.isAfter(last)) return last;
    return day;
  }

  bool _same(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  bool _allowed(DateTime day) => !day.isBefore(first) && !day.isAfter(last);

  @override
  Widget build(BuildContext context) {
    final count = DateUtils.getDaysInMonth(month.year, month.month);
    final offset = DateTime(month.year, month.month, 1).weekday - 1;
    final cells = <DateTime?>[
      ...List<DateTime?>.filled(offset, null),
      for (var day = 1; day <= count; day++)
        DateTime(month.year, month.month, day),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '选择日期',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
              Tool(CI.chevron_left, '上个月', () {
                final previous = DateTime(month.year, month.month - 1);
                if (!previous.isBefore(DateTime(first.year, first.month))) {
                  setState(() => month = previous);
                }
              }),
              Tool(CI.chevron_right, '下个月', () {
                final next = DateTime(month.year, month.month + 1);
                if (!next.isAfter(DateTime(last.year, last.month))) {
                  setState(() => month = next);
                }
              }),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${month.year}年 ${month.month}月',
            style: TextStyle(color: context.sub),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final day in '一二三四五六日'.split(''))
                Expanded(
                  child: Center(
                    child: Text(
                      day,
                      style: TextStyle(color: context.sub, fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cells.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 42,
            ),
            itemBuilder: (_, index) {
              final day = cells[index];
              if (day == null) return const SizedBox.shrink();
              final enabled = _allowed(day);
              return Tap(
                onTap: enabled ? () => context.back(day) : null,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _same(day, selected) ? blue : Colors.transparent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      day.day.toString(),
                      style: TextStyle(
                        color: !enabled
                            ? context.line
                            : _same(day, selected)
                            ? white
                            : context.ink,
                        fontWeight: _same(day, selected)
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Cell('取消', arrow: false, height: 44, onTap: () => context.back()),
        ],
      ),
    );
  }
}

String displayError(Object e) => e is ClientError
    ? e.message
    : e is TimeoutException
    ? '请求超时，请重试'
    : e is PlatformException
    ? e.message ?? '无法访问设备，请检查权限'
    : '操作失败，请稍后重试';

class Tap extends StatelessWidget {
  const Tap({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.label,
    this.padding = EdgeInsets.zero,
    this.color,
    this.radius = 0,
  });
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final String? label;
  final double radius;
  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: label,
    child: Material(
      color: color ?? Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(radius),
        splashFactory: NoSplash.splashFactory,
        highlightColor: context.dark ? Colors.white10 : const Color(0x0C000000),
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class Tool extends StatelessWidget {
  const Tool(
    this.icon,
    this.title,
    this.onTap, {
    super.key,
    this.color,
    this.size = 24,
    this.onLongPress,
    this.width = 44,
  });
  final IconData icon;
  final String title;
  final VoidCallback? onTap, onLongPress;
  final double size, width;
  final Color? color;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: title,
    excludeFromSemantics: true,
    child: Tap(
      label: title,
      onTap: onTap,
      onLongPress: onLongPress,
      radius: 12,
      child: SizedBox(
        width: width,
        height: 44,
        child: Center(
          child: Icon(
            icon,
            color: onTap == null ? faint : color ?? context.ink,
            size: size,
          ),
        ),
      ),
    ),
  );
}

class Header extends StatelessWidget implements PreferredSizeWidget {
  const Header(
    this.title, {
    super.key,
    this.trailing = const [],
    this.leading,
    this.color,
    this.center = true,
    this.subtitle,
    this.foreground,
    this.onTitle,
  });
  final String title;
  final List<Widget> trailing;
  final Widget? leading, subtitle;
  final Color? color, foreground;
  final bool center;
  final VoidCallback? onTitle;
  @override
  Size get preferredSize => const Size.fromHeight(48);
  @override
  Widget build(BuildContext context) {
    final fg = foreground ?? context.ink;
    final main = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: center
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: fg,
            fontSize: subtitle == null ? 17 : 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        ?subtitle,
      ],
    );
    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: color ?? context.canvas,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: 48,
      centerTitle: center,
      titleSpacing: 0,
      leadingWidth: 44,
      leading:
          leading ??
          Tool(
            CI.chevron_back,
            '返回',
            () => Navigator.maybePop(context),
            color: fg,
            size: 26,
          ),
      title: onTitle == null ? main : Tap(onTap: onTitle, child: main),
      actions: [...trailing, const SizedBox(width: 5)],
    );
  }
}

class LinkText extends StatelessWidget {
  const LinkText(
    this.text,
    this.onTap, {
    super.key,
    this.color,
    this.bold = false,
  });
  final String text;
  final VoidCallback? onTap;
  final bool bold;
  final Color? color;
  @override
  Widget build(BuildContext context) => Tap(
    onTap: onTap,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 16,
            color: onTap == null ? faint : color ?? blue,
            fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ),
    ),
  );
}

class Dot extends StatelessWidget {
  const Dot(this.count, {super.key, this.gray = false, this.onlyDot = false});
  final int count;
  final bool gray, onlyDot;
  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final size = onlyDot ? 8.0 : 17.0;
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: EdgeInsets.symmetric(horizontal: onlyDot ? 0 : 4),
      decoration: BoxDecoration(
        color: gray ? const Color(0xFFCED0D6) : red,
        borderRadius: BorderRadius.circular(16),
      ),
      child: onlyDot
          ? null
          : Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                count > 99 ? '99+' : '$count',
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: white,
                  fontSize: 11.5,
                  height: 1.15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
    );
  }
}

ImageProvider? publicImage(
  Client? client,
  String reference, {
  double scale = 1,
  int? cacheWidth,
}) {
  final id = client?.imageId(reference) ?? '';
  if (id.isEmpty || client == null) return null;
  return ResizeImage.resizeIfNeeded(
    cacheWidth,
    null,
    CachedNetworkImageProvider(client.assetUrl(id), scale: scale),
  );
}

class ContentImage extends StatelessWidget {
  const ContentImage(
    this.asset, {
    super.key,
    this.width,
    this.height,
    this.color,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.scale = 1,
    this.cacheWidth,
    this.centerSlice,
    this.excludeFromSemantics = false,
    this.opacity,
    this.filterQuality = FilterQuality.medium,
    this.placeholder,
  });
  final String asset;
  final double? width, height;
  final Color? color;
  final BlendMode? colorBlendMode;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final double scale;
  final int? cacheWidth;
  final Rect? centerSlice;
  final bool excludeFromSemantics;
  final Animation<double>? opacity;
  final FilterQuality filterQuality;
  final Widget? placeholder;
  @override
  Widget build(BuildContext context) {
    final client = context
        .dependOnInheritedWidgetOfExactType<Session>()
        ?.notifier;
    final provider = publicImage(
      client,
      asset,
      scale: scale,
      cacheWidth: cacheWidth,
    );
    final empty = SizedBox(width: width, height: height, child: placeholder);
    if (provider == null) return empty;
    return Image(
      image: provider,
      width: width,
      height: height,
      color: color,
      colorBlendMode: colorBlendMode,
      fit: fit,
      alignment: alignment,
      centerSlice: centerSlice,
      opacity: opacity,
      filterQuality: filterQuality,
      excludeFromSemantics: excludeFromSemantics,
      frameBuilder: (context, child, frame, sync) =>
          frame == null ? empty : child,
      errorBuilder: (context, error, stack) => empty,
    );
  }
}

class Art extends StatelessWidget {
  const Art(
    this.asset, {
    super.key,
    this.size,
    this.fit = BoxFit.cover,
    this.radius = 0,
    this.fallback = CI.person_solid,
  });
  final String asset;
  final double? size;
  final BoxFit fit;
  final double radius;
  final IconData fallback;
  @override
  Widget build(BuildContext context) {
    Widget missing(BuildContext _, Object error, StackTrace? trace) =>
        ColoredBox(
          color: context.sky,
          child: Center(
            child: Icon(fallback, color: blue, size: (size ?? 45) * .55),
          ),
        );
    final img = asset.startsWith('brand/')
        ? Image.asset('assets/$asset', fit: fit, errorBuilder: missing)
        : asset.startsWith('media/')
        ? Image.network(
            context.api.fileUrl(asset.substring(6)),
            headers: context.api.headers,
            fit: fit,
            errorBuilder: missing,
          )
        : ContentImage(
            asset,
            fit: fit,
            placeholder: missing(context, '', null),
          );
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: img),
    );
  }
}

/// Metadata-driven avatar frame renderer.
///
/// Every frame uses one 512 x 512 logical canvas. The user's photo always
/// occupies the centered 320 x 320 opening. Only the decorative layers move.
class AvatarFrameMetadata {
  const AvatarFrameMetadata({
    this.frameId = '',
    this.backgroundAsset = '',
    this.foregroundAsset = '',
    this.frameScale = 1,
    this.frameOffsetX = 0,
    this.frameOffsetY = 0,
    this.avatarShape = 'circle',
    this.animationType = 'static',
  });

  factory AvatarFrameMetadata.fromStyle(Data style, {String frameId = ''}) {
    final raw = style['frame'];
    final values = raw is Map
        ? raw.cast<String, dynamic>()
        : const <String, dynamic>{};
    double number(String key, double fallback) {
      final value = values[key];
      return value is num && value.isFinite ? value.toDouble() : fallback;
    }

    String text(String key, [String fallback = '']) =>
        values[key]?.toString() ?? fallback;
    return AvatarFrameMetadata(
      frameId: text('frameId').trim().isEmpty ? frameId : text('frameId'),
      backgroundAsset: text('backgroundAsset'),
      foregroundAsset: text('foregroundAsset'),
      frameScale: number('frameScale', 1).clamp(.5, 2.5),
      frameOffsetX: number('frameOffsetX', 0).clamp(-1024, 1024),
      frameOffsetY: number('frameOffsetY', 0).clamp(-1024, 1024),
      avatarShape: text('avatarShape', 'circle'),
      animationType: text('animationType', 'static'),
    );
  }

  static const double canonicalAvatarSize = 320;
  static const int canonicalCanvasSize = 512;

  int get renderVersion => 2;
  final String frameId;
  final String backgroundAsset, foregroundAsset;
  int get canvasWidth => canonicalCanvasSize;
  int get canvasHeight => canonicalCanvasSize;
  final double frameScale, frameOffsetX, frameOffsetY;
  final String avatarShape, animationType;

  bool get hasLayers =>
      backgroundAsset.isNotEmpty || foregroundAsset.isNotEmpty;
}

class AvatarFrameWidget extends StatelessWidget {
  const AvatarFrameWidget({
    required this.avatar,
    required this.metadata,
    required this.size,
    super.key,
    this.frameAsset = '',
    this.frameKey,
  });

  final Widget avatar;
  final AvatarFrameMetadata metadata;
  final double size;
  final String frameAsset;
  final Key? frameKey;

  Widget _avatarLayer(double diameter) {
    final child = SizedBox.square(dimension: diameter, child: avatar);
    return switch (metadata.avatarShape) {
      'rounded' => ClipRRect(
        borderRadius: BorderRadius.circular(diameter * .2),
        child: child,
      ),
      'square' => ClipRect(child: child),
      _ => ClipOval(child: child),
    };
  }

  Widget _asset(String asset, {Key? key}) => ContentImage(
    asset,
    key: key,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    filterQuality: FilterQuality.medium,
  );

  Widget _frameLayer(String asset, {Key? key}) {
    // The frame canvas is larger than the avatar layout box. This keeps the
    // requested Face size stable while allowing decoration to extend outward.
    const ratio =
        AvatarFrameMetadata.canonicalAvatarSize /
        AvatarFrameMetadata.canonicalCanvasSize;
    final canvasSize = size / ratio;
    return IgnorePointer(
      child: FractionalTranslation(
        translation:
            Offset(metadata.frameOffsetX, metadata.frameOffsetY) /
            AvatarFrameMetadata.canonicalCanvasSize.toDouble(),
        child: Transform.scale(
          scale: metadata.frameScale,
          alignment: Alignment.center,
          child: SizedBox.square(
            dimension: canvasSize,
            child: _asset(asset, key: key),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const avatarRatio =
        AvatarFrameMetadata.canonicalAvatarSize /
        AvatarFrameMetadata.canonicalCanvasSize;
    final canvasSize = size / avatarRatio;
    final foreground = metadata.foregroundAsset.isNotEmpty
        ? metadata.foregroundAsset
        : frameAsset;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (metadata.backgroundAsset.isNotEmpty)
            Positioned.fill(
              child: OverflowBox(
                alignment: Alignment.center,
                minWidth: canvasSize,
                maxWidth: canvasSize,
                minHeight: canvasSize,
                maxHeight: canvasSize,
                child: _frameLayer(
                  metadata.backgroundAsset,
                  key: ValueKey('avatar-frame-bg-${metadata.frameId}'),
                ),
              ),
            ),
          Positioned.fill(
            child: Center(
              child: KeyedSubtree(
                key: ValueKey('avatar-frame-avatar-${metadata.frameId}'),
                child: _avatarLayer(size),
              ),
            ),
          ),
          if (foreground.isNotEmpty)
            Positioned.fill(
              child: OverflowBox(
                alignment: Alignment.center,
                minWidth: canvasSize,
                maxWidth: canvasSize,
                minHeight: canvasSize,
                maxHeight: canvasSize,
                child: _frameLayer(
                  foreground,
                  key:
                      frameKey ??
                      ValueKey('avatar-frame-fg-${metadata.frameId}'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Face extends StatelessWidget {
  const Face(
    this.person, {
    this.size = 46,
    super.key,
    this.onTap,
    this.frame = true,
  });
  final Data person;
  final double size;
  final bool frame;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final index = frame ? person.item('profile').n('frame') : 0;
    final art = index > 0 && person.s('kind') != 'self'
        ? context
              .dependOnInheritedWidgetOfExactType<Session>()
              ?.notifier
              ?.dress(index)
        : null;
    final framed =
        art != null && (art.frame.isNotEmpty || art.frameMetadata.hasLayers);
    final avatar = person.s('kind') == 'self'
        ? Container(
            width: size,
            height: size,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: blue,
            ),
            child: Icon(CI.desktopcomputer, color: white, size: size * .63),
          )
        : Art(
            person.yes('official')
                ? person.s('avatarAsset', 'brand/mascot.png')
                : person.s('avatarAsset', 'face/default'),
            size: size,
            radius: framed ? 0 : size,
          );
    Widget content = avatar;
    if (framed) {
      content = AvatarFrameWidget(
        avatar: avatar,
        metadata: art.frameMetadata,
        size: size,
        frameAsset: art.frame,
        frameKey: ValueKey('dress-frame-$index'),
      );
    }
    return onTap == null
        ? content
        : Tap(label: '${nameOf(person)}的头像', onTap: onTap, child: content);
  }
}

class OfficialBadge extends StatelessWidget {
  const OfficialBadge({super.key, this.size = 16});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '官方认证',
    child: Icon(Icons.workspace_premium_rounded, color: blue, size: size),
  );
}

class SearchBarButton extends StatelessWidget {
  const SearchBarButton(this.open, {super.key, this.hint = '搜索'});
  final VoidCallback open;
  final String hint;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(15, 10, 15, 8),
    child: Tap(
      onTap: open,
      color: context.field,
      radius: 18,
      child: SizedBox(
        height: 34,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(CI.search, size: 16, color: context.sub),
            const SizedBox(width: 4),
            Text(hint, style: TextStyle(fontSize: 15, color: context.sub)),
          ],
        ),
      ),
    ),
  );
}

class Cell extends StatelessWidget {
  const Cell(
    this.title, {
    super.key,
    this.onTap,
    this.onLongPress,
    this.icon,
    this.iconColor,
    this.leading,
    this.subtitle,
    this.detail,
    this.detailWidget,
    this.tail,
    this.arrow = true,
    this.danger = false,
    this.divider = true,
    this.background,
    this.height = 53,
    this.titleStyle,
    this.titleWidget,
  });
  final String title;
  final VoidCallback? onTap, onLongPress;
  final IconData? icon;
  final Color? iconColor, background;
  final Widget? leading, tail;
  final String? subtitle, detail;
  final Widget? detailWidget;
  final bool arrow, danger, divider;
  final double height;
  final TextStyle? titleStyle;
  final Widget? titleWidget;
  @override
  Widget build(BuildContext context) {
    final left =
        leading ??
        (icon != null
            ? Icon(icon, size: 22, color: iconColor ?? context.ink)
            : null);
    return Tap(
      onTap: onTap,
      onLongPress: onLongPress,
      color: background ?? context.paper,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            if (left != null) ...[left, const SizedBox(width: 12)],
            Expanded(
              child: Container(
                constraints: BoxConstraints(minHeight: height),
                padding: const EdgeInsets.fromLTRB(0, 10, 14, 10),
                decoration: divider
                    ? BoxDecoration(
                        border: Border(
                          bottom: BorderSide(width: .5, color: context.line),
                        ),
                      )
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      flex: detail == null && detailWidget == null ? 1 : 4,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          titleWidget ??
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    titleStyle ??
                                    TextStyle(
                                      fontSize: 16,
                                      color: danger ? red : context.ink,
                                    ),
                              ),
                          if (subtitle?.isNotEmpty == true) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                color: context.sub,
                                fontSize: 13,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (detail != null || detailWidget != null)
                      Flexible(
                        flex: 3,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child:
                              detailWidget ??
                              Text(
                                detail!,
                                style: TextStyle(
                                  color: context.sub,
                                  fontSize: 14.5,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                        ),
                      ),
                    ?tail,
                    if (arrow && onTap != null) ...[
                      const SizedBox(width: 7),
                      const Icon(
                        CI.chevron_right,
                        size: 16,
                        color: Color(0xFFB7BAC2),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SwitchCell extends StatelessWidget {
  const SwitchCell(
    this.label,
    this.value,
    this.change, {
    super.key,
    this.subtitle,
  });
  final String label;
  final bool value;
  final String? subtitle;
  final ValueChanged<bool>? change;
  @override
  Widget build(BuildContext context) => Cell(
    label,
    subtitle: subtitle,
    arrow: false,
    onTap: change == null ? null : () => change!(!value),
    tail: Switch.adaptive(
      activeTrackColor: blue,
      value: value,
      onChanged: change,
    ),
  );
}

class Block extends StatelessWidget {
  const Block(
    this.children, {
    super.key,
    this.label,
    this.footer,
    this.margin = 14,
  });
  final List<Widget> children;
  final String? label, footer;
  final double margin;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(margin, 12, margin, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 7, top: 4),
            child: Text(
              label!,
              style: TextStyle(color: context.sub, fontSize: 13),
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: ColoredBox(
            color: context.paper,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.only(left: 8, right: 8, top: 6),
            child: Text(
              footer!,
              style: TextStyle(color: context.sub, fontSize: 12.5),
            ),
          ),
      ],
    ),
  );
}

class Primary extends StatelessWidget {
  const Primary(
    this.label,
    this.tap, {
    super.key,
    this.secondary = false,
    this.danger = false,
    this.busy = false,
    this.icon,
    this.accent,
  });
  final String label;
  final VoidCallback? tap;
  final bool secondary, danger, busy;
  final Color? accent;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final color = accent ?? (danger ? red : blue);
    return Tap(
      onTap: busy ? null : tap,
      color: secondary
          ? context.paper
          : tap == null
          ? color.withValues(alpha: .42)
          : color,
      radius: 12,
      child: SizedBox(
        height: 48,
        child: Center(
          child: busy
              ? const CupertinoActivityIndicator(color: white)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: secondary ? color : white, size: 21),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: secondary ? color : white,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class Empty extends StatelessWidget {
  const Empty(
    this.text, {
    super.key,
    this.sub,
    this.action,
    this.onTap,
    this.icon = CI.bubble_left_bubble_right,
  });
  final String text;
  final String? sub, action;
  final VoidCallback? onTap;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 45, color: context.sub.withValues(alpha: .55)),
          const SizedBox(height: 14),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: context.sub),
          ),
          if (sub != null) ...[
            const SizedBox(height: 6),
            Text(
              sub!,
              textAlign: TextAlign.center,
              style: TextStyle(color: context.sub, fontSize: 13),
            ),
          ],
          if (action != null) LinkText(action!, onTap),
        ],
      ),
    ),
  );
}

class Fetch extends StatefulWidget {
  const Fetch(this.path, this.builder, {super.key, this.refreshOnSync = false});
  final String path;
  final Widget Function(BuildContext, Data, Future<void> Function()) builder;
  final bool refreshOnSync;
  @override
  State<Fetch> createState() => _FetchState();
}

class _FetchState extends State<Fetch> {
  Data? data;
  String? error;
  int serial = 0;
  StreamSubscription<Data>? events;
  @override
  void initState() {
    super.initState();
    fetch();
    if (widget.refreshOnSync) {
      events = context.api.events
          .where((e) => e.s('type') == 'sync' || e.s('type') == 'connected')
          .listen((_) => fetch());
    }
  }

  @override
  void didUpdateWidget(Fetch old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      data = null;
      error = null;
      fetch();
    }
  }

  Future<void> fetch() async {
    final revision = ++serial;
    try {
      final value = await context.api.call(widget.path);
      if (mounted && revision == serial) {
        setState(() {
          data = value;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && revision == serial) {
        setState(() => error = displayError(e));
      }
    }
  }

  @override
  void dispose() {
    events?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Center(
        child: Empty(
          error!,
          action: '重试',
          onTap: fetch,
          icon: CI.wifi_exclamationmark,
        ),
      );
    }
    if (data == null) return const Center(child: CupertinoActivityIndicator());
    return widget.builder(context, data!, fetch);
  }
}

class PageList extends StatelessWidget {
  const PageList(
    this.title,
    this.children, {
    super.key,
    this.trailing = const [],
    this.color,
    this.bottom,
  });
  final String title;
  final List<Widget> children, trailing;
  final Color? color;
  final Widget? bottom;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: color ?? context.canvas,
    appBar: Header(title, trailing: trailing, color: color),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 36),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: children,
    ),
    bottomNavigationBar: bottom,
  );
}

class IconTile extends StatelessWidget {
  const IconTile(
    this.icon,
    this.color, {
    super.key,
    this.size = 36,
    this.round = false,
  });
  final IconData icon;
  final Color color;
  final double size;
  final bool round;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(round ? size : size * .3),
    ),
    child: Center(
      child: Icon(icon, color: white, size: size * .6),
    ),
  );
}
