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
- Onboarding and release announcement: real interactive practice controls and release artwork retained; onboarding step content and progress dots animate only once when a step changes.
- Global update banner: regular glass treatment in glass design; compact live status and button; visibility remains above navigator. No background polling/behavior changes.
- Previous design: unchanged navigation and data logic; a motion preference and compact layout fixes preserve legibility at small widths.
- Accessibility: OS motion reduction overrides app preference; essential progress indicators and direct manipulation remain usable. High contrast uses opaque glass without blur. Pressable controls can activate from keyboard.
- Favorites remains a placeholder and is not exposed in the current tabs. No new animation purely for an empty state.

## Performance
No repeated decorative motion added. Reuse cached photo blur and the existing tab background. Do not add blur for every map marker, row, or scrolling item. New transitions are bounded 180–350 ms.


## Required checklist for every new or modified UI element

Validate the actual entry point in both Glass and Classic, not just a standalone design mockup. For each affected element, tick these off in the PR or explain why a check is inapplicable:

- **Sheets and dialogs:** close using the visible control, downward drag from an obvious grab target, short/cancelled drag returns to its place, and no unexpected dismissal from ordinary scrolling. Test the dismissal threshold, fling and remembered state. Keep navigation controls reachable on compact screens.
- **Gestures and direct manipulation:** left/right swipe on paged content; confirm both directions and first/last boundaries; test cancellation and interactive child controls (taps, scrolling and map gestures). A swipe must not silently finish the final page. Drag feedback follows the pointer when motion is enabled.
- **Keyboard and focus:** tab order, enter/space activation, escape/back dismissal, and keyboard arrows for paged content; background is not focusable or touchable while modal. Keep screen-reader labels, headings and live status updates meaningful.
- **Visual system:** reuse existing GlassSurface, palette and control styles; Classic must remain readable and consistent. Check light/dark appearance, high contrast, minimum tint, readable text, and contrast over photos and map tiles.
- **Responsive layout:** safe-area insets, short phones (including 320×480), tablets and large text; no overflow, clipping or unreachable actions. Decorative artwork is bounded, lazily loaded, and may fail without breaking the content.
- **Motion:** honor both app motion setting and OS Reduce Motion. No decorative motion or idle animation when disabled; direct input and essential progress remain usable. Check gesture cancellation with both settings.
- **Overlay stacking:** verify the global update notification, onboarding, release sheet, dialogs, and pushed routes together; no invisible touch/focus obstruction, accidental route change, or lost state.
- **Regression tests:** add coverage for the changed interactions (ordinary, edge-case and cancelled gestures; narrow layout; keyboard; reduced motion), maintain existing tests in both designs, and run the full suite before merging.
