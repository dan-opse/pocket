# Pocket

Pocket is a small macOS app that turns the notch at the top of a MacBook screen into a live panel, a bit like the Dynamic Island on iPhone. It shows what is playing and what your AI coding agents are doing.

![Pocket in action: music controls, a list of coding agents, and answering Claude from the notch](assets/pocket-demo.gif)

It is a personal project, built to be used every day and to learn Swift and SwiftUI from.

## Features

- **Notch panel.** Sits around the camera notch and opens when you need it.
- **Now playing.** Cover art, title and artist, with play, pause, skip, seek, shuffle and repeat.
- **Volume.** A slider in the Music tab sets the Mac's output volume.
- **Waveform.** Bars that move with the music. The live version that follows the real audio is optional and off by default.
- **Agent status.** Shows whether your AI coding tools are working, finished or waiting for you. It knows about Claude, Codex, Gemini, Grok, Cursor and OpenCode. How much it can show depends on what each tool allows. Cursor cannot report that it needs approval, and Codex and Gemini cannot report failures.
- **Answer from the notch.** Click an agent to see what it is working on. With Claude's hook installed you can allow or deny a request, answer a question or type your own. Agents running in Orca show their tab names, and you can message them once they are done.
- **Go to agent.** Jumps to the agent's Orca tab, or to its app for agents running elsewhere.
- **Settings.** Choose what appears and on which display, open the notch or play a sound for alerts, and launch at login.

**Planned:** a file converter (drop a file on the notch and pick an output type). It is not built yet.

## Download

Get the latest `.dmg` from the [Releases page](https://github.com/dan-opse/pocket/releases), open it and drag Pocket to Applications. It needs macOS 26 or later, on Apple silicon or Intel. It has only been tried on macOS 27.2 with Apple silicon. Macs without a notch get a small black pill at the top of the screen instead.

**The first time you open it,** macOS says it can't check Pocket, because the app is not registered with Apple (that needs a paid developer account). To allow it:

1. Open Pocket once and close the warning.
2. Go to System Settings, Privacy & Security, and scroll down to Security.
3. Click **Open Anyway** next to Pocket, and confirm.

**To update,** quit Pocket from its menu bar icon, open the new `.dmg`, drag Pocket to Applications and choose Replace. Your settings and agent hooks stay. Pocket doesn't check for updates itself. macOS may ask you to click Open Anyway and to allow audio again.

**To remove it,** first press Remove for each agent in Pocket's settings, then quit Pocket and delete the app. You can also delete the `~/.pocket` folder.

## Build and run

You need macOS 26 or later and Xcode 27.

```bash
scripts/dev.sh
```

This builds Pocket, opens it, and rebuilds each time you save a file. Press Ctrl+C to stop. You can also open `Pocket.xcodeproj` in Xcode and press Run. To only check that it compiles, run `scripts/check.sh`. To make a `.dmg` for other people, run `scripts/release.sh`.

Pocket has no Dock icon. Look for the tray icon in the menu bar to open Settings or quit.

## Permissions and what Pocket changes

- **Audio recording.** macOS asks for this the first time the live waveform is on and music is playing. Pocket uses the sound of your music player to move the bars. Nothing is recorded or saved.
- **Agent hooks.** Pocket only changes another tool's setup when you press Install or Remove for that tool.
  - Install adds several hooks, one for each event Pocket follows, and puts a small script in `~/.pocket/bin`. Grok and OpenCode get a file of Pocket's own.
  - Before changing an existing settings file, Pocket backs it up. The file is saved with two-space indents.
  - Remove takes Pocket's hooks out. It does not restore the old layout, and it may drop an event list that was already empty. The script and backups stay.
  - While you use a hooked tool, `~/.pocket/sessions` holds its state, project folder path and tool name.
  - When Claude asks for permission or asks you a question, the full request (which can include a command or file contents) is kept in `~/.pocket/requests` until it is answered, then deleted. Pocket only answers when you click or press Return.
- **Chat previews.** While you look at a Claude agent, Pocket reads the end of its chat from `~/.claude`. It keeps no copy.
- **Launch at login.** Off unless you turn it on.

### The App Sandbox is off

Sandboxed apps are walled off from the rest of the Mac. Pocket needs to run a helper program to read what is playing, and to read and edit the settings files of your coding tools. The sandbox would block both, so it is turned off.

### Not for the Mac App Store

Pocket reads what is playing through MediaRemote, a private Apple framework. Apple does not allow private frameworks in the Mac App Store, and a future macOS update could break this part.

## How it works

```mermaid
flowchart LR
    Player[Music or video player] --> Adapter[mediaremote-adapter]
    Adapter --> NowPlaying[NowPlayingService]
    Player -- audio --> Levels[AudioLevels]
    Tools[AI coding tools] -- hooks --> Monitor[AgentMonitor]
    NowPlaying --> Notch[Notch panel]
    Levels --> Notch
    Monitor --> Notch
    Settings[AppSettings] --> Notch
```

- **Now playing.** Recent versions of macOS do not let ordinary apps read the current song. Pocket starts the system's own `/usr/bin/perl`, which loads mediaremote-adapter and sends the song details back.
- **Waveform.** `AudioLevels` measures how loud the player is in a few pitch bands.
- **Agents.** A hook is a small command a coding tool runs when something happens. Pocket's hook notes what the agent is doing, and `AgentMonitor` reads it. A tool without a hook can only show as open or closed.
- **Wiring.** `Services` creates these parts once and shares them with every view.

## Folder map

| Folder | What is in it |
| --- | --- |
| `Pocket/App` | App start, menu bar item, settings |
| `Pocket/Notch` | The panel around the notch |
| `Pocket/Media` | Now playing and audio levels |
| `Pocket/Agents` | Agent status and hook install |
| `Vendor` | Third-party code and licences |
| `scripts` | Build and development scripts |

## Credits

- Pocket is inspired by, and partly adapted from, [Isle](https://github.com/matthewhamilton3141/isle) by Matthew Hamilton (MIT). See `Vendor/isle-LICENSE.txt`.
- [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3-Clause). See `Vendor/mediaremote-adapter/mediaremote-adapter-LICENSE.txt`.
- Agent logos come from [Lobe Icons](https://github.com/lobehub/lobe-icons) (MIT). See `Vendor/lobe-icons-LICENSE.txt`. The logos are trademarks of their owners.
