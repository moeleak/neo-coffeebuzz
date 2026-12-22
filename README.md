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
- [Rules](#rules) switch mode by themselves, for example to Buzz Mode while Keynote runs, or while a network is connected and the battery is at least 20%.
- Safety Auto-Shutoff moves from Buzz Mode to Doze Mode after 3 hours, or a time you choose, to reduce the risk of burn-in.

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/menu-dark.png"><img src="Docs/menu-light.png" width="380" alt="The menu bar item with its countdown, and the open menu with the timer presets"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="Docs/rules-dark.png"><img src="Docs/rules-light.png" width="420" alt="Rules in Settings, for the network and battery, an app, and the power adapter"></picture>
</p>

Like the original, it cannot prevent sleep that you ask for with the Sleep command or by closing the lid.

## Rules

A rule runs at the moment when all of its conditions come to hold, which includes the opening of the app:

| Condition | |
|---|---|
| Power | is the power adapter, or the battery |
| Battery | is at least, or below, a percentage |
| Network | is connected, not connected, Wi-Fi, or wired |
| App | is running, not running, in front, or not in front |
| External display | is connected, or not connected |

- It switches mode at once or after a delay. A delay is cancelled if the conditions stop holding. Several can run side by side, and the one that ends first is shown. Starting a timer yourself replaces them. A delay that runs out while the Mac sleeps ends 10 seconds after it wakes up, if the conditions still hold.
- Once they no longer hold, it does nothing, restores the previous mode, or switches to one you choose. If you have changed the mode yourself in the meantime, it leaves that alone. It never goes back to Buzz Mode after a Safety Auto-Shutoff.
- Where several rules start to apply at once, the first in the list wins. After that, the latest to start does. Drag them to change the order.
- A rule with no conditions runs only when the app opens.
- A change of network or external display counts after 5 seconds, so that waking up or changing networks does not set off rules. An external display that has gone to sleep still counts as connected. A network that is connected may still have no internet access.

## Choices of this remake

Where the original's behavior is not documented:

- The mode at launch is Off, unless a rule says otherwise.
- Rules are built from conditions, where the original has one event for each.
- Right-clicking the menu bar item goes from Off to Doze Mode to Buzz Mode. On macOS 27 the system runs the menu and this is not available.
- The plain mode names are “Keep Display Awake” and “Keep Mac Awake”.
- Settings of the original app are not imported.

## Building

Open `NeoCoffeeBuzz.xcodeproj` in Xcode 27 and run it.
