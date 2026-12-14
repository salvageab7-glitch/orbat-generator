import 'package:flutter/material.dart';

import '../../i18n/l10n.dart';
import 'onyx_tokens.dart';

/// Visual pilot for the Onyx Chapters tokens.
///
/// This page is intentionally self-contained: it proves the palette, type,
/// posters, rails and controls without changing the existing workflow screens.
class OnyxPreviewPage extends StatelessWidget {
  const OnyxPreviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OnyxColors.page,
      appBar: AppBar(
        backgroundColor: OnyxColors.page,
        foregroundColor: OnyxColors.ink,
        title: Text(tr('Onyx 风格预览')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          OnyxSpace.textMargin,
          OnyxSpace.x8,
          OnyxSpace.textMargin,
          OnyxSpace.x24,
        ),
        children: <Widget>[
          _Header(),
          const SizedBox(height: OnyxSpace.x24),
          _HeroFigure(),
          const SizedBox(height: OnyxSpace.x20),
          _BarChart(),
          const SizedBox(height: OnyxSpace.x24),
          _HueCard(),
          const SizedBox(height: OnyxSpace.x24),
          _SectionHead(title: tr('队列'), count: '3 of 6'),
          const SizedBox(height: OnyxSpace.x12),
          _MediaRow(
              poster: OnyxPoster.vermilion,
              title: 'Harbour Waltz',
              meta: '6 parts · 4 min'),
          const SizedBox(height: OnyxSpace.x8),
          _MediaRow(
              poster: OnyxPoster.navy,
              title: 'Lantern Study',
              meta: '5 parts · 4 min'),
          const SizedBox(height: OnyxSpace.x8),
          _MediaRow(
              poster: OnyxPoster.teal,
              title: 'Slow Rain',
              meta: '3 parts · 5 min'),
          const SizedBox(height: OnyxSpace.x24),
          _SectionHead(title: tr('进度'), count: '4 of 6'),
          const SizedBox(height: OnyxSpace.x12),
          _NotchedRail(parts: 6, reached: 4),
          const SizedBox(height: OnyxSpace.x16),
          _StepRow(
            done: true,
            title: '资料整理',
            meta: 'STEP 1 · READY',
          ),
          _StepRow(
            done: false,
            current: true,
            title: '识图生成',
            meta: 'STEP 2 · RUNNING',
            trailing: '12 s',
          ),
          _StepRow(
            done: false,
            title: '校验与修复',
            meta: 'STEP 3 · WAITING',
          ),
          const SizedBox(height: OnyxSpace.x24),
          Row(
            children: const <Widget>[
              Expanded(
                  child: _StatTile(
                      label: 'STREAK', value: '12', unit: '天', dots: 7)),
              SizedBox(width: OnyxSpace.x10),
              Expanded(
                  child: _StatTile(
                      label: 'NODES', value: '128', unit: '节点', dots: 7)),
            ],
          ),
          const SizedBox(height: OnyxSpace.x24),
          _ControlRow(),
          const SizedBox(height: OnyxSpace.x24),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: OnyxSpace.x6,
                vertical: OnyxSpace.x6,
              ),
              decoration: BoxDecoration(
                color: OnyxColors.sheet,
                borderRadius: BorderRadius.circular(OnyxRadii.full),
                border: Border.all(
                  color: OnyxColors.ink.withValues(alpha: 0.08),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _TabSlot(icon: Icons.folder_outlined, selected: false),
                  _TabSlot(icon: Icons.account_tree_outlined, selected: true),
                  _TabSlot(icon: Icons.photo_outlined, selected: false),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '编制生成器',
                style:
                    onyxText(size: 32, weight: FontWeight.w800, height: 1.15),
              ),
              const SizedBox(height: OnyxSpace.x4),
              Text(
                'Onyx Chapters · 视觉试点',
                style: onyxText(
                    size: 13, weight: FontWeight.w500, color: OnyxColors.ink3),
              ),
            ],
          ),
        ),
        Container(
          width: OnyxSizes.discSmall,
          height: OnyxSizes.discSmall,
          decoration: const BoxDecoration(
            color: OnyxColors.key,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.tune, size: 17, color: OnyxColors.ink),
        ),
      ],
    );
  }
}

class _HeroFigure extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Text(
          '128',
          style: onyxText(size: 64, weight: FontWeight.w800, height: 1.0),
        ),
        const SizedBox(width: OnyxSpace.x6),
        Text(
          '节点',
          style: onyxText(
              size: 24, weight: FontWeight.w800, color: OnyxColors.ink2),
        ),
        const Spacer(),
        Text(
          '红牌 0',
          style: onyxText(
              size: 13, weight: FontWeight.w600, color: OnyxColors.ink3),
        ),
      ],
    );
  }
}

