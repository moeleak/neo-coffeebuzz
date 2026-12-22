# Neo Coffee Buzz

Keeps your Mac awake, for as long as you want. A remake in Swift of
[Coffee Buzz](https://coffeebuzz.aaronpantling.com) 2.0 by Aaron Pantling, which is no longer sold.
This is an independent project, not affiliated with the original; its code and artwork are new.

Requires macOS 15 or later, on Apple silicon or Intel.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/window-dark.png"><img src="Docs/window-light.png" width="462" alt="The main window in Buzz Mode, with a timer that switches to Off"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/mini-dark.png"><img src="Docs/mini-light.png" width="272" alt="The Mini Window in Doze Mode, with a timer"></picture>
</p>

## Install

Download `NeoCoffeeBuzz.zip` from the [latest release](https://github.com/moeleak/neo-coffeebuzz/releases/latest),
unzip it, and move the app to Applications. It is not notarized, so allow it once with:

```sh
xattr -d com.apple.quarantine "/Applications/Neo Coffee Buzz.app"
```

## Features

- **Buzz Mode** keeps the Mac and its display awake, **Doze Mode** lets only the display sleep, and **Off** does neither.
- Control it from the menu bar, a window, or both, and from the Dock icon. The green button turns the window into a floating Mini Window.
- A timer switches mode after a preset or custom time. It can be paused, shown in the menu bar, and the last three are remembered.
- Rules switch mode, at once or after a delay: at startup, when the power adapter is connected or disconnected, when the battery is low, or when another app opens, quits, or comes to or leaves the front.
- Safety Auto-Shutoff moves from Buzz Mode to Doze Mode after 3 hours, or a time you choose, to reduce the risk of burn-in.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/menu-dark.png"><img src="Docs/menu-light.png" width="380" alt="The menu bar item with its countdown, and the open menu with the timer presets"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/rules-dark.png"><img src="Docs/rules-light.png" width="420" alt="Rules in Settings, for startup and for connecting and disconnecting the power adapter"></picture>
</p>

Like the original, it cannot prevent sleep that you ask for with the Sleep command or by closing the lid.

## Choices of this remake

Where the original's behavior is not documented:

- The mode at launch is Off, unless a startup rule says otherwise.
- Right-clicking the menu bar item goes from Off to Doze Mode to Buzz Mode. On macOS 27 the system runs the menu and this is not available.
- The plain mode names are “Keep Display Awake” and “Keep Mac Awake”.
- Settings of the original app are not imported.

## Building

Open `NeoCoffeeBuzz.xcodeproj` in Xcode 27 and run it.
