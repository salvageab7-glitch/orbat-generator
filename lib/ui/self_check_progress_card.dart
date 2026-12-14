import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/self_check.dart';
import '../i18n/l10n.dart';
import 'theme/onyx_tokens.dart';

/// Small modal card shown while a self-check is running.
///
/// The ring is determinate: [SelfCheckProgress.completed] / total steps.
/// Step changes animate smoothly, and the long smoke-render step adds a small
/// orbiting dot so the card does not look frozen.
class SelfCheckProgressCard extends StatefulWidget {
  final ValueListenable<SelfCheckProgress> progress;

  const SelfCheckProgressCard({super.key, required this.progress});

  @override
  State<SelfCheckProgressCard> createState() => _SelfCheckProgressCardState();
}

class _SelfCheckProgressCardState extends State<SelfCheckProgressCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onyx = theme.extension<OnyxSemanticColors>();
    final Color track = onyx?.lift ?? theme.colorScheme.surfaceContainerHighest;
    final Color accent = onyx?.ink ?? theme.colorScheme.primary;
    final Color titleColor = onyx?.ink ?? theme.colorScheme.onSurface;
    final Color muted = onyx?.ink3 ?? theme.hintColor;

    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(
          tr('环境自检'),
          style: onyx != null
              ? onyxText(size: 20, weight: FontWeight.w700, color: titleColor)
              : null,
        ),
        content: SizedBox(
          width: 260,
          child: ValueListenableBuilder<SelfCheckProgress>(
            valueListenable: widget.progress,
            builder: (context, value, _) {
              final bool longStep = value.total == 9 && value.completed == 8;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: value.value),
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutCubic,
                    builder: (context, animated, _) {
                      final int percent = (animated * 100).round();
                      return SizedBox(
                        width: 96,
                        height: 96,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            CircularProgressIndicator(
                              value: 1,
                              strokeWidth: 7,
                              color: track,
                            ),
                            CircularProgressIndicator(
                              value: animated,
                              strokeWidth: 7,
                              color: accent,
                            ),
                            if (longStep)
                              AnimatedBuilder(
                                animation: _orbit,
                                builder: (context, _) => Transform.rotate(
                                  angle: _orbit.value * math.pi * 2,
                                  child: Align(
                                    alignment: Alignment.topCenter,
                                    child: Padding(
                                      padding: const EdgeInsets.only(top: 1),
                                      child: Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                          boxShadow: <BoxShadow>[
                                            BoxShadow(
                                              color:
                                                  accent.withValues(alpha: 0.5),
                                              blurRadius: 5,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            Center(
                              child: Text(
                                '$percent%',
                                style: onyx != null
                                    ? onyxText(
                                        size: 20,
                                        weight: FontWeight.w700,
                                        color: titleColor,
                                      )
                                    : TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        color: titleColor,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    value.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: onyx != null
                        ? onyxText(
                            size: 13,
                            weight: FontWeight.w500,
                            color: titleColor,
                          )
                        : TextStyle(fontSize: 13, color: titleColor),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${value.completed} / ${value.total}',
                    style: onyx != null
                        ? onyxText(
                            size: 11.5,
                            weight: FontWeight.w500,
                            color: muted,
                          )
                        : TextStyle(fontSize: 11.5, color: muted),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    tr('自检进行中，请稍候'),
                    textAlign: TextAlign.center,
                    style: onyx != null
                        ? onyxText(
                            size: 11,
                            weight: FontWeight.w400,
                            color: muted,
                          )
                        : TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