class _BarChart extends StatelessWidget {
  static const _heights = <double>[34, 46, 58, 42, 66, 50, 88];

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        for (var i = 0; i < _heights.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: OnyxSpace.x8),
          Expanded(
            child: Column(
              children: <Widget>[
                Text(
                  '${_heights[i].round()}',
                  style: onyxText(
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: i == _heights.length - 1
                        ? OnyxColors.ink
                        : OnyxColors.ink3,
                  ),
                ),
                const SizedBox(height: OnyxSpace.x6),
                Container(
                  height: _heights[i],
                  decoration: BoxDecoration(
                    color: i == _heights.length - 1
                        ? OnyxColors.ink
                        : OnyxColors.key,
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                const SizedBox(height: OnyxSpace.x6),
                Text(
                  const <String>['F', 'S', 'S', 'M', 'T', 'W', 'T'][i],
                  style: onyxText(
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: i == _heights.length - 1
                        ? OnyxColors.ink
                        : OnyxColors.ink3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _HueCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(OnyxSpace.x16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFFE23A22),
            Color(0xFFA8200F),
            Color(0xFF3E1512)
          ],
          stops: <double>[0, 0.52, 1],
        ),
        borderRadius: BorderRadius.circular(OnyxRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              _ScrimDisc(icon: Icons.arrow_back, onTap: () {}),
              const Spacer(),
              _ScrimDisc(icon: Icons.refresh, onTap: () {}),
            ],
          ),
          const SizedBox(height: OnyxSpace.x16),
          Text(
            'Harbour Waltz',
            style: onyxText(
                size: 36, weight: FontWeight.w800, color: OnyxColors.ink),
          ),
          const SizedBox(height: OnyxSpace.x8),
          Text(
            '当前编制 · 6 parts · 128 nodes',
            style: onyxText(
              size: 12.5,
              weight: FontWeight.w500,
              color: OnyxColors.ink.withValues(alpha: 0.68),
            ),
          ),
          const SizedBox(height: OnyxSpace.x16),
          FilledButton.icon(
            onPressed: () {},
            style: FilledButton.styleFrom(
              backgroundColor: OnyxColors.ink,
              foregroundColor: OnyxColors.onWhite,
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: Text(tr('继续生成')),
          ),
        ],
      ),
    );
  }
}

class _ScrimDisc extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ScrimDisc({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(OnyxRadii.full),
      child: Container(
        width: OnyxSizes.discSmall,
        height: OnyxSizes.discSmall,
        decoration: BoxDecoration(
          color: OnyxColors.scrimControl,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 16, color: OnyxColors.ink),
      ),
    );
  }
}

class _SectionHead extends StatelessWidget {
  final String title;
  final String count;

  const _SectionHead({required this.title, required this.count});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(title, style: onyxText(size: 17, weight: FontWeight.w800)),
        const Spacer(),
        Text(
          count,
          style: onyxText(
              size: 13, weight: FontWeight.w600, color: OnyxColors.ink3),
        ),
      ],
    );
  }
}

class _MediaRow extends StatelessWidget {
  final OnyxPoster poster;
  final String title;
  final String meta;

