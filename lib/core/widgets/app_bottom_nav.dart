import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.activeIndex,
    required this.onSelect,
  });

  final int activeIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              _NavItem(
                label: 'Panel',
                icon: Icons.grid_view_rounded,
                outlinedIcon: Icons.grid_view_outlined,
                active: activeIndex == 0,
                onTap: () => onSelect(0),
              ),
              _NavItem(
                label: 'Konular',
                icon: Icons.menu_book_rounded,
                outlinedIcon: Icons.menu_book_outlined,
                active: activeIndex == 1,
                onTap: () => onSelect(1),
              ),
              _CenterAction(
                active: activeIndex == 2,
                onTap: () => onSelect(2),
              ),
              _NavItem(
                label: 'Analiz',
                icon: Icons.show_chart_rounded,
                outlinedIcon: Icons.show_chart_rounded,
                active: activeIndex == 3,
                onTap: () => onSelect(3),
              ),
              _NavItem(
                label: 'Profil',
                icon: Icons.person_rounded,
                outlinedIcon: Icons.person_outline_rounded,
                active: activeIndex == 4,
                onTap: () => onSelect(4),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.outlinedIcon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData outlinedIcon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = active ? colors.primary : colors.textMuted;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              active ? icon : outlinedIcon,
              color: color,
              size: 22,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CenterAction extends StatelessWidget {
  const _CenterAction({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final buttonBg = active ? colors.primary : colors.textPrimary;
    final buttonFg = active ? colors.onPrimary : colors.background;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: buttonBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                Icons.add_rounded,
                size: 24,
                color: buttonFg,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Ekle',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: 10,
                    color: active ? colors.primary : colors.textMuted,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
