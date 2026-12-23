part of 'main.dart';

class _ThemeBanner extends StatelessWidget {
  const _ThemeBanner(this.art);
  final DressArt art;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: art.surface(context),
    child: ContentImage(
      art.banner,
      fit: BoxFit.cover,
      alignment: const Alignment(.54, -.10),
      opacity: AlwaysStoppedAnimation(context.dark ? .24 : .44),
      excludeFromSemantics: true,
    ),
  );
}

class _DressTheme extends StatefulWidget {
  const _DressTheme(this.store, {this.initial});
  final int? initial;
  final _Wardrobe store;
  @override
  State<_DressTheme> createState() => _DressThemeState();
}

class _DressThemeState extends State<_DressTheme> {
  _Wardrobe get store => widget.store;
  late int selected = widget.initial ?? store.api.settings.n('appearance');
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final art = api.dress(selected);
    final id = art?.id ?? 0;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final applied = id == api.settings.n('appearance');
        final bubble = api.dress(store.equipped('bubble'));
        final wall = int.tryParse(api.settings.s('wallpaper')) ?? -1;
        final wallpaper = wall < 0
            ? null
            : publicImage(api, api.background(wall, wall: true));
        final sample = Text(
          store.series(id).s('slogan', '今天也要开心呀！'),
          style: TextStyle(color: bubble?.ink ?? white, fontSize: 16),
        );
        return Scaffold(
          backgroundColor: context.paper,
          appBar: Header(
            '个性主题',
            trailing: [
              LinkText(
                '深浅模式',
                () => themeChoice(context),
                color: context.dark ? blue : _shopBlue,
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Stack(
                children: [
                  SizedBox(
                    height: 104,
                    width: double.infinity,
                    child: art == null
                        ? ColoredBox(color: context.sky)
                        : _ThemeBanner(art),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                    child: Row(
                      children: [
                        Face(api.me, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            nameOf(api.me),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        Icon(CI.add, color: context.ink, size: 26),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 78),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(18),
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: art?.surface(context) ?? context.canvas,
                          image: wallpaper == null
                              ? null
                              : DecorationImage(
                                  image: wallpaper,
                                  onError: (_, _) {},
                                  fit: BoxFit.cover,
                                  alignment: Alignment.topCenter,
                                ),
                        ),
                        padding: const EdgeInsets.symmetric(
                          vertical: 25,
                          horizontal: 16,
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const Art('face/default', size: 38, radius: 20),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: context.paper,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      '换个主题，换个心情',
                                      style: TextStyle(
                                        color: context.ink,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Flexible(
                                  child: bubble != null
                                      ? DressBubble(bubble, child: sample)
                                      : Container(
                                          decoration: BoxDecoration(
                                            color: art?.accent ?? blue,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          padding: const EdgeInsets.all(12),
                                          child: sample,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Face(api.me, size: 38),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                child: Text(
                  '${store.title(id)}主题',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    color: context.ink,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '免费 · 首页顶图、导航配色、聊天底色',
                  style: TextStyle(
                    fontSize: 14,
                    color: context.ink.withValues(alpha: .72),
                  ),
                ),
              ),
              _ThemeGrid(store, id, (n) => setState(() => selected = n)),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Primary(
                applied ? '使用中' : '使用主题',
                applied
                    ? null
                    : () => store.write(context, 'profile', {
                        'settings': {'appearance': id},
                      }, '已使用${store.title(id)}主题'),
                busy: store.busy,
                accent: art?.accent ?? _shopBlue,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThemeGrid extends StatelessWidget {
  const _ThemeGrid(this.store, this.id, this.onSelect);
  final _Wardrobe store;
  final int id;
  final ValueChanged<int> onSelect;
  @override
  Widget build(BuildContext context) => GridView.count(
    crossAxisCount: MediaQuery.sizeOf(context).width < 355 ? 2 : 3,
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    childAspectRatio: .92,
    children: [
      for (final n in [
        0,
        ...store.packs
            .where((p) => store.supports(p, 'card'))
            .map((e) => e.n('id')),
      ])
        Semantics(
          selected: id == n,
          child: Tap(
            onTap: () => onSelect(n),
            child: Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      border: Border.all(
                        width: 2,
                        color: id == n
                            ? (context.dark ? blue : _shopBlue)
                            : Colors.transparent,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: n == 0
                          ? ColoredBox(
                              color: context.sky,
                              child: const Center(
                                child: Art('entry/2', size: 52),
                              ),
                            )
                          : ContentImage(
                              store.art(n).banner,
                              alignment: const Alignment(.95, 0),
                              fit: BoxFit.cover,
                              cacheWidth: 480,
                            ),
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  store.title(n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: context.ink, fontSize: 14),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