  const _MediaRow({
    required this.poster,
    required this.title,
    required this.meta,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: OnyxSpace.x10,
        vertical: OnyxSpace.x8,
      ),
      decoration: BoxDecoration(
        color: OnyxColors.sheet,
        borderRadius: BorderRadius.circular(OnyxRadii.row),
      ),
      child: Row(
        children: <Widget>[
          _Poster(poster: poster, width: 96, height: 54),
          const SizedBox(width: OnyxSpace.x14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: onyxText(size: 16, weight: FontWeight.w700)),
                const SizedBox(height: OnyxSpace.x4),
                Text(
                  meta,
                  style: onyxText(
                      size: 12,
                      weight: FontWeight.w500,
                      color: OnyxColors.ink3),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18, color: OnyxColors.lift),
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  final OnyxPoster poster;
  final double width;
  final double height;

  const _Poster({
    required this.poster,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(OnyxRadii.thumb),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(gradient: poster.gradient),
        child: Stack(
          children: <Widget>[
            Positioned(
              right: -8,
              top: -10,
              child: Container(
                width: height * 0.9,
                height: height * 0.9,
                decoration: BoxDecoration(
                  color: poster.motif,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              left: 8,
              right: 8,
              bottom: 10,
              child: Container(
                height: 8,
                decoration: BoxDecoration(
                  color: poster.quiet,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotchedRail extends StatelessWidget {
  final int parts;
  final int reached;

  const _NotchedRail({required this.parts, required this.reached});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (var i = 0; i < parts; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: OnyxSizes.railGap),
          Expanded(
            child: Container(
              height: OnyxSizes.railHeight,
              decoration: BoxDecoration(
                color: i < reached ? OnyxColors.ink : OnyxColors.lift,
                borderRadius: BorderRadius.circular(OnyxSizes.railHeight),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  final bool done;
  final bool current;
  final String title;
  final String meta;
  final String? trailing;

  const _StepRow({
    required this.done,
    required this.title,
    required this.meta,
    this.current = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final Color background = current ? OnyxColors.sheet : Colors.transparent;
    final Color titleColor = done || current ? OnyxColors.ink : OnyxColors.ink2;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: OnyxSpace.x12,
        vertical: OnyxSpace.x12,
      ),
      margin: const EdgeInsets.only(bottom: OnyxSpace.x4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(OnyxRadii.row),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: done
                  ? OnyxColors.ink
                  : current
                      ? OnyxColors.key
                      : OnyxColors.sheet,
              shape: BoxShape.circle,
            ),
            child: Icon(
              done ? Icons.check : Icons.more_horiz,
              size: 14,
              color: done ? OnyxColors.onWhite : OnyxColors.ink3,
            ),
          ),
          const SizedBox(width: OnyxSpace.x14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: onyxText(
                      size: 16, weight: FontWeight.w700, color: titleColor),
                ),
                const SizedBox(height: OnyxSpace.x2),
                Text(
                  meta,
                  style: onyxText(
                      size: 10.5,
                      weight: FontWeight.w700,
                      color: OnyxColors.ink3),
                ),
              ],
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: onyxText(
                  size: 13, weight: FontWeight.w600, color: OnyxColors.ink3),
            ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final int dots;

  const _StatTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.dots,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 116,
      padding: const EdgeInsets.all(OnyxSpace.x14),
      decoration: BoxDecoration(
        color: OnyxColors.sheet,
        borderRadius: BorderRadius.circular(OnyxRadii.tile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: onyxText(
                size: 10.5,
                weight: FontWeight.w700,
                color: OnyxColors.ink3,
                letterSpacing: 0.7),
          ),
          const SizedBox(height: OnyxSpace.x4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(value, style: onyxText(size: 30, weight: FontWeight.w800)),
              const SizedBox(width: OnyxSpace.x4),
              Text(unit,
                  style: onyxText(
                      size: 14,
                      weight: FontWeight.w700,
                      color: OnyxColors.ink2)),
            ],
          ),
          const Spacer(),
          Row(
            children: <Widget>[
              for (var i = 0; i < dots; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: OnyxSpace.x4),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: i < dots - 1 ? OnyxColors.ink : OnyxColors.lift,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ControlRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        _SquareKey(icon: Icons.image_outlined, caption: '资料'),
        const SizedBox(width: OnyxSpace.x8),
        _SquareKey(icon: Icons.auto_awesome_outlined, caption: '生成'),
        const SizedBox(width: OnyxSpace.x8),
        _SquareKey(icon: Icons.photo_outlined, caption: '出图'),
        const SizedBox(width: OnyxSpace.x8),
        _SquareKey(icon: Icons.settings_outlined, caption: '设置'),
      ],
    );
  }
}

class _SquareKey extends StatelessWidget {
  final IconData icon;
  final String caption;

  const _SquareKey({required this.icon, required this.caption});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: <Widget>[
          Container(
            height: OnyxSizes.squareKey,
            decoration: BoxDecoration(
              color: OnyxColors.key,
              borderRadius: BorderRadius.circular(OnyxRadii.key),
            ),
            child: Icon(icon, size: 17, color: OnyxColors.ink),
          ),
          const SizedBox(height: OnyxSpace.x6),
          Text(
            caption,
            style: onyxText(
                size: 10.5, weight: FontWeight.w600, color: OnyxColors.ink3),
          ),
        ],
      ),
    );
  }
}

class _TabSlot extends StatelessWidget {
  final IconData icon;
  final bool selected;

  const _TabSlot({required this.icon, required this.selected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 44,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: selected ? OnyxColors.lift : Colors.transparent,
        borderRadius: BorderRadius.circular(OnyxRadii.full),
      ),
      child: Icon(
        icon,
        size: 18,
        color: selected ? OnyxColors.ink : OnyxColors.ink3,
      ),
    );
  }
}
