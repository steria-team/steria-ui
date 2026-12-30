# Liquid Glass UI pass
Flutter GlassSurface is a custom, cross-platform interpretation, not the native Apple material. Design references:
- [Apple: Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Apple: Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- [Apple: Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)
- [Apple: Adopting Liquid Glass](https://developer.apple.com/documentation/TechnologyOverviews/adopting-liquid-glass)

## Surfaces reviewed
- Home, search and tabs: floating navigation/search, photo cards remain content; short press feedback and tab morph; no animation while idle.
- House, architect, drawing history, release history: Cupertino routes; photo/AI segmented control and prompt button use a regular-contrast glass control; hero/route animation respects preference; associated data loaders and legacy paths remain unchanged.
- Picture viewer: explicit accessible glass close control; gesture zoom/swipe directly controlled; inertial settling disabled under reduced motion.
- City map and feature details: dark tile filter from existing building map; floating overlays; readable shared sheet with explicit close; briefly fade sheet content as information arrives. Geometry remains data, no per-marker blur.
- Settings, owner journal, prompt, information sheets: regular tinted material for text and adaptive controls; explicit dismissal and scroll-safe layouts. Owner destructive dialog stays visually distinct.
- Onboarding and release announcement: real screenshots and release artwork retained; onboarding step content and progress dots animate only once when a step changes.
- Global update banner: regular glass treatment in glass design; compact live status and button; visibility remains above navigator. No background polling/behavior changes.
- Previous design: unchanged navigation and data logic; a motion preference and compact layout fixes preserve legibility at small widths.
- Accessibility: OS motion reduction overrides app preference; essential progress indicators and direct manipulation remain usable. High contrast uses opaque glass without blur. Pressable controls can activate from keyboard.
- Favorites remains a placeholder and is not exposed in the current tabs. No new animation purely for an empty state.

## Performance
No repeated decorative motion added. Reuse cached photo blur and the existing tab background. Do not add blur for every map marker, row, or scrolling item. New transitions are bounded 180–350 ms.
