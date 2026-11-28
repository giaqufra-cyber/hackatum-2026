import 'package:flutter/material.dart';

import '../theme.dart';

class RatschNavItem {
  const RatschNavItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

const ratschNavItems = [
  RatschNavItem('Map', Icons.map_outlined),
  RatschNavItem('Tree', Icons.park_outlined),
  RatschNavItem('Wall', Icons.chat_bubble_outline),
  RatschNavItem('Shop', Icons.storefront_outlined),
];

/// Bottom navigation: selected tab gets a filled forest pill and a dot.
class RatschBottomNav extends StatelessWidget {
  const RatschBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: RatschColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              for (var i = 0; i < ratschNavItems.length; i++)
                Expanded(
                  child: _NavButton(
                    item: ratschNavItems[i],
                    selected: i == currentIndex,
                    onTap: () => onTap(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final RatschNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkResponse(
      onTap: onTap,
      radius: 32,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: selected ? RatschColors.forest : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(
              item.icon,
              size: 20,
              color: selected ? Colors.white : RatschColors.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            item.label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? RatschColors.ink : RatschColors.muted,
            ),
          ),
          const SizedBox(height: 3),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: selected ? 1 : 0,
            child: Container(
              width: 4,
              height: 4,
              decoration: const BoxDecoration(
                color: RatschColors.forest,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
