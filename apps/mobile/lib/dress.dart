part of 'main.dart';

const _typeNames = {
  'set': '套装',
  'bubble': '气泡',
  'frame': '头像框',
  'wall': '背景',
  'card': '名片',
};
const _shopBlue = Color(0xff0075c8);
Color _shopSecondary(BuildContext context) =>
    context.dark ? context.sub : const Color(0xff626978);
const _shopKinds = ['bubble', 'frame'];
typedef _Pick = ({int id, String kind});
_Pick _pick(int id, [String kind = 'set']) => (id: id, kind: kind);

class _Wardrobe extends ChangeNotifier {
  _Wardrobe(this.api) {
    revision = api.contentRevision;
    api.addListener(_changed);
  }
  late String revision;
  void _changed() {
    if (revision == api.contentRevision) return;
    revision = api.contentRevision;
    unawaited(load());
  }

  final Client api;
  Data data = {};
  String? error;
  bool busy = false, _closed = false;
  int _read = 0;
  Timer? _expiry;
  List<Data> packs = [];
  List<Data> get catalog => data.list('catalog');
  List<Data> get inventory => data.list('owned');
  List<Data> get favorites => data.list('favorites');
  int get coins => data.item('wallet').n('coins');
  int equipped(String kind) {
    final id = data.item('equipped').n(kind);
    return series(id).isEmpty ? 0 : id;
  }

  bool get enabled => api.can('commerce.decorations.buy');
  bool get buying => api.pointsEnabled && enabled;
  bool match(Data row, _Pick choice) =>
      row.s('kind') == choice.kind && row.n('itemId') == choice.id;
  bool saved(_Pick choice) => favorites.any((row) => match(row, choice));
  Data series(int id) => _index[id] ?? const {};
  Map<int, Data> _index = {};
  Iterable<Data> get all => _index.values;
  List<Data> get sets => packs.where((p) => supports(p, 'set')).toList();
  List<_Pick> get featured => [
    for (final row in packs.where((v) => v.yes('featured')))
      for (final kind in [
        'bubble',
        'wall',
        'frame',
        if (!supports(row, 'wall')) 'card',
      ])
        if (supports(row, kind)) _pick(row.n('id'), kind),
  ];

  List<Data> get carousel =>
      packs.where((p) => p.yes('carouselEnabled')).toList()..sort((a, b) {
        final r = a.n('carouselRank').compareTo(b.n('carouselRank'));
        return r == 0 ? a.n('id').compareTo(b.n('id')) : r;
      });
  bool supports(Data pack, String kind) => kind == 'set'
      ? supports(pack, 'frame') && supports(pack, 'bubble')
      : pack.s('${kind == "card" ? "banner" : kind}Asset').isNotEmpty;
  _Pick primary(int id) => _pick(
    id,
    _typeNames.keys.firstWhere(
      (k) => supports(series(id), k),
      orElse: () => 'set',
    ),
  );
  DressArt art(int id) => DressArt(series(id));
  String title(int id) => series(id).s('title', '默认');
  String backgroundName(int index) => index < 0
      ? '默认'
      : api
            .option('cover', index)
            .s(
              'title',
              all
                      .where((p) => p.n('backgroundId') == index)
                      .firstOrNull
                      ?.s('title') ??
                  '背景',
            );

  String name(_Pick p) => title(p.id) + (_typeNames[p.kind] ?? '');
  Data? own(_Pick choice) =>
      inventory.where((row) => match(row, choice)).firstOrNull;
  List<_Pick> slots(_Pick p) =>
      p.kind == 'set' ? [for (final k in _shopKinds) _pick(p.id, k)] : [p];
  bool has(_Pick choice) => slots(choice).every((p) => own(p) != null);
  bool wearing(_Pick choice) =>
      slots(choice).every((p) => equipped(p.kind) == p.id);
  bool forever(_Pick choice) =>
      slots(choice).every((p) => own(p)?.yes('permanent') == true);
  List<_Pick> payable(_Pick choice, String plan) => slots(choice)
      .where(
        (p) =>
            !forever(p) &&
            !(choice.kind == 'set' && plan == 'monthly' && has(p)),
      )
      .toList();
  int price(_Pick choice, [String plan = 'monthly']) =>
      payable(choice, plan).fold(
        0,
        (sum, p) =>
            sum +
            (catalog
                    .where((v) => v.n('id') == p.id && v.s('kind') == p.kind)
                    .firstOrNull
                    ?.n('${plan}Price') ??
                0),
      );
  String? expiry(_Pick p) {
    final dates =
        slots(p)
            .map(
              (item) =>
                  DateTime.tryParse(own(item)?.s('expiresAt') ?? '')?.toLocal(),
            )
            .whereType<DateTime>()
            .toList()
          ..sort();
    if (dates.isEmpty) return null;
    final d = dates.first;
    return '${d.year}年${d.month}月${d.day}日 ${d.toString().substring(11, 16)}';
  }

  String label(_Pick p) {
    if (wearing(p)) return '使用中';
    if (forever(p)) return '永久拥有';
    if (has(p)) return '已拥有';
    if (series(p.id).s('status') == 'archived') return '已下架';
    return '${price(p)} 钻石起';
  }

  @override
  void dispose() {
    _closed = true;
    api.removeListener(_changed);
    _expiry?.cancel();
    super.dispose();
  }

  void update() {
    if (!_closed) notifyListeners();
  }

  Future<void> load() async {
    if (_closed) return;
    final token = ++_read;
    try {
      final next = await api.call('decorations');
      if (_closed || token != _read) return;
      packs = next.list('collections');
      _index = {
        for (final row in [...packs, ...next.list('retained')])
          row.n('id'): row,
      };
      if (_index.keys.any((id) => !api.artwork.containsKey(id))) {
        unawaited(api.refreshContent());
      }

      data = next;
      error = null;
      _expiry?.cancel();
      final now = DateTime.tryParse(next.s('serverTime')) ?? DateTime.now();
      final ends =
          inventory
              .map((v) => DateTime.tryParse(v.s('expiresAt')))
              .whereType<DateTime>()
              .toList()
            ..sort();
      if (ends.isNotEmpty) {
        final delay = ends.first.difference(now);
        _expiry = Timer(
          (delay.isNegative ? Duration.zero : delay) +
              const Duration(seconds: 1),
          () {
            load();
            api.refresh();
          },
        );
      }
    } catch (e) {
      if (_closed || token != _read) return;
      error = displayError(e);
    }
    update();
  }

  Future<bool> write(
    BuildContext context,
    String path,
    Data body,
    String message,
  ) async {
    if (busy || _closed) return false;
    busy = true;
    update();
    final result = await context.submit(path, body);
    if (!_closed) await load();
    busy = false;
    update();
    if (result != null && context.mounted && message.isNotEmpty) {
      context.notice(message);
    }
    return result != null;
  }

  Future<bool> equip(BuildContext context, _Pick choice) => write(
    context,
    'decorations/equip',
    {'itemId': choice.id, 'kind': choice.kind},
    choice.id == 0
        ? '已恢复默认${choice.kind == "set" ? "装扮" : _typeNames[choice.kind]}'
        : '已使用${name(choice)}',
  );

