# SCVoice 1.5

## Download

## Editions

This branch is the **Ashita v4** edition. Download the addon ZIP from [Releases](https://github.com/OpMoonRise2/SCVoice/releases), not the source code archive.

| Edition | Branch | Install into |
| --- | --- | --- |
| Ashita v4 | [`main`](https://github.com/OpMoonRise2/SCVoice/tree/main) | `<Ashita>\addons\scvoice\` |
| VanaCore (CatsEyeXI) | [`vanacore`](https://github.com/OpMoonRise2/SCVoice/tree/vanacore) | `<VanaCore>\addons\ashita\scvoice\` |
| Windower 4 | [`windower4`](https://github.com/OpMoonRise2/SCVoice/tree/windower4) | `<Windower>\addons\scvoice\` |

**Voices:** English recordings in `sounds\`, Japanese in `sounds\jp\`. Voice language follows Display names (Auto / English / Japanese); each callout can be set to Default, English or Japanese on its own. A missing Japanese clip plays in English. Every numbered take (`sc_<name>N.mp3`, `magic_burstN.mp3`, `sc_cosmic_elucidationN.mp3`) is used, at random, with no back-to-back repeats.

**[Download SCVoice-1.5-ashita-addon.zip from GitHub Releases](https://github.com/OpMoonRise2/SCVoice/releases/latest).** GitHub is the only download location for the addon. The release ZIP contains the addon code and documentation, and it extracts straight into your Ashita folder.

The voice recordings are optional and separate. The [SCVoice Sound Pack on Nexus Mods](https://www.nexusmods.com/finalfantasy11/mods/40) contains audio only, with no addon code. You may instead supply your own recordings using the filenames below. Missing recordings cannot play.

Skillchain and Magic Burst voice callouts for Ashita v4, with selectable frequency, scope filters, volume control and in-menu previews.

## New in 1.5

SCVoice 1.5 was tested in live gameplay on English and Japanese clients.

- **Japanese and English voices.** English recordings go in `sounds\`, Japanese in `sounds\jp\`. Voice language follows Display names (Auto / English / Japanese), and each callout can be set to Default, English or Japanese on its own (Callouts page).
- **Every recorded take is used.** Any number of `sc_<name>N.mp3`, `magic_burstN.mp3` and `sc_cosmic_elucidationN.mp3` files are picked at random, with no back-to-back repeats.
- A missing Japanese clip plays in English.
- **Skillchains find their own takes.** Extra numbered skillchain takes are picked up the same way Magic Burst and Cosmic Elucidation takes are. See Adding recordings.
- **Works in any install folder.** SCVoice looks for `sounds\` next to `scvoice.lua`, so it also runs from `addons\ashita\scvoice\`.
- **Text size.** Set the window text from 80% to 200% on the General page or with `/sc textsize`. It's saved per character.
- **Clearer playback errors.** If a clip can't be opened, SCVoice says so once in chat and doesn't duck ZoneMusic.

Audio isn't included in the release ZIP. Keep your existing `sounds` folder and settings when you update.

## New in 1.4

The redesigned navy-and-gold GUI matches BeastVoice, with a resizable window, wrapped help text, scrolling content and separate General, Voice Setup, Callouts and Audition pages. Each of the 16 skillchains, Magic Burst and Cosmic Elucidation has its own saved switch. All On/Off controls are included; disabling a callout stops its current SCVoice-owned recording. Switches apply to both automatic playback and audition. Missing new settings default to enabled.

## Screenshots

![General settings](docs/screenshots/general.png)
![Voice preset and callout scope](docs/screenshots/voice-setup.png)
![Individual callout switches](docs/screenshots/callouts.png)
![Audition recordings](docs/screenshots/audition.png)

## Features

- Two recorded variants for each of 16 configured skillchains, from Liquefaction and Scission through Light, Darkness, Radiance and Umbra.
- Three numbered Magic Burst variants, plus the legacy single-file fallback.
- A separate Cosmic Elucidation recording.
- Muted, Occasional, Balanced and Spammy presets.
- Everyone, Party/Alliance and Self Only callout scopes.
- Per-caster Magic Burst cooldowns and saved character settings.
- Optional ZoneMusic ducking through the shared voice signal file. ZoneMusic is not required for the callouts themselves.

## Installation

Requires Ashita v4 on Windows. The addon uses Ashita's bundled common, chat, FFI, ImGui and settings modules, plus the Windows MCI audio player.

1. Download `SCVoice-1.5-ashita-addon.zip` from [GitHub Releases](https://github.com/OpMoonRise2/SCVoice/releases/latest) and extract it into your Ashita folder. It creates `addons/scvoice/`.
2. Optional: extract the SCVoice Sound Pack from Nexus Mods into your Ashita folder. It adds the 37 MP3 recordings under `addons/scvoice/sounds/`. You can supply your own recordings there instead.
3. Run `/addon load scvoice`. Open the settings window with `/sc` or `/scvoice`.
4. Choose your volume, preset and callout scope, then click **Save Settings**.

For an update, preserve your existing addon folder outside the install and retain personal settings under Ashita's configuration directory. Reload with `/addon reload scvoice`. To uninstall, unload the addon and remove its folder; original native audio files are not replaced.

## Adding recordings

Skillchain files use `sc_<lowercase_name><number>.mp3`, such as `sc_light1.mp3` and `sc_light2.mp3`. SCVoice finds numbered takes on its own. To add one, drop the next number into the folder (for example `sc_light3.mp3`). You don't need to change any code. The `count` in `SC_DATA` is only used when no numbered files are found.

Magic Burst files use `magic_burst1.mp3`, `magic_burst2.mp3`, and so on. Cosmic Elucidation files use `sc_cosmic_elucidation1.mp3`, `sc_cosmic_elucidation2.mp3`, and so on. With no numbered files, the addon plays `magic_burst.mp3` or `sc_cosmic_elucidation.mp3`.

For every callout, numbers must run in order starting at 1. The search stops at the first missing number, so with only `sc_light1.mp3` and `sc_light3.mp3`, take 3 never plays. Japanese takes go in `sounds\jp\` with the same names. If `sounds\jp\` has no numbered takes for a callout, SCVoice counts the English ones instead.

Use MP3 files. The duration estimate assumes constant bitrate; the supplied recordings are checked separately in the prepared asset package. Source-only users must supply the corresponding voice assets before callouts can be heard.

## Playback behavior

The current parser reads the configured skillchain property from closing weapon-skill action packets. Magic Burst and Cosmic Elucidation follow separate message paths. It does not provide a general parser for every possible spell-created chain or multi-target action.

A new skillchain replaces the previous skillchain callout. Magic Burst and Cosmic Elucidation use separate sound slots. Numbered takes are picked at random, with no back-to-back repeats. Test buttons bypass the preset rate gate, but still require the addon to be enabled.

## How it works

SCVoice only plays recordings for results the game already reports. It does not change anything the server sees, and it does not play the game for you.

- **Packets.** It reads incoming `0x028` (action) packets. A closing weapon skill's skillchain property selects the skillchain callout. Message 252 (Magic Burst) and message 302 (Cosmic Elucidation) select those callouts. These are the same results the chat log prints. The scope filter (Everyone, Party/Alliance, Self Only) uses your party list from Ashita's memory manager. It sends no packets, injects none, and never blocks or modifies one.
- **Timing.** A callout plays after the skillchain or burst has already happened. It never predicts or times a skillchain or burst window.
- **Audio and files.** Playback uses the Windows MCI player (`winmm.dll`). It writes its settings. For optional ZoneMusic ducking, `voice_duck.lua` writes `voice_duck_signal.txt` and `voice_duck_v2_scvoice_<process id>.txt` in Ashita's `addons` folder. It reads recordings from `sounds/` and `sounds/jp/`.
- **Commands.** `/sc` and `/scvoice` toggle the GUI. `/sc textsize <80-200 | + | - | reset>` sets the window text size. `/sc names <auto | english | japanese>` sets Display names. The handler blocks only the addon's own slash commands.

It queues no game commands, creates no macros and automates nothing.

## Source and authorship

Original author: **MoonRise (Eldorin)**. Author credit is retained. This preparation does not assign a new license or change the runtime version.

See `MAINTENANCE.md` for source responsibilities and verification requirements. Personal configuration, runtime signals, backups and local recording paths are excluded from this repository.

## License

The addon code is under the MIT License. See LICENSE. The license does not cover voice recordings, DAT files or game audio. This replaces earlier notes in this repository that said no license was granted for the code.
