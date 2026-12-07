import 'package:flutter/material.dart';

import 'models.dart';

/// 화면 공통 스크롤 영역
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 1100});
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.onTap,
  });
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Colors.white,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: appLine),
        ),
        child: child,
      ),
    ),
  );
}

class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: appInk,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  color: appMuted,
                  height: 1.45,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              color: appInk,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.color = appPrimary});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withAlpha(28),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}

class EmptyMessage extends StatelessWidget {
  const EmptyMessage({super.key, required this.icon, required this.message});
  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 22),
    child: Column(
      children: [
        Icon(icon, color: const Color(0xFFB7BED1), size: 32),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: appMuted, fontSize: 13),
        ),
      ],
    ),
  );
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar({
    super.key,
    required this.person,
    this.size = 36,
    this.color = appPrimary,
  });
  final Person person;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: size / 2,
    backgroundColor: color.withAlpha(30),
    child: Text(
      person.initial,
      style: TextStyle(
        color: color,
        fontWeight: FontWeight.w800,
        fontSize: size * 0.4,
      ),
    ),
  );
}

/// 일정 블록의 색: 그룹 일정은 그룹 색, 기념일은 주황, 나머지는 제목마다 다른 색
ToneColor slotTone(BusySlot slot, String visibleTitle) {
  if (slot.source == BusySource.meeting) {
    return toneForColor(slot.groupColor ?? meetingColor);
  }
  if (slot.kind == ScheduleKind.marker) return markerTone;
  return toneForTitle(visibleTitle);
}

IconData slotIcon(BusySlot slot) =>
    slot.source == BusySource.meeting ? Icons.groups_rounded : slot.kind.icon;

/// 일정 한 줄 (시간 · 제목 · 성격)
class SlotTile extends StatelessWidget {
  const SlotTile({
    super.key,
    required this.title,
    this.titleMaxLines = 1,
    required this.timeLabel,
    required this.kind,
    this.isMeeting = false,
    this.tone,
    this.trailing,
    this.onTap,
  });
  final String title;
  final int titleMaxLines;
  final String timeLabel;
  final ScheduleKind kind;
  final bool isMeeting;
  final ToneColor? tone;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t =
        tone ??
        (isMeeting
            ? toneForColor(meetingColor)
            : (kind == ScheduleKind.marker ? markerTone : toneForTitle(title)));
    final color = t.foreground;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: t.background,
                borderRadius: BorderRadius.circular(10),
                border: kind == ScheduleKind.flexible && !isMeeting
                    ? Border.all(color: color.withAlpha(140))
                    : null,
              ),
              child: Icon(
                isMeeting ? Icons.groups_rounded : kind.icon,
                size: 17,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: titleMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: appInk,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    timeLabel,
                    style: const TextStyle(color: appMuted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Pill(
              isMeeting ? '그룹' : kind.label,
              color: isMeeting ? meetingColor : kind.color,
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

String slotTimeLabel(BusySlot slot) =>
    slot.allDay ? '하루 종일' : formatTimeRange(slot.startMinute, slot.endMinute);

/// AI 기능 안내 배너
class AiBanner extends StatelessWidget {
  const AiBanner({
    super.key,
    required this.title,
    required this.message,
    this.action,
  });
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFFEEF0FF), Color(0xFFF4F0FF)],
      ),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFDCDDFB)),
    ),
    child: Row(
      children: [
        const Icon(Icons.auto_awesome, color: appPrimary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: appInk,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                message,
                style: const TextStyle(
                  color: appMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        if (action != null) ...[const SizedBox(width: 8), action!],
      ],
    ),
  );
}

class KindLegend extends StatelessWidget {
  const KindLegend({super.key, this.includeMeeting = true});
  final bool includeMeeting;

  @override
  Widget build(BuildContext context) {
    Widget item(IconData icon, String label, {bool outlined = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 16,
          decoration: BoxDecoration(
            color: const Color(0xFFEFF1F7),
            borderRadius: BorderRadius.circular(4),
            border: outlined
                ? Border.all(color: appMuted)
                : const Border(left: BorderSide(color: appMuted, width: 3)),
          ),
          child: Icon(icon, size: 11, color: appInk),
        ),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(color: appMuted, fontSize: 11)),
      ],
    );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        item(Icons.lock_rounded, '고정'),
        item(Icons.swap_vert_rounded, '조정 가능', outlined: true),
        item(Icons.cake_rounded, '기념일'),
        if (includeMeeting) item(Icons.groups_rounded, '그룹 일정'),
        const Text(
          '· 색은 일정마다 달라요',
          style: TextStyle(color: appMuted, fontSize: 11),
        ),
      ],
    );
  }
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}