  Future<void> toggle(BuildContext context, _Pick choice) async {
    if (busy || _closed) return;
    final save = !saved(choice);
    busy = true;
    update();
    final result = await context.attempt(
      () => api.call('decorations/favorite', {
        'kind': choice.kind,
        'itemId': choice.id,
        'saved': save,
      }),
    );
    if (_closed) return;
    if (result != null) {
      data['favorites'] = <Data>[
        if (save) {'kind': choice.kind, 'itemId': choice.id},
        ...favorites.where((v) => !match(v, choice)),
      ];
    }
    busy = false;
    update();
  }

  Future<bool> buy(BuildContext context, _Pick choice, String plan) async {
    if (busy || !buying || _closed) return false;
    final cost = price(choice, plan);
    if (cost == 0) return equip(context, choice);
    if (coins < cost) {
      context.notice('钻石不足，还差 ${cost - coins} 钻石');
      return false;
    }
    final selected = payable(choice, plan);
    final term = plan == 'permanent'
        ? '永久拥有'
        : choice.kind != 'set' && has(choice)
        ? '续期 30 天'
        : '使用 30 天';
    final detail = selected.map((p) => _typeNames[p.kind]).join('、');
    final ok = await context.confirm(
      '购买${name(choice)}？',
      detail: '$detail · $term，购买后立即使用。\n消耗 $cost 钻石，剩余 ${coins - cost} 钻石。',
      action: '购买',
    );
    if (!ok || !context.mounted || _closed) return false;
    return write(context, 'decorations/purchase', {
      'kind': choice.kind,
      'itemId': choice.id,
      'plan': plan,
      'clientId': requestId(),
      'expectedPrice': cost,
      'equip': true,
    }, '已购买并使用${name(choice)}');
  }

  Future<bool> background(BuildContext context, int index, bool card) => write(
    context,
    'profile',
    card
        ? {
            'profile': {'cover': index},
          }
        : {
            'settings': {'wallpaper': index},
          },
    card ? '已设置资料卡背景' : '已设置聊天背景',
  );
}

class DressPage extends StatefulWidget {
  const DressPage({super.key});
  @override
  State<DressPage> createState() => _DressPageState();
}

class _DressPageState extends State<DressPage> {
  late final _Wardrobe store;

  @override
  void initState() {
    super.initState();
    store = _Wardrobe(context.api)..load();
  }

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  void browse(String type) {
    if (type == 'theme') {
      context.go(_DressTheme(store));
      return;
    }
    context.go(_CategoryPage(store, type));
  }

  void mine() {
    unawaited(store.load());
    context.go(_DressMine(store));
  }

  void open(_Pick pick) => context.go(_DressDetail(store, pick));
  void search() => context.go(_DressSearch(store));
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        backgroundColor: context.paper,
        appBar: _ShopHeader(search, mine),
        body: store.data.isEmpty
            ? Center(
                child: store.error != null
                    ? Empty(store.error!, action: '重试', onTap: store.load)
                    : const CupertinoActivityIndicator(),
              )
            : _ShopBody(store, _DressHome(store, browse, open)),
      ),
    );
  }
}

class _ShopBody extends StatelessWidget {
  const _ShopBody(this.store, this.child);
  final _Wardrobe store;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (store.error != null)
        Cell('加载失败，轻点重试', onTap: store.load, arrow: false, danger: true),
      Expanded(child: SafeArea(top: false, child: child)),
    ],
  );
}

typedef _Browse = void Function(String category, {bool owned});
typedef _OpenDress = void Function(_Pick pick);

class _ShopHeader extends StatelessWidget implements PreferredSizeWidget {
  const _ShopHeader(this.search, this.mine);
  final VoidCallback search, mine;
  @override
  Size get preferredSize => const Size.fromHeight(48);
  @override
  Widget build(BuildContext context) => AppBar(
    systemOverlayStyle: SystemUiOverlayStyle.light,
    automaticallyImplyLeading: false,
    backgroundColor: context.dark ? context.canvas : blue,
    foregroundColor: white,
    flexibleSpace: context.dark
        ? null
        : const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xff06bce4), Color(0xff098ff7)],
              ),
            ),
          ),
    leadingWidth: 48,
    toolbarHeight: 48,
    leading: Tool(
      CI.chevron_back,
      '返回',
      () => Navigator.maybePop(context),
      color: white,
      size: 25,
    ),
    titleSpacing: 0,
    title: const Text(
      '个性装扮',
      style: TextStyle(color: white, fontSize: 18, fontWeight: FontWeight.w600),
    ),
    centerTitle: true,
    actions: [
      Tool(CI.search, '搜索装扮', search, color: white, size: 23),
      LinkText('我的', mine, color: white, bold: true),
      const SizedBox(width: 4),
    ],
  );
}

