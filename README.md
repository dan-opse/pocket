# Pocket

Pocket is a small macOS app that turns the notch at the top of a MacBook screen into a live panel, a bit like the Dynamic Island on iPhone. It shows what is playing and what your AI coding agents are doing.

![Pocket in action: the Liquid Glass notch with music controls, a list of coding agents, and messaging and answering Claude](assets/pocket-demo.gif)

It is a personal project, built to be used every day and to learn Swift and SwiftUI from.

## Features

- **Notch panel.** Sits around the camera notch and opens when you need it. It is black while closed and Liquid Glass while open. Glass is the only theme for now. If you turn on Reduce Transparency or Increase Contrast in macOS, it stays black.
- **Now playing.** Cover art, title and artist, with play, pause, skip, seek, shuffle and repeat.
- **Volume.** A slider in the Music tab sets the Mac's output volume.
- **Waveform.** Bars that move with the music. The live version that follows the real audio is optional and off by default.
- **Agent status.** Shows whether your AI coding tools are working, finished or waiting for you. It knows about Claude, Codex, Gemini, Grok, Cursor and OpenCode. How much it can show depends on what each tool allows. Cursor cannot report that it needs approval, and Codex and Gemini cannot report failures.
- **Answer from the notch.** Click an agent to see what it is working on. With Claude's hook installed, and Pocket open with Agents switched on when Claude asks, you can allow or deny a request, answer a question or type your own. This works for Claude in a terminal, in Orca's chat, in the VS Code extension (tried in Cursor) and in the Claude desktop app, which has not been tried with a real question yet. You can also message agents in Orca, and Claude in Apple's Terminal, once they are done. In Terminal, Pocket won't send if there is any text in Claude's prompt, including Claude's own suggestions, because it can't tell them from something you typed. Agents in Orca show their tab names.
- **Go to agent.** Jumps to the agent's tab in Orca or Apple's Terminal. For the Claude extension in VS Code or Cursor, it shows the window with that project. For anything else, it opens the app. macOS asks once if Pocket may control Terminal.
- **Updates.** Check for a new version in Settings. Pocket downloads it, replaces itself and reopens.
- **Settings.** Choose what appears and on which display, pick a theme for the notch, open the notch or play a sound for alerts, and launch at login.

**Planned:** going to the exact tab in more terminals, such as Warp, iTerm and Ghostty, and a file converter (drop a file on the notch and pick an output type). None of this is built yet.

## Download

Get the latest `.dmg` from the [Releases page](https://github.com/dan-opse/pocket/releases), open it and drag Pocket to Applications. It needs macOS 26 or later, on Apple silicon or Intel. It has only been tried on macOS 27.2 with Apple silicon. Macs without a notch get a small black pill at the top of the screen instead.

**The first time you open it,** macOS says it can't check Pocket, because the app is not registered with Apple (that needs a paid developer account). To allow it:

1. Open Pocket once and close the warning.
2. Go to System Settings, Privacy & Security, and scroll down to Security.
3. Click **Open Anyway** next to Pocket, and confirm.

**To update,** open Settings from the menu bar icon and click **Check for Updates** under General. If there is a newer version, click Install Update, then Install and Relaunch. Your settings and agent hooks stay, and macOS does not ask for Open Anyway again.

Keep Pocket in your Applications folder, as it can only replace itself in a place that can be written to. If Settings says it is running from the disk image or a temporary copy, quit it, drag it to Applications in Finder and open it from there.

Versions 0.1.2 and older can't update themselves. Install 0.2.0 or later by hand once: quit Pocket, open the new `.dmg`, drag Pocket to Applications and choose Replace.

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
- **Controlling Terminal.** macOS asks for this the first time you go to an agent in Apple's Terminal or send it a message. Pocket uses it to show the right tab, check that Claude's prompt is empty and type your message. It reads the tab's text only when you send.
- **Agent hooks.** Pocket only changes another tool's settings when you press Install or Remove for that tool.
  - After an update, Pocket replaces its own script and OpenCode plugin with the new version, if you installed them and have not edited them.
  - Install adds several hooks, one for each event Pocket follows, and puts a small script in `~/.pocket/bin`. Grok and OpenCode get a file of Pocket's own.
  - When Pocket changes an existing settings file, it keeps the old one beside it as a backup. The file is saved with two-space indents.
  - Remove takes Pocket's hooks out. It does not restore the old layout, and it may drop an event list that was already empty. The script and backups stay.
  - While you use a hooked tool, `~/.pocket/sessions` holds its state, project folder path and tool name.
  - When Claude asks for permission or asks you a question, the full request (which can include a command or file contents) is kept in `~/.pocket/requests` until it is answered, then deleted. Pocket only answers when you click or press Return.
- **Chat previews.** While you look at a Claude agent, Pocket reads the end of its chat from `~/.claude`. It keeps no copy.
- **Launch at login.** Off unless you turn it on.

### What Pocket contacts online

Pocket only goes online for updates, and only to GitHub:

- **When you click Check for Updates,** it reads the list of versions from this repo's latest release.
- **When you click Install Update,** it downloads the new version from the same place.
- **When "Automatically check for updates" is on,** it reads that list about once a day. This is off unless you turn it on.

It sends no information about you or your Mac beyond what any download shows, such as your IP address and Pocket's version. Each update is signed, and Pocket refuses one that was not signed with the right key.

### The App Sandbox is off

Sandboxed apps are walled off from the rest of the Mac. Pocket needs to run a helper program to read what is playing, and to read and edit the settings files of your coding tools. The sandbox would block both, so it is turned off.

### Not for the Mac App Store

Pocket reads what is playing through MediaRemote, a private Apple framework. Apple does not allow private frameworks in the Mac App Store, and a future macOS update could break this part.

## Releasing

Updates use [Sparkle](https://sparkle-project.org). The feed is a file called `appcast.xml`, attached to each GitHub release next to the `.dmg`. Pocket reads it from the latest release.

1. Raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in the project.
2. Run `scripts/release.sh notes.md`. The notes file is optional and shows in the update window. macOS asks for access to the signing key.
3. Create a GitHub release tagged `v<version>` with **both** `Pocket-<version>.dmg` and `appcast.xml` from `build/release`. Without `appcast.xml`, checking for updates fails for everyone.

The private signing key is in the login keychain of the Mac that makes releases, as "Private key for signing Sparkle updates", account `pocket`. It is never in this repo. If it is lost, installed copies can't accept new updates and people must install by hand again.

The app itself is signed with a self-made certificate, "Pocket Release Signing", in the same keychain. It keeps the audio permission working across updates. If it is lost, updates still work, but macOS asks for audio once more after the change.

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
- **Reaching an agent.** `AgentPlace` works out which tab an agent is in, then Orca's command line tool or Terminal's own scripting shows the tab or types into it.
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
- Updates use [Sparkle](https://github.com/sparkle-project/Sparkle) (MIT, with parts under other licences). See `Vendor/Sparkle-LICENSE.txt`.
- Agent logos come from [Lobe Icons](https://github.com/lobehub/lobe-icons) (MIT). See `Vendor/lobe-icons-LICENSE.txt`. The logos are trademarks of their owners.
