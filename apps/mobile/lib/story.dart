part of 'main.dart';

const _storyRing = LinearGradient(
  colors: [
    Color(0xFFFFD944),
    Color(0xFFF98218),
    Color(0xFFF12C50),
    Color(0xFFDD2CCF),
  ],
  stops: [.08, .33, .60, .97],
  begin: Alignment.bottomLeft,
  end: Alignment.topRight,
);

bool _mayCreateStory(Client api) =>
    api.can('social.stories.view') &&
    api.can('social.stories.publish') &&
    api.can('social.chat.media');

bool _unreadStory(List<Data> items) =>
    items.any((s) => !s.yes('viewed') && !s.yes('mine'));

List<List<Data>> _storyGroups(List<Data> items) {
  final grouped = <String, List<Data>>{};
  for (final s in items) {
    final id = s.item('person').s('id');
    if (id.isNotEmpty) (grouped[id] ??= []).add(s);
  }
  final groups = grouped.values.toList();
  for (final group in groups) {
    group.sort((a, b) => a.s('time').compareTo(b.s('time')));
  }
  int order(List<Data> group) => group.first.yes('mine')
      ? 0
      : _unreadStory(group)
      ? 1
      : 2;
  groups.sort((a, b) {
    final difference = order(a) - order(b);
    return difference != 0
        ? difference
        : b.last.s('time').compareTo(a.last.s('time'));
  });
  return groups;
}

class _StoryOutline extends StatelessWidget {
  const _StoryOutline({super.key, required this.unread});
  final bool unread;
  @override
  Widget build(BuildContext context) {
    final outline = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          width: unread ? 2.4 : 1.3,
          color: unread ? white : context.ink.withValues(alpha: .32),
        ),
      ),
    );
    return unread
        ? ShaderMask(
            shaderCallback: _storyRing.createShader,
            blendMode: BlendMode.srcIn,
            child: outline,
          )
        : outline;
  }
}

class StoryRail extends StatelessWidget {
  const StoryRail({super.key, required this.stories, required this.onCreate});
  final List<Data> stories;
  final VoidCallback onCreate;
  static double _diameter(BuildContext context) =>
      (MediaQuery.sizeOf(context).width * .15).clamp(54.0, 60.0);
  static double heightOf(BuildContext context) =>
      _diameter(context) +
      20 +
      MediaQuery.textScalerOf(context).scale(12) * 1.3;
  @override
  Widget build(BuildContext context) {
    final api = context.app;
    final groups = _storyGroups(stories);
    final diameter = _diameter(context);
    final canPost = _mayCreateStory(api);
    final add = canPost && (groups.isEmpty || !groups.first.first.yes('mine'));
    final contrast = context.dark ? Colors.black : Colors.white;
    return Container(
      height: heightOf(context),
      decoration: api.settings.n('appearance') == 0
          ? null
          : BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .55, 1],
                colors: [
                  contrast.withValues(alpha: 0),
                  contrast.withValues(alpha: 0),
                  contrast.withValues(alpha: .26),
                ],
              ),
            ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(7, 3, 7, 9),
        itemCount: groups.length + (add ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(width: 4),
        itemBuilder: (context, i) {
          final index = i - (add ? 1 : 0);
          final items = index < 0 ? <Data>[] : groups[index];
          final own = items.isEmpty || items.first.yes('mine');
          final person = own ? api.me : items.first.item('person');
          final label = own ? '你的动态' : nameOf(person);
          final fresh = _unreadStory(items);
          final ring = items.isNotEmpty;
          return Semantics(
            button: true,
            label: fresh ? '$label，有未读动态' : label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: items.isEmpty
                  ? onCreate
                  : () => context.go(
                      StoryViewerPage(groups: groups, initialGroup: index),
                      modal: true,
                    ),
              child: SizedBox(
                width: diameter + 10,
                child: Column(
                  children: [
                    SizedBox.square(
                      dimension: diameter,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (ring)
                            Positioned.fill(
                              child: _StoryOutline(
                                unread: fresh,
                                key: ValueKey(
                                  'story-ring-${person.s('id')}-${fresh ? 'new' : 'seen'}',
                                ),
                              ),
                            ),
                          Face(person, size: diameter - 9, frame: false),
                          if (own && canPost)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Semantics(
                                button: true,
                                label: '添加限时动态',
                                child: GestureDetector(
                                  key: const ValueKey('add-story'),
                                  onTap: onCreate,
                                  behavior: HitTestBehavior.opaque,
                                  child: SizedBox.square(
                                    dimension: 28,
                                    child: Align(
                                      alignment: Alignment.bottomRight,
                                      child: Container(
                                        width: 21,
                                        height: 21,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: context.dark
                                              ? white
                                              : const Color(0xFF202429),
                                          border: Border.all(
                                            color: context.paper,
                                            width: 2,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.add_rounded,
                                          size: 16,
                                          color: context.dark
                                              ? Colors.black
                                              : white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: context.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