class _CategoryPage extends StatefulWidget {
  const _CategoryPage(this.store, this.initial);
  final _Wardrobe store;
  final String initial;
  @override
  State<_CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<_CategoryPage> {
  late String category = widget.initial;
  bool onlyOwned = false;
  void browse(String kind, {bool owned = false}) {
    setState(() {
      category = kind;
      onlyOwned = owned;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      backgroundColor: context.paper,
      appBar: Header(
        '装扮分类',
        trailing: [
          Tool(CI.search, '搜索装扮', () => context.go(_DressSearch(store))),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => _ShopBody(
          store,
          _DressCategory(
            store,
            category,
            onlyOwned,
            browse,
            (p) => context.go(_DressDetail(store, p)),
          ),
        ),
      ),
    );
  }
}

class _DressHome extends StatefulWidget {
  const _DressHome(this.store, this.browse, this.open);
  final _Wardrobe store;
  final ValueChanged<String> browse;
  final _OpenDress open;
  @override
  State<_DressHome> createState() => _DressHomeState();
}

class _DressHomeState extends State<_DressHome> {
  final carousel = PageController();
  int page = 0;
  Timer? timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    schedule();
  }

  @override
  void didUpdateWidget(covariant _DressHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = interval;
    if (previous != widget.store.api.config.n('carouselSeconds')) schedule();
  }

  int? interval;
  void schedule() {
    interval = widget.store.api.config.n('carouselSeconds');
    timer?.cancel();
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    final delay =
        int.tryParse(widget.store.api.config.s('carouselSeconds')) ?? 7;
    if (delay == 0) return;
    timer = Timer(Duration(seconds: delay.clamp(3, 60)), () {
      if (!mounted) return;
      final n = widget.store.carousel.length;
      if (n > 1 &&
          carousel.hasClients &&
          !carousel.position.isScrollingNotifier.value &&
          ModalRoute.of(context)?.isCurrent == true) {
        carousel.animateToPage(
          (carousel.page ?? 0).round() + 1,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      schedule();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    carousel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final ids = store.carousel.map((e) => e.n('id')).toList();
    final order = store.sets.map((e) => e.n('id')).toList();
    final featured = store.featured;
    final width = MediaQuery.sizeOf(context).width.clamp(300.0, maxScreenWidth);
    final tileWidth = (width * .427).clamp(137.0, 208.0);
    return RefreshIndicator.adaptive(
      onRefresh: store.load,
      child: ListView(
        key: const PageStorageKey('dress-home'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + 20,
        ),
        children: [
          if (ids.isNotEmpty)
            SizedBox(
              height: (width * .53).clamp(155.0, 260.0),
              child: Stack(
                children: [
                  PageView.builder(
                    controller: carousel,
                    itemCount: ids.length == 1 ? 1 : null,
                    onPageChanged: (n) {
                      setState(() => page = n % ids.length);
                      schedule();
                    },
                    itemBuilder: (_, n) => _DressBanner(
                      store,
                      ids[n % ids.length],
                      () => widget.open(store.primary(ids[n % ids.length])),
                    ),
                  ),
                  if (ids.length > 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 8,
                      child: IgnorePointer(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (int n = 0; n < ids.length.clamp(0, 9); n++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                width: n == (page % ids.length) % 9 ? 15 : 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  color: n == (page % ids.length) % 9
                                      ? white
                                      : Colors.black26,
                                  border: n == (page % ids.length) % 9
                                      ? Border.all(
                                          color: Colors.black26,
                                          width: .65,
                                        )
                                      : null,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(9, 10, 9, 1),
            child: Row(
              children: [
                for (final entry
                    in store.api
                        .options('entry')
                        .where((e) => e.n('id') >= 0 && e.n('id') < 5))
                  Expanded(
                    child: Tap(
                      onTap: () => widget.browse(
                        const ['bubble', 'frame', 'theme', 'card', 'wall'][entry
                            .n('id')],
                      ),

                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        children: [
                          Art(entry.s('asset'), size: 46, fit: BoxFit.contain),
                          Text(
                            entry.s('title'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: context.ink),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (order.isNotEmpty) ...[
            _SectionHeading(
              '精品套装',
              () => context.go(_LooksPage(store)),
              '穿搭灵感',
            ),
            SizedBox(
              height: tileWidth * 1.31,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: order.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) => SizedBox(
                  width: tileWidth,
                  child: _PackCover(store, order[i], widget.open),
                ),
              ),
            ),
          ],
          if (featured.isNotEmpty) ...[
            _SectionHeading(
              '精选推荐',
              featured.length > 12
                  ? () => context.go(_FeaturedProducts(store, widget.open))
                  : null,
            ),
            _ProductWall(store, featured.take(12).toList(), widget.open),
          ],
          if (store.packs.isEmpty) const Empty('暂无上架的装扮'),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.label, [this.more, this.action = '更多']);
  final String action;
  final String label;
  final VoidCallback? more;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 7, 6, 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: context.ink,
              fontSize: 19,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (more != null)
          Tap(
            key: ValueKey('more-$label'),
            onTap: more,
            label: action == '更多' ? '更多$label' : action,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: SizedBox(
              height: 44,
              child: Row(
                children: [
                  Text(
                    action,
                    style: TextStyle(
                      color: _shopSecondary(context),
                      fontSize: 13,
                    ),
                  ),
                  Icon(CI.chevron_right, size: 14, color: context.sub),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _DressBanner extends StatelessWidget {
  const _DressBanner(this.store, this.id, this.tap);
  final _Wardrobe store;
  final int id;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) {
    final pack = store.series(id);
    final art = store.art(id);
    return Tap(
      label: '查看${store.name(store.primary(id))}',
      onTap: tap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: art.tint),
          if (pack.s('carouselAsset').isNotEmpty)
            ContentImage(pack.s('carouselAsset'), fit: BoxFit.cover)
          else ...[
            if (art.banner.isNotEmpty || art.wall.isNotEmpty)
              ContentImage(
                art.banner.isEmpty ? art.wall : art.banner,
                fit: BoxFit.cover,
                alignment: const Alignment(.28, 0),
              )
            else
              Align(
                alignment: const Alignment(.86, 0),
                child: FractionallySizedBox(
                  widthFactor: .4,
                  heightFactor: .82,
                  child: ContentImage(art.frame, fit: BoxFit.contain),
                ),
              ),

            Align(
              alignment: const Alignment(-.8, -.08),
              child: FractionallySizedBox(
                widthFactor: .47,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pack.s('title'),
                          style: TextStyle(
                            color: art.ink,
                            fontWeight: FontWeight.w900,
                            fontSize: 33,
                            height: 1.24,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          pack.s('slogan'),
                          style: TextStyle(
                            color: art.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: art.accent,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                pack.s('carouselCta', '立即试穿'),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              SizedBox(width: 3),
                              Icon(CI.chevron_right, size: 13, color: white),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PackCover extends StatelessWidget {
  const _PackCover(this.store, this.id, this.open);
  final _Wardrobe store;
  final int id;
  final _OpenDress open;
  @override
  Widget build(BuildContext context) {
    final art = store.art(id);
    return Column(
      children: [
        Expanded(
          flex: 10,
          child: Tap(
            onTap: () => open(_pick(id)),
            radius: 9,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: art.tint),
                if (art.scene.isEmpty)
                  ColoredBox(color: art.tint, child: _SetThumbnail(id))
                else
                  ContentImage(
                    art.scene,
                    alignment: const Alignment(0, .47),
                    fit: BoxFit.cover,
                    cacheWidth: 600,
                  ),

                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.transparent,
                        Color(0xa6000015),
                      ],
                      stops: [0, .54, 1],
                    ),
                  ),
                ),
                Positioned(
                  bottom: 10,
                  left: 5,
                  right: 5,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      store.title(id),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 20,
                        color: white,
                        shadows: [Shadow(color: Colors.black38, blurRadius: 4)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          flex: 3,
          child: Row(
            children: [
              for (final kind in [
                'bubble',
                'frame',
                'wall',
              ].where((k) => store.supports(store.series(id), k)))
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: kind == 'wall' ? 0 : 3),
                    child: Tap(
                      onTap: () => open(_pick(id, kind)),
                      color: art.tint,
                      radius: 5,
                      label: '${store.title(id)}${_typeNames[kind]}',
                      child: Center(
                        child: switch (kind) {
                          'frame' => _DressedFace(id, 30),
                          'bubble' => Padding(
                            padding: const EdgeInsets.all(2),
                            child: Art(art.bubble, fit: BoxFit.contain),
                          ),
                          _ => SizedBox.expand(
                            child: ContentImage(
                              art.wall,
                              cacheWidth: 480,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, .47),
                            ),
                          ),
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DressedFace extends StatelessWidget {
  const _DressedFace(this.id, this.size);
  final int id;
  final double size;
  @override
  Widget build(BuildContext context) => Face({
    ...context.api.me,
    'profile': {'frame': id},
  }, size: size);
}

// A flowing three-column catalogue. Tall wallpaper art alternates with square
// message and avatar previews, as in the QQ collection feed.
class _SetThumbnail extends StatelessWidget {
  const _SetThumbnail(this.id);
  final int id;
  @override
  Widget build(BuildContext context) {
    final art = context.app.dress(id);
    if (art == null) return const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        ContentImage(
          art.scene,
          alignment: Alignment.topCenter,
          cacheWidth: 480,
          fit: BoxFit.cover,
        ),
        Center(
          child: FittedBox(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 6),
                _DressedFace(id, 46),
                SizedBox(
                  width: 84,
                  height: 46,
                  child: Art(art.bubble, fit: BoxFit.contain),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FeaturedProducts extends StatelessWidget {
  const _FeaturedProducts(this.store, this.open);
  final _Wardrobe store;
  final _OpenDress open;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: context.paper,
    appBar: const Header('精选推荐'),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final items = store.featured;
        return RefreshIndicator.adaptive(
          onRefresh: store.load,
          child: items.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [Empty('暂无精选装扮')],
                )
              : _ProductWall(store, items, open, scrollable: true),
        );
      },
    ),
  );
}

class _ProductWall extends StatelessWidget {
  const _ProductWall(
    this.store,
    this.items,
    this.open, {
    this.scrollable = false,
  });
  final bool scrollable;
  final _Wardrobe store;
  final List<_Pick> items;
  final _OpenDress open;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n =
          box.maxWidth < 350 || MediaQuery.textScalerOf(context).scale(13) > 16
          ? 2
          : box.maxWidth > 560
          ? 4
          : 3;
      final mixed = items.map((p) => p.kind).toSet().length > 1;
      final width = (box.maxWidth - 32 - (n - 1) * 10) / n;
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(
          16,
          scrollable ? 12 : 0,
          16,
          12 + (scrollable ? MediaQuery.paddingOf(context).bottom : 0),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        shrinkWrap: !scrollable,
        primary: scrollable,
        physics: scrollable
            ? const AlwaysScrollableScrollPhysics()
            : const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: n,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
          mainAxisExtent:
              width + 24 + MediaQuery.textScalerOf(context).scale(14) * 2.8,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => _ProductTile(
          store,
          items[i],
          () => open(items[i]),
          showKind: mixed,
        ),
      );
    },
  );
}

class _ProductTile extends StatelessWidget {
  const _ProductTile(this.store, this.pick, this.tap, {required this.showKind});
  final bool showKind;
  final _Wardrobe store;
  final _Pick pick;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) {
    final kind = pick.kind, id = pick.id, art = store.art(id);
    final free = kind == 'wall' || kind == 'card';
    final inUse = free
        ? ((kind == 'card'
                  ? context.api.me.item('profile').n('cover')
                  : context.api.settings.n('wallpaper')) ==
              art.background)
        : store.wearing(pick);
    return Container(
      key: ValueKey('product-$kind-$id'),
      decoration: BoxDecoration(
        color: context.paper,
        border: Border.all(color: context.line),
        borderRadius: BorderRadius.circular(11),
      ),
      clipBehavior: Clip.antiAlias,
      child: Tap(
        onTap: tap,
        label: store.name(pick),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                ),

                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: context.dark
                          ? Color.alphaBlend(
                              art.accent.withValues(alpha: .23),
                              context.field,
                            )
                          : art.tint,
                    ),
                    if (kind == 'set')
                      _SetThumbnail(id)
                    else if (free)
                      ContentImage(
                        kind == "card" ? art.banner : art.wall,
                        cacheWidth: 480,
                        alignment: kind == 'card'
                            ? const Alignment(.92, 0)
                            : const Alignment(0, .35),
                        fit: BoxFit.cover,
                      )
                    else if (kind == 'frame')
                      const SizedBox.shrink()
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: DressBubble(
                            art,
                            child: Text(
                              '你好呀！',
                              style: TextStyle(color: art.ink, fontSize: 16),
                            ),
                          ),
                        ),
                      ),
                    if (kind == 'frame') Center(child: _DressedFace(id, 80)),
                    if (showKind)
                      Positioned(
                        left: 5,
                        bottom: 5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .64),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _typeNames[kind]!,
                            style: const TextStyle(fontSize: 12, color: white),
                          ),
                        ),
                      ),
                    if (store.saved(pick))
                      const Positioned(
                        top: 4,
                        right: 4,
                        child: Art('entry/6', size: 24),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 0),
              child: Text(
                store.title(id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  color: context.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 2, 9, 8),
              child: Text(
                inUse
                    ? '使用中'
                    : free
                    ? '免费'
                    : store.label(pick),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: inUse || free
                      ? (context.dark ? blue : _shopBlue)
                      : context.dark
                      ? const Color(0xffffb85a)
                      : const Color(0xff935100),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DressCategory extends StatelessWidget {
  const _DressCategory(
    this.store,
    this.type,
    this.owned,
    this.browse,
    this.open,
  );
  final _Wardrobe store;
  final String type;
  final bool owned;
  final _Browse browse;
  final _OpenDress open;

  @override
  Widget build(BuildContext context) {
    final free = type == 'wall' || type == 'card';
    final items = (owned ? store.all : store.packs)
        .where((p) => store.supports(p, type))
        .map((c) => _pick(c.n('id'), type))
        .where((p) => !owned || store.has(p))
        .toList();
    return Column(
      children: [
        _DressTabs(labels: _typeNames, selected: type, onTap: (k) => browse(k)),
        Expanded(
          child: RefreshIndicator.adaptive(
            onRefresh: store.load,
            child: ListView(
              key: PageStorageKey('category-$type-$owned'),
              padding: const EdgeInsets.only(bottom: 24),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          owned ? '已拥有' : '全部${_typeNames[type]}',
                          style: TextStyle(
                            color: context.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!free)
                        Semantics(
                          checked: owned,
                          child: Tap(
                            onTap: () => browse(type, owned: !owned),
                            child: SizedBox(
                              height: 44,
                              child: Row(
                                children: [
                                  Icon(
                                    owned
                                        ? CI.checkmark_circle_fill
                                        : CI.circle,
                                    size: 19,
                                    color: owned
                                        ? (context.dark ? blue : _shopBlue)
                                        : context.sub,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    '只看已拥有',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: context.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      else
                        _BackgroundAction(store, type),
                    ],
                  ),
                ),
                if (items.isEmpty && owned)
                  Empty(
                    '暂无已拥有的${_typeNames[type]}',
                    action: '去挑选',
                    onTap: () => browse(type),
                  )
                else if (items.isEmpty && !free)
                  const Empty('暂无上架的装扮')
                else if (type == 'set')
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.zero,
                      childAspectRatio: 1 / 1.33,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 18,
                      children: [
                        for (final pick in items)
                          _PackCover(store, pick.id, open),
                      ],
                    ),
                  )
                else
                  _ProductWall(store, items, open),
                if (free) _ClassicBackgrounds(store, type),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BackgroundAction extends StatelessWidget {
  const _BackgroundAction(this.store, this.type);
  final _Wardrobe store;
  final String type;
  @override
  Widget build(BuildContext context) =>
      LinkText(type == 'wall' ? '恢复默认' : '更多封面', () async {
        if (type == 'wall') {
          await store.background(context, -1, false);
          return;
        }
        final n = await selectArt(context, 'cover');
        if (n != null && context.mounted) {
          await store.background(context, n, true);
        }
      });
}

class _BackgroundChoices extends StatelessWidget {
  const _BackgroundChoices(this.store, this.type, this.open);
  final _Wardrobe store;
  final String type;
  final _OpenDress open;
  @override
  Widget build(BuildContext context) {
    final picks = [
      for (final p in store.packs)
        if (store.supports(p, type)) _pick(p.n('id'), type),
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  type == 'card' ? '资料卡背景' : '聊天背景',
                  style: TextStyle(
                    color: context.ink,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              _BackgroundAction(store, type),
            ],
          ),
        ),
        if (picks.isNotEmpty) _ProductWall(store, picks, open),
        _ClassicBackgrounds(store, type),
      ],
    );
  }
}

class _ClassicBackgrounds extends StatelessWidget {
  const _ClassicBackgrounds(this.store, this.type);
  final _Wardrobe store;
  final String type;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (context.app.options('cover').isNotEmpty) ...[
        const _SectionHeading('经典背景'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            childAspectRatio: type == 'wall' ? 0.75 : 1.15,
            mainAxisSpacing: 9,
            crossAxisSpacing: 9,
            children: [
              for (final n
                  in context.app.options('cover').map((r) => r.n('id')))
                Tap(
                  label: store.backgroundName(n),

                  onTap: () => _showClassic(context, store, n, type == 'card'),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Art(context.api.background(n), radius: 8),
                      if (type == 'card'
                          ? context.api.me.item('profile').n('cover') == n
                          : context.api.settings.s('wallpaper') == '$n')
                        const Positioned(
                          bottom: 6,
                          right: 6,
                          child: Icon(
                            CI.check_mark_circled_solid,
                            color: white,
                            size: 24,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    ],
  );
}

Future<void> _showClassic(
  BuildContext context,
  _Wardrobe store,
  int id,
  bool card,
) async {
  final apply = await context.sheet<bool>(
    Builder(
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          AspectRatio(
            aspectRatio: card ? 1.9 : 1,
            child: Art(context.api.background(id), radius: 12),
          ),
          const SizedBox(height: 16),
          Primary(
            card ? '设为资料卡背景' : '设为聊天背景',
            () => sheet.back(true),
            accent: _shopBlue,
          ),
          LinkText('取消', () => sheet.back(false)),
        ],
      ),
    ),
  );
  if (apply == true && context.mounted) {
    await store.background(context, id, card);
  }
}

class _DressTabs extends StatelessWidget {
  const _DressTabs({
    required this.labels,
    required this.selected,
    required this.onTap,
  });
  final Map<String, String> labels;
  final String selected;
  final ValueChanged<String> onTap;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: MediaQuery.sizeOf(context).width.clamp(0.0, maxScreenWidth),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final entry in labels.entries)
            Semantics(
              selected: selected == entry.key,
              child: Tap(
                onTap: () => onTap(entry.key),
                child: Container(
                  alignment: Alignment.center,
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        width: 2.5,
                        color: selected == entry.key
                            ? blue
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: Text(
                    entry.value,
                    style: TextStyle(
                      fontSize: 15,
                      color: selected == entry.key
                          ? (context.dark ? blue : _shopBlue)
                          : context.ink,
                      fontWeight: selected == entry.key
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _LooksPage extends StatelessWidget {
  const _LooksPage(this.store);
  final _Wardrobe store;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const Header('穿搭灵感'),
    backgroundColor: context.paper,
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final sets = store.sets;
        return _ShopBody(
          store,
          RefreshIndicator.adaptive(
            onRefresh: store.load,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
              itemCount: sets.isEmpty ? 1 : sets.length,
              separatorBuilder: (_, _) => const SizedBox(height: 14),
              itemBuilder: (context, i) => sets.isEmpty
                  ? const Empty('暂无上架的套装')
                  : _Look(
                      store,
                      sets[i].n('id'),
                      (p) => context.go(_DressDetail(store, p)),
                    ),
            ),
          ),
        );
      },
    ),
  );
}

class _Look extends StatelessWidget {
  const _Look(this.store, this.id, this.open);
  final _Wardrobe store;
  final int id;
  final _OpenDress open;
  @override
  Widget build(BuildContext context) {
    final pack = store.series(id);
    final choice = _pick(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tap(
          label: '试穿${store.title(id)}',
          onTap: () => open(choice),
          radius: 12,
          child: _DressPreview(
            store,
            choice,
            text: pack.s('slogan', '今天也要开心呀！'),
            height: 248,
            wall: true,
            messageAlignment: const Alignment(0, -.9),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                store.title(id),
                style: TextStyle(
                  fontSize: 17,
                  color: context.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _Favorite(store, choice),
            LinkText(
              '试穿同款',
              () => open(choice),
              bold: true,
              color: context.dark ? blue : _shopBlue,
            ),
          ],
        ),
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final kind in [
                'bubble',
                'frame',
                'wall',
              ].where((k) => store.supports(store.series(id), k)))
                Tap(
                  onTap: () => open(_pick(id, kind)),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 18),
                    child: Row(
                      children: [
                        if (kind == 'frame')
                          _DressedFace(id, 31)
                        else if (kind == 'wall')
                          Art(store.art(id).wall, size: 32, radius: 6)
                        else
                          SizedBox(
                            width: 53,
                            child: Art(
                              store.art(id).bubble,
                              fit: BoxFit.contain,
                            ),
                          ),
                        const SizedBox(width: 5),
                        Text(
                          _typeNames[kind]!,
                          style: TextStyle(fontSize: 13, color: context.ink),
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
}

class _Favorite extends StatelessWidget {
  const _Favorite(this.store, this.pick);
  final _Wardrobe store;
  final _Pick pick;
  @override
  Widget build(BuildContext context) {
    final saved = store.saved(pick);
    return Tap(
      label: saved ? '取消收藏' : '收藏装扮',
      onTap: store.busy ? null : () => store.toggle(context, pick),
      child: SizedBox(
        width: 46,
        height: 46,
        child: Center(
          child: AnimatedScale(
            scale: saved ? 1.13 : 1,
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            child: saved
                ? const ContentImage(
                    'entry/6',
                    width: 32,
                    height: 32,
                    excludeFromSemantics: true,
                  )
                : Icon(CI.heart, size: 24, color: _shopSecondary(context)),
          ),
        ),
      ),
    );
  }
}

class _DressMine extends StatefulWidget {
  const _DressMine(this.store);
  final _Wardrobe store;
  @override
  State<_DressMine> createState() => _DressMineState();
}

class _DressMineState extends State<_DressMine> {
  _Wardrobe get store => widget.store;
  bool saved = false;
  String category = 'all';

  Future<void> more() async {
    final action = await context.choose([
      '购买记录',
      if (!kReleaseMode) '头像框引擎预览',
      if (_shopKinds.any((k) => store.equipped(k) != 0)) '恢复默认',
    ]);
    if (!mounted) return;
    if (action == '购买记录') {
      await context.go(_PurchaseHistory(store));
    } else if (action == '头像框引擎预览') {
      await context.go(const AvatarFrameGalleryPage());
    } else if (action == '恢复默认' && !store.busy) {
      final confirmed = await context.confirm(
        '恢复默认装扮？',
        detail: '卸下当前气泡和头像框，已购买的装扮仍会保留。主题、名片和聊天背景不变。',
        action: '恢复',
      );
      if (confirmed && mounted) await store.equip(context, _pick(0));
    }
  }

  void open(_Pick p) => context.go(_DressDetail(store, p));

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return Scaffold(
      backgroundColor: context.paper,
      appBar: Header('我的装扮', trailing: [Tool(CI.ellipsis, '更多操作', more)]),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          if (store.data.isEmpty) {
            return Center(
              child: store.error == null
                  ? const CupertinoActivityIndicator()
                  : Empty(store.error!, action: '重试', onTap: store.load),
            );
          }
          final records = saved ? store.favorites : store.inventory;
          final items = [
            for (final row in records)
              if ((category == 'all' || row.s('kind') == category) &&
                  store.supports(store.series(row.n('itemId')), row.s('kind')))
                _pick(row.n('itemId'), row.s('kind')),
          ];
          final filters = {
            'all': '全部',
            if (saved) 'set': '套装',
            'bubble': '气泡',
            'frame': '头像框',
            if (!saved) ...{'theme': '主题', 'card': '名片', 'wall': '背景'},
          };
          final free = category == 'card' || category == 'wall';
          final themes = category == 'theme';
          return _ShopBody(
            store,
            RefreshIndicator.adaptive(
              onRefresh: store.load,
              child: ListView(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom + 20,
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  _WardrobeCover(store),
                  _DressTabs(
                    labels: {
                      'owned':
                          '已拥有 · ${store.inventory.where((row) => store.series(row.n('itemId')).isNotEmpty).length}',
                      'saved':
                          '我的收藏 · ${store.favorites.where((row) => store.series(row.n('itemId')).isNotEmpty).length}',
                    },
                    selected: saved ? 'saved' : 'owned',
                    onTap: (value) {
                      if ((value == 'saved') == saved) return;
                      setState(() {
                        saved = value == 'saved';
                        category = 'all';
                      });
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 1,
                      children: [
                        for (final filter in filters.entries)
                          Semantics(
                            selected: filter.key == category,
                            child: Tap(
                              onTap: () =>
                                  setState(() => category = filter.key),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 46,
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 12,
                                ),
                                child: Text(
                                  filter.value,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: filter.key == category
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                    color: filter.key == category
                                        ? (context.dark ? blue : _shopBlue)
                                        : _shopSecondary(context),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (themes)
                    _ThemeGrid(
                      store,
                      api.settings.n('appearance'),
                      (id) => context.go(_DressTheme(store, initial: id)),
                    )
                  else if (free)
                    _BackgroundChoices(store, category, open)
                  else if (items.isEmpty)
                    Empty(
                      saved
                          ? (category == 'all'
                                ? '还没有收藏装扮'
                                : '暂无收藏的${filters[category]}')
                          : (category == 'all'
                                ? '还没有购买装扮'
                                : '暂无已拥有的${filters[category]}'),
                      action: '去挑选',
                      icon: saved ? CI.heart : CI.bag,
                      onTap: () => category == 'all'
                          ? context.back()
                          : context.go(_CategoryPage(store, category)),
                    )
                  else
                    _ProductWall(store, items, open),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class AvatarFrameGalleryPage extends StatelessWidget {
  const AvatarFrameGalleryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.api;
    final frames = api.artwork.values
        .where((row) {
          final style = row.item('style');
          final frame = style['frame'];
          return row.s('frameAsset').isNotEmpty ||
              frame is Map &&
                  (frame['backgroundAsset']?.toString().isNotEmpty == true ||
                      frame['foregroundAsset']?.toString().isNotEmpty == true);
        })
        .take(10)
        .toList();
    return Scaffold(
      backgroundColor: context.canvas,
      appBar: const Header('头像框引擎预览'),
      body: frames.isEmpty
          ? const Empty('暂无可预览的头像框')
          : GridView.builder(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 30),
              itemCount: frames.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: .82,
              ),
              itemBuilder: (context, index) {
                final row = frames[index];
                final art = api.dress(row.n('id'))!;
                final metadata = art.frameMetadata;
                final person = {
                  ...api.me,
                  'profile': {...api.me.item('profile'), 'frame': row.n('id')},
                };
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.paper,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    children: [
                      Expanded(child: Center(child: Face(person, size: 112))),
                      Text(
                        row.s('title', '头像框 ${row.n('id')}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        metadata.hasLayers ? '背景层 + 前景层' : '兼容单图素材',
                        style: TextStyle(fontSize: 11, color: context.sub),
                      ),
                      Text(
                        '${metadata.canvasWidth} × ${metadata.canvasHeight} · 固定头像 320 px · 框 ${metadata.frameScale.toStringAsFixed(2)}x',
                        style: TextStyle(fontSize: 11, color: context.sub),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _WardrobeCover extends StatelessWidget {
  const _WardrobeCover(this.store);
  final _Wardrobe store;
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final bubble = api.dress(store.equipped('bubble'));
    return Stack(
      children: [
        Positioned.fill(
          child: Art(api.background(api.me.item('profile').n('cover'))),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xb80d1124), Color(0x4a121527)],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 29, 20, 28),
          child: Row(
            children: [
              _DressedFace(store.equipped('frame'), 72),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nameOf(api.me),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (api.pointsEnabled) ...[
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: DiamondAmount(
                          store.coins,
                          color: white,
                          size: 17,
                        ),
                      ),
                    ],
                    if (bubble != null) ...[
                      const SizedBox(height: 6),
                      DressBubble(
                        bubble,
                        child: Text(
                          '你好呀！',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: bubble.ink, fontSize: 15),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PurchaseHistory extends StatelessWidget {
  const _PurchaseHistory(this.store);
  final _Wardrobe store;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) {
      final rows = store.data.list('history');
      return Scaffold(
        appBar: const Header('购买记录'),
        backgroundColor: context.paper,
        body: rows.isEmpty
            ? const Center(child: Empty('暂无购买记录'))
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  final row = rows[i],
                      p = _pick(row.n('itemId'), row.s('kind'));
                  final exists = store.supports(store.series(p.id), p.kind);
                  return Cell(
                    exists ? store.name(p) : row.s('title', '已下架装扮'),
                    leading: SizedBox(
                      width: 60,
                      height: 60,
                      child: Center(
                        child: !exists
                            ? const Art('entry/15', size: 38)
                            : switch (p.kind) {
                                'frame' => _DressedFace(p.id, 44),
                                'bubble' => Art(
                                  store.art(p.id).bubble,
                                  fit: BoxFit.contain,
                                ),
                                _ => Art(
                                  store.art(p.id).scene,
                                  size: 54,
                                  radius: 8,
                                ),
                              },
                      ),
                    ),
                    subtitle:
                        '${shortTime(row.s("time"), full: true)} · ${row.s("plan") == "monthly" ? "30 天" : "永久"}',
                    detailWidget: DiamondAmount(
                      -row.n("price"),
                      color: _shopSecondary(context),
                      signed: true,
                    ),
                    arrow: exists,
                    onTap: exists
                        ? () => context.go(_DressDetail(store, p))
                        : null,
                  );
                },
              ),
      );
    },
  );
}

class _DressSearch extends StatefulWidget {
  const _DressSearch(this.store);
  final _Wardrobe store;
  @override
  State<_DressSearch> createState() => _DressSearchState();
}

class _DressSearchState extends State<_DressSearch> {
  final input = TextEditingController();
  String query = '';
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      backgroundColor: context.paper,
      appBar: const Header('搜索装扮'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: TextField(
              autofocus: true,
              controller: input,
              textInputAction: TextInputAction.search,
              onChanged: (text) => setState(() => query = text.trim()),
              decoration: InputDecoration(
                hintText: '搜索套装、气泡、头像框',
                filled: true,
                fillColor: context.field,
                prefixIcon: Icon(CI.search, size: 20, color: context.sub),
                suffixIcon: query.isEmpty
                    ? null
                    : Tool(CI.xmark_circle_fill, '清空搜索', () {
                        input.clear();
                        setState(() => query = '');
                      }, color: context.sub),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: store,
              builder: (context, _) {
                if (query.isNotEmpty) {
                  final results = [
                    for (final p in store.packs)
                      for (final k in _typeNames.keys.where(
                        (k) => store.supports(p, k),
                      ))
                        if ('${p.s("title")}${_typeNames[k]} ${p.s("tags")} ${k == "bubble"
                                ? "聊天气泡"
                                : k == "wall"
                                ? "聊天背景 壁纸"
                                : k == "frame"
                                ? "挂件"
                                : k == "card"
                                ? "资料卡背景"
                                : ""}'
                            .contains(query))
                          _pick(p.n('id'), k),
                  ];

                  if (results.isEmpty) return const Empty('没有找到相关装扮');
                  return _ProductWall(
                    store,
                    results,
                    (p) => context.go(_DressDetail(store, p)),
                    scrollable: true,
                  );
                }
                return ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    const _SectionHeading('按系列搜索'),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final pack in store.packs)
                            Tap(
                              radius: 22,
                              color: context.field,
                              onTap: () {
                                input.text = pack.s('title');
                                FocusScope.of(context).unfocus();
                                setState(() => query = input.text);
                              },
                              padding: const EdgeInsets.symmetric(
                                horizontal: 17,
                                vertical: 13,
                              ),
                              child: Text(
                                pack.s('title'),
                                style: TextStyle(
                                  color: context.ink,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DressPreview extends StatelessWidget {
  const _DressPreview(
    this.store,
    this.pick, {
    required this.text,
    this.wall = false,
    this.height = 270,
    this.messageAlignment,
  });
  final _Wardrobe store;
  final _Pick pick;
  final String text;
  final bool wall;
  final double height;
  final Alignment? messageAlignment;
  @override
  Widget build(BuildContext context) {
    final id = pick.id, art = store.art(id);
    final frame = pick.kind == 'set' || pick.kind == 'frame'
        ? id
        : store.equipped('frame');
    final bubble = pick.kind == 'set' || pick.kind == 'bubble'
        ? id
        : store.equipped('bubble');
    final skin = store.api.dress(bubble);
    final oldWall = int.tryParse(store.api.settings.s('wallpaper')) ?? -1;
    final picture = (wall || pick.kind == 'wall') && art.scene.isNotEmpty
        ? art.scene
        : oldWall >= 0
        ? store.api.background(oldWall, wall: true)
        : null;
    final card = pick.kind == 'card' || pick.kind == 'frame' && !wall;
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (card)
            ContentImage(
              art.banner,
              fit: BoxFit.cover,
              alignment: const Alignment(.08, 0),
            )
          else if (picture != null)
            ContentImage(
              picture,
              fit: BoxFit.cover,
              alignment: const Alignment(0, .22),
              cacheWidth: 820,
            )
          else
            ColoredBox(color: context.canvas),
          if (card)
            Align(
              alignment: const Alignment(-.79, -.12),
              child: Container(
                padding: const EdgeInsets.fromLTRB(21, 18, 21, 12),
                decoration: BoxDecoration(
                  color: context.paper.withValues(alpha: .90),
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DressedFace(frame, 96),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 120),
                      child: Text(
                        nameOf(context.api.me),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: context.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Align(
              alignment:
                  messageAlignment ??
                  (picture == null
                      ? const Alignment(0, -.48)
                      : const Alignment(0, -.88)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (height >= 258 && !large && picture == null) ...[
                      Row(
                        children: [
                          const Art('face/default', size: 40, radius: 22),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: context.paper,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Text(
                                '今天过得怎么样？',
                                style: TextStyle(
                                  color: context.ink,
                                  fontSize: 16,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Flexible(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .68,
                            ),
                            child: skin == null
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: blue,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Text(
                                      text,
                                      maxLines: large ? 2 : 4,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        color: white,
                                      ),
                                    ),
                                  )
                                : DressBubble(
                                    skin,
                                    child: Text(
                                      text,
                                      maxLines: large ? 2 : 4,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: skin.ink,
                                        fontSize: 16.5,
                                        height: 1.34,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        _DressedFace(frame, 48),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Balance extends StatelessWidget {
  const _Balance(this.amount);
  final int amount;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '余额 ',
        style: TextStyle(color: _shopSecondary(context), fontSize: 13),
      ),
      DiamondAmount(amount, size: 15, color: _shopSecondary(context)),
    ],
  );
}

class _DressDetail extends StatefulWidget {
  const _DressDetail(this.store, this.initial);
  final _Wardrobe store;
  final _Pick initial;
  @override
  State<_DressDetail> createState() => _DressDetailState();
}

class _DressDetailState extends State<_DressDetail> {
  _Pick get pick => widget.initial;
  String plan = 'monthly';
  String sample = '今天也要开心呀！';
  bool matched = false;
  _Wardrobe get store => widget.store;

  void choose(_Pick next) => context.go(_DressDetail(store, next));

  Future<void> typeSample() async {
    final result = await context.ask(
      '试写一句话',
      initial: sample,
      lines: 3,
      limit: 60,
    );
    if (result != null && mounted) setState(() => sample = result);
  }

  Future<void> renew(List<String> terms) async {
    if (store.busy) return;
    final selected = await context.sheet<String>(
      Builder(
        builder: (sheet) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                store.name(pick),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: context.ink,
                ),
              ),
            ),
            Center(child: _Balance(store.coins)),
            const SizedBox(height: 10),
            for (final option in terms)
              Cell(
                option == 'monthly' ? '续期 30 天' : '永久拥有',
                detailWidget: DiamondAmount(
                  store.price(pick, option),
                  color: context.dark ? blue : _shopBlue,
                ),
                onTap: () => sheet.back(option),
              ),
            LinkText('取消', () => sheet.back()),
          ],
        ),
      ),
    );
    if (!mounted || selected == null) return;
    if (!store.has(pick) ||
        store.forever(pick) ||
        store.series(pick.id).s('status') != 'published') {
      context.notice('装扮状态已更新，请重新选择');
      return;
    }
    await apply(selected);
  }

  Future<void> apply(String selected) async {
    if (store.busy) return;
    final free = pick.kind == 'card' || pick.kind == 'wall';
    final ok = await (free
        ? store.background(
            context,
            store.art(pick.id).background,
            pick.kind == 'card',
          )
        : selected == 'equip'
        ? store.equip(context, store.wearing(pick) ? _pick(0, pick.kind) : pick)
        : store.buy(context, pick, selected));
    if (!mounted || !ok) return;
    setState(() => plan = 'monthly');
  }

  @override
  Widget build(BuildContext context) {
    final api = context.app;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final id = pick.id, kind = pick.kind;
        final free = kind == 'wall' || kind == 'card';
        final pack = store.series(id);
        if (!store.supports(pack, kind)) {
          return const Scaffold(
            appBar: Header('装扮详情'),
            body: Center(child: Empty('这件装扮已下架')),
          );
        }
        final archived = pack.s('status') == 'archived';
        final art = store.art(id);
        final related = _typeNames.keys
            .where((k) => k != kind && store.supports(pack, k))
            .toList();
        final more = [
          for (final c in store.packs)
            if (c.n('id') != id && store.supports(c, kind))
              _pick(c.n('id'), kind),
        ];
        final inUse = free
            ? (kind == 'wall'
                      ? api.settings.n('wallpaper')
                      : api.me.item('profile').n('cover')) ==
                  art.background
            : store.wearing(pick);
        final owned = !free && store.has(pick);
        final expiry = store.expiry(pick);
        final terms = archived || free || store.forever(pick)
            ? <String>[]
            : [if (kind != 'set' || !owned) 'monthly', 'permanent'];
        final chosen = terms.contains(plan) ? plan : terms.firstOrNull;
        final cost = chosen == null ? 0 : store.price(pick, chosen);
        final narrow =
            MediaQuery.sizeOf(context).width < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 17;
        final showPaid = !owned && store.buying && cost > 0;
        final action = archived && !owned
            ? "已下架"
            : free
            ? (inUse
                  ? '使用中'
                  : kind == 'card'
                  ? '设为资料卡背景'
                  : '设为聊天背景')
            : owned
            ? (inUse ? '卸下装扮' : '立即使用')
            : store.buying
            ? '购买并使用'
            : '暂时无法购买';
        return Scaffold(
          backgroundColor: context.paper,
          appBar: Header(
            switch (kind) {
              'bubble' => '气泡详情',
              'frame' => '头像框详情',
              'set' => '套装详情',
              'card' => '名片背景',
              _ => '聊天背景',
            },
            color: context.paper,
            trailing: [
              if (!free && (!archived || store.saved(pick)))
                _Favorite(store, pick),
            ],
          ),
          body: ListView(
            key: PageStorageKey('details-${pick.kind}-$id'),
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              Stack(
                children: [
                  _DressPreview(
                    store,
                    pick,
                    text: sample,
                    height: kind == 'wall' ? 365 : 285,
                    wall: matched || kind == 'set',
                  ),
                  if (kind == 'bubble' || kind == 'set')
                    Positioned(
                      bottom: 8,
                      left: 8,
                      right: 8,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _PreviewButton('试写一句话', typeSample),
                          if (kind == 'bubble' && art.wall.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            _PreviewButton(
                              matched ? '当前背景' : '同款背景',
                              () => setState(() => matched = !matched),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (kind == 'frame')
                    Positioned(
                      bottom: 5,
                      left: 0,
                      right: 0,
                      child: Align(
                        alignment: matched
                            ? Alignment.center
                            : const Alignment(-.63, 0),
                        child: _PreviewButton(
                          matched ? '头像预览' : '聊天预览',
                          () => setState(() => matched = !matched),
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 17, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        store.name(pick),
                        style: TextStyle(
                          fontSize: 20,
                          color: context.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!owned && !free && api.pointsEnabled && !archived)
                      _Balance(store.coins),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  free
                      ? '免费使用'
                      : owned && expiry != null
                      ? '$expiry 到期'
                      : owned
                      ? '永久拥有'
                      : kind == 'set'
                      ? '包含头像框与聊天气泡，背景可单独免费使用。'
                      : store.series(id).s('slogan'),
                  style: TextStyle(
                    color: _shopSecondary(context),
                    fontSize: 14,
                  ),
                ),
              ),
              if (!owned && !free && store.buying && terms.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 5),
                  child: Row(
                    children: [
                      for (final option in terms) ...[
                        if (option != terms.first) const SizedBox(width: 10),
                        Expanded(
                          child: _TermButton(
                            label: option == 'permanent' ? '永久拥有' : '使用 30 天',
                            price: store.price(pick, option),
                            selected: chosen == option,
                            tap: () => setState(() => plan = option),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (kind == 'set' &&
                    chosen != null &&
                    store.payable(pick, chosen).length == 1)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Text(
                      '仅需购买${_typeNames[store.payable(pick, chosen).single.kind]}，已拥有的另一件不重复收费。',
                      style: TextStyle(
                        fontSize: 13,
                        color: _shopSecondary(context),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              ColoredBox(
                color: context.canvas,
                child: const SizedBox(height: 8),
              ),
              if (related.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                  child: Text(
                    '同系列装扮',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: context.ink,
                    ),
                  ),
                ),
                SizedBox(
                  height: narrow ? 136 : 128,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: related.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final next = related[i];

                      return SizedBox(
                        width: narrow ? 94 : 88,
                        child: Tap(
                          onTap: () => choose(_pick(id, next)),
                          child: Column(
                            children: [
                              Container(
                                height: 82,
                                width: double.infinity,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: art.tint,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: switch (next) {
                                  'bubble' => Padding(
                                    padding: const EdgeInsets.all(3),
                                    child: Art(art.bubble, fit: BoxFit.contain),
                                  ),
                                  'frame' => Center(
                                    child: _DressedFace(id, 56),
                                  ),
                                  'card' => ContentImage(
                                    art.banner,
                                    alignment: const Alignment(.84, 0),
                                    fit: BoxFit.cover,
                                    cacheWidth: 480,
                                  ),
                                  'set' => _SetThumbnail(id),
                                  _ => ContentImage(
                                    art.wall,
                                    fit: BoxFit.cover,
                                    cacheWidth: 480,
                                  ),
                                },
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _typeNames[next]!,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (more.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: Text(
                    '更多${_typeNames[kind]}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: context.ink,
                    ),
                  ),
                ),
                _ProductWall(store, more, choose),
              ],
            ],
          ),
          bottomNavigationBar: DecoratedBox(
            decoration: BoxDecoration(
              color: context.paper,
              border: Border(top: BorderSide(color: context.line, width: .5)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                key: const ValueKey('dress-actions'),
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 10),
                child: Row(
                  children: [
                    if (owned && store.buying && terms.isNotEmpty) ...[
                      SizedBox(
                        height: 48,
                        child: LinkText(
                          terms.contains('monthly') ? '续期' : '永久拥有',
                          store.busy ? null : () => renew(terms),
                          color: _shopSecondary(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: showPaid && cost > store.coins
                          ? Container(
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: context.field,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '还差 ',
                                    style: TextStyle(color: context.ink),
                                  ),
                                  DiamondAmount(
                                    cost - store.coins,
                                    color: context.ink,
                                    size: 16,
                                  ),
                                ],
                              ),
                            )
                          : Primary(
                              showPaid ? '$action · $cost 钻石' : action,
                              archived && !owned ||
                                      free && inUse ||
                                      !free &&
                                          !showPaid &&
                                          (!owned || !store.enabled && !inUse)
                                  ? null
                                  : () => apply(showPaid ? chosen! : 'equip'),
                              busy: store.busy,
                              accent: _shopBlue,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PreviewButton extends StatelessWidget {
  const _PreviewButton(this.label, this.action);
  final String label;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) => Tap(
    onTap: action,
    child: SizedBox(
      height: 44,
      child: Center(
        widthFactor: 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
          decoration: BoxDecoration(
            color: context.paper.withValues(alpha: .94),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: context.ink),
          ),
        ),
      ),
    ),
  );
}

class _TermButton extends StatelessWidget {
  const _TermButton({
    required this.label,
    required this.price,
    required this.selected,
    required this.tap,
  });
  final String label;
  final int price;
  final bool selected;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: Tap(
      onTap: tap,
      radius: 10,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? context.sky : context.field,
          border: Border.all(color: selected ? blue : context.line, width: 1.5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: context.ink),
            ),
            const SizedBox(height: 4),
            DiamondAmount(
              price,
              color: selected ? (context.dark ? blue : _shopBlue) : context.ink,
              size: 17,
            ),
          ],
        ),
      ),
    ),
  );
}
