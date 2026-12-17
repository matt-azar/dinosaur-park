# Contextual controls · item 109

Status: done

Codex@dellpc · December 17, 2026 · `39c53afa`

## Done

[Settings → Controls](../../engine/src/ui/management/menu.zig) follows the six pages in [the shipping menu](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/ui/menu.gd). The [action catalogue](../../engine/src/ui/bindings.zig) includes all 66 IDs from [Keys](https://github.com/matt-azar/dinosaur-park/blob/0ac406c5bd0d88c787d1358f7cb7009fa8d166b1/scripts/keys.gd), plus 14 standalone shortcuts for reports, construction, single stepping, animal selection and pack projects. Actions repeated on different pages share one assignment. For example, changing Forward applies while walking and while driving. Changing Climb leaves Jump and Pause alone.

## Measured

The catalogue covers 80 assignments. At 1280×720 and 640×480 each of the six pages allowed every row to be selected. The checks below used the same source on both desktop and browser.

## Choices made

Select an action's key and press its replacement. Esc cancels. Rebinding replaces the entire default list, including alternate keys. The Controls page flags a shared key only when the actions apply in the same context. It names a conflicting action and leaves both assignments intact. Reset restores one row. Reset all keys leaves other settings alone.

[Preferences](../../engine/src/ui/management/preferences.zig) saves changed actions by name in version 2 of `preferences.json`. The previous Zig format stored global substitutions. The loader expands each substitution into separate actions, which can then be changed independently. Ctrl, Alt and Shift each accept either side. In a browser, Ctrl is unavailable for descent because Ctrl+W closes a tab. Use C or another assigned key.

[The shared input loop](../../engine/view.zig) resolves key presses for the active mode, polls held actions separately and keeps mouse buttons, conversation numbers and Esc independent. The office games keep their own physical keys. The HUD, quick-load confirmation and Stray briefing use the active assignments. No simulation, park save or replay changes.

## Tests

- The preference and binding tests in `engine/view_test.zig` covered changed defaults, collisions, release of former keys, old preferences, a full remap and saving after reset. The isolated Stray briefing test used a custom darts key in both the stock and edited text.
- A temporary desktop harness clicked every entry on all six pages at 1280×720 and 640×480. It checked cancellation, a shared-key warning, individual and global reset, and disk reload. Pinball P and Solitaire H retained their own actions with competing park assignments.
- A private Xvfb session delivered real X11 events to SDL3. In the operations park, the pilot climbed 24.8 m on K, received a descent input on Z, armed and disarmed on P and fired with left click. The old Space and G shortcuts no longer climbed or armed. In the pig mission, K moved, Y toggled running and both P and left click triggered the pig’s defense action. In Summit Run, P opened and closed the pack, K selected the axe, 9 jumped and U released and recaptured the pointer.
- Chromium stored separate gun, free mouse and breath assignments in IndexedDB. After reloading, Summit Run prompted for K and showed “Holding your breath” when pressed. Alt left the pointer captured, holding Y released it and letting go restored capture.
- In a second Chromium profile, A Day in the Reeds showed “Walking” after Y and W, then “Defending” independently on O and left click. After a reload, the browser imported the desktop pilot checkpoint. K raised the helicopter from 0.3 m to 8.7 m above ground, P armed it, and P returned it to safe after holding the left button. WebGL reported zero errors on these captures.

## Left

No outstanding binding work. The wider platform checks are tracked in the [desktop](engine-desktop.md) and [browser](engine-browser.md) handoffs.
