# Nab's brand

You take a piece of the screen, and it is yours. The mark shows that: a screen with a notch, and the piece that came out of it.

The colours, type and icons are in [`Sources/Nab/Brand.swift`](../Sources/Nab/Brand.swift). Use them from there. Do not copy a value into another file. The app icon is the one exception, because its files cannot read Swift.

## Icons

| Icon | Where it lives | Use it for |
| --- | --- | --- |
| App icon | `Brand/Nab.icon` | Finder, permission lists and alerts. Open it in Icon Composer to edit it. `make app` compiles it. |
| Menu bar | `Brand.menuBarIcon` | The menu bar at rest. |
| Menu bar, copied | `Brand.menuBarCopied` | One second after a copy. The tick takes the place of the piece. |
| Mark in colour | `Brand.mark(side:)` | An empty state. Use one per window at most. |

The menu bar icons are templates, so macOS picks black or white. Never colour them.

Do not turn the mark or outline it. Apart from the app icon, do not put it inside another shape.

## Colours

| Name | Light | Dark | Use it for |
| --- | --- | --- | --- |
| `paper` | `#F4FBF7` | `#101A16` | The background of the setup window |
| `ink` | `#0A1F18` | `#ECFAF3` | Titles and text on paper, and the screen in the mark |
| `quietInk` | `#4F665D` | `#9DB5AB` | Second-level text on paper |
| `accent` | `#0B6B49` | `#6FDDAE` | The one main button, and a pressed key |
| `onAccent` | `#FFFFFF` | `#0A1F18` | Text on the accent |
| `shine` | `#62A512` | `#B8F34A` | The lifted piece in the mark. Never text or a button. Light windows need the deeper green, because the lime disappears on white. |
| `lime`, `mint` | `#B8F34A`, `#6FDDAE` | the same | The light of the capture overlay, from the top left to the bottom right. The screen behind it is always dimmed, so it has one pair of colours. |

The app icon has its own background, `#1C8A62` to `#0A5B3E`, and `#164A38` to `#0B251C` in dark mode. Its piece is always `#B8F34A`.

`BrandTests` checks that every text colour has a contrast of at least 4.5:1 on its background.

## Type

Nab uses the system font, SF Pro. Nothing ships inside the app.

| Name | Size and weight | Use it for |
| --- | --- | --- |
| `title` | 21 pt semibold | The title of a setup step |
| `heading` | 17 pt semibold | The title of an empty state |
| `body` | 13 pt regular | Text under a title |

## Where the brand shows

- **Setup window.** Paper, ink, accent and the type above. The practice card is a picture that people keep, so it uses the same colours.
- **Empty screenshots window.** The mark in colour, and the heading.
- **Menu bar, Finder and alerts.** The icons only.
- **Choosing what to capture.** A light in lime and mint surrounds the window under the pointer, the area that you drag, or the whole display when there is neither. It stays outside the target, except at the edge of the display, where there is no room. With Increase Contrast it is white.

## Where the brand stays out

- **The editor, the size label and the toolbar.** They stay neutral grey, white and black. Colour next to a picture changes how the picture looks, so the light turns white as soon as the editor opens.
- **The colours for marks.** Red, yellow, white and black are tools, not brand colours.
- **The grid of past screenshots, and settings.** They use system colours. Selection, focus and switches follow the accent colour that you chose in macOS.
- **Motion.** The toolbar and the menu bar icon change at once, and so does the light when the pointer moves. Only two things move. When a capture starts, the light closes in from the edge of the display in 280 ms, so that you notice it, and grows calmer on the way. When the editor opens, its colour fades in 160 ms. Neither makes you wait. With Reduce Motion, the light is in place from the start.

## Tone of voice

Nab talks like a calm colleague: short, exact, and out of your way.

Write and review every text in the app with the [better-microcopy](../.claude/skills/better-microcopy/SKILL.md) skill. Where the two disagree, this page wins.

- Say what happened or what to do. Use one or two short sentences.
- Name keys, buttons and settings exactly as they appear on screen.
- When something fails, say what is safe and what to do next.
- Leave out "please", "sorry", "oops", jokes and exclamation marks.
- Say "Nab", not "we".
- Say "screenshot", not "picture".
- Use sentence case. Menu items and buttons follow macOS and use title case.

| Moment | Title | Text |
| --- | --- | --- |
| Setup, permission | Turn on Nab in the list | If macOS offers to quit Nab, you can continue here either way. |
| Empty history | No screenshots | Press ⇧⌘X to take one. It shows up here once you copy it. |
| Failed copy | Could not copy the screenshot | Your marks are still there. Try again. |
