# Maintenance state

## Responsibilities

`scvoice.lua` owns settings normalization, packet handling, preset and scope gates, MCI channels and the GUI. Audio is distributed through the accompanying Nexus Mods package; character preferences and runtime signals remain local to the install.

## Version 1.4 — 2026-10-18

The public copy removes personal recording paths and internal agent wording while preserving MoonRise (Eldorin)'s author credit. This update adds a BeastVoice-style resizable GUI and saved switches for all 16 configured skillchains, Magic Burst and Cosmic Elucidation. Turning off a callout stops only affected SCVoice channels. Defaults preserve playback for older configurations.

The 37 MP3 files are unchanged from installed 1.3 and remain compatible. Packet offsets, category restrictions, scope rules, preset probabilities, per-caster burst cooldowns and the separate Cosmic scope exception are preserved. No license is assigned by this preparation.

## Version 1.5-vanacore — 2026-12-10

This edition lives on the `vanacore` branch and is released with `-vanacore` tags, never as the latest release. `main` keeps the approved standard build.

Sounds are found through `addon.path`, so any install folder works (VanaCore uses `addons\ashita\scvoice\`). The standard `<install>\addons\scvoice\sounds\` stays as a fallback. The duck signal path is unchanged and matches what ZoneMusic reads. The duck is sent only after MCI opened and started a clip. New `ui_scale` setting (80 to 200, default 100) with `/sc textsize`; every pixel size in the window goes through `px()`. GitHub Actions checks Lua 5.1 syntax on pull requests and attaches the code-only ZIP when a release is published.

## Verification

Source syntax and mocked tests cover all 18 switches, legacy defaults, saved OFF values, selective channel stopping, auditions, GUI settings/navigation/style balance, packet category and scope gates, per-caster Magic Burst cooldowns and Cosmic Elucidation. All 37 MP3s fully decoded during asset preparation. Real GUI rendering, live packet matching and ZoneMusic ducking require a client check; mocked tests alone do not establish engine compatibility.
