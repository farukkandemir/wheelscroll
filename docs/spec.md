# Wheel-press autoscroll for macOS: spec

Status: built as WheelScroll 1.0. This is the research and plan it started from, dated 28 Dec 2026.

## Goal

Pressing the wheel on macOS feels like Chrome on Windows, in every app that scrolls.
Normal middle click keeps working.

Chrome is the reference for the feel, not the limit of where it works. On Windows, autoscroll was
also in Internet Explorer, Firefox and other programs, and Windows offers apps a shared helper for it
(`DoReaderMode` in Comctl32.dll). Each app had to opt in, so speed and coverage varied.
We use Chrome's numbers because its source is public and exact.

## Behaviour

| Situation | Result | Source |
|---|---|---|
| Press on plain content, release without moving | Autoscroll stays on | Chrome |
| Press, move past the dead zone, release | Scrolls while held, stops on release | Chrome |
| Any mouse click while autoscroll is on | Stops; the click does not reach the page | Chrome |
| Press and release on a link, button or tab | Normal middle click | Chrome for links; buttons and tabs are our addition |
| Press on a link, then drag | Hold-mode autoscroll | LinearMouse; Chrome does not do this |
| Esc, app switch, sleep, or lost event tap | Stops | Our choice |
| Pointer leaves the window | Keeps scrolling the original window | LinearMouse 0.13 |
| Nothing scrollable under the pointer | Normal middle click | Chrome |

## Speed

Per axis, `d` = pointer distance from the press point:

    d <= 15 : 0
    d >  15 : 0.04 * d^2.2   pixels per second

This comes from two places in Chromium: `0.000008 * d^2.2` in `autoscroll_controller.cc`,
multiplied by 5000 in `fixed_velocity_curve.cc`.

| Distance | Chrome px/s | Firefox px/s |
|---|---|---|
| 20 | 29 | 58 |
| 30 | 71 | 148 |
| 50 | 219 | 375 |
| 100 | 1,005 | 1,153 |
| 200 | 4,617 | 3,352 |
| 300 | 11,265 | 6,200 |

Chrome is gentler near the press point and faster far away. Use Chrome's curve,
with one speed multiplier (default 1.0).

## Precision rules

1. Tick with the display (120 Hz here), not a fixed 60 Hz timer.
2. Distance per tick = speed * real elapsed time, capped at 100 ms so a stall cannot cause a jump.
3. Carry the sub-pixel remainder to the next tick, or slow scrolling stutters.
4. Always measure from the original press point. Scrollapp moves it, which causes its abrupt-stop bug (#21).
5. Autoscroll direction ignores the natural-scrolling setting: pointer down always moves down the page.

## Design

1. **Event tap**: watches middle press, drag, release, other clicks and Esc. Does almost no work, so it never delays input.
2. **State machine**: idle, pending, held, toggled. Pure logic, fully unit tested.
3. **Hit test**: asks Accessibility what is under the pointer, off the tap thread with a time limit. No answer means normal middle click.
4. **Scroller**: display-synced; posts pixel scroll events to the original window.
5. **Marker**: small click-through overlay at the press point.
6. **Menu bar item**: on/off, speed, ignored apps, open at login.

Needs Accessibility permission. Signed with a stable identity so that permission survives rebuilds.

## Known hard parts

- **What is under the pointer.** Elements clickable only through JavaScript can look like plain content.
  LinearMouse had this on YouTube thumbnails (#1193) and Safari favourites icons (#1498).
- **Vorssaint.** Its linear scrolling treats phaseless pixel events as a wheel and would round them to lines.
  It skips events that never passed the HID stage, so we post at session level or straight to the target app.
  Read from its 3.4.7 source; must be confirmed live.
- **Frozen-looking cursor in hold mode** (LinearMouse #1367, open). One reporter ties it to screen recording.
  LinearMouse drops the drag events while scrolling; test whether that is the cause.
- **Staying on the original window** when the pointer leaves. LinearMouse uses a private macOS call; try public ones first.

## Prototype must prove first

1. Chrome and Safari accept our events smoothly at low and high speed.
2. Vorssaint leaves them alone.
3. The cursor moves normally in hold mode.
4. Link versus plain content is right in Chrome, Safari and one Electron app.

If 1 to 3 fail with no workaround, use LinearMouse instead of building.

## Acceptance

- Measured speed within 5% of the formula at 20, 50, 100 and 200 px.
- No dropped or doubled middle clicks in 50 link and tab clicks.
- Every stop route works, and autoscroll never gets stuck on.
- No timer runs while idle.

## Not in version 1

Wheel-notch changes (Vorssaint does that), gestures, other buttons, trackpad, auto-update.

## Licences

LinearMouse is MIT: code can be reused with its notice. Scrollapp and Vorssaint are GPL-3.0:
learn from them, copy nothing unless ours is GPL too.
