# Changelog

## 1.5-vanacore — 2026-12-10

Separate edition for VanaCore and Japanese clients, on the `vanacore` branch. The standard release on `main` is unchanged.

Reported by Shomachan (CatsEyeXI, Japanese client): SCVoice "doesn't work properly."

- SCVoice now finds its recordings wherever the addon is installed. It used to look only in `<Ashita>\addons\scvoice\sounds\`. VanaCore keeps addons in `addons\ashita\scvoice\`, so no recording was found and nothing played. The sounds folder now comes from the addon's own path, with the old location as a fallback.
- A recording that Windows MCI cannot open no longer ducks ZoneMusic. Before, the duck signal was sent even when nothing played. The failure is now shown once in chat, with the file and the MCI error code.
- Text size setting. General page: **Text size** with − and + (80% to 200%), or `/sc textsize 140`, `/sc textsize +`, `/sc textsize -`, `/sc textsize reset`. The whole window scales with it. Saved for each character.
- Unchanged: skillchains, Magic Burst and Cosmic Elucidation are read from packet IDs, so they work the same on Japanese and English clients. Commands, settings and the duck signal file are unchanged. Old settings load as before.
- Release ZIPs are built by GitHub Actions and contain code and docs only. Recordings stay in the Nexus sound pack.

## 1.4 — 2026-10-18

- Resizable GUI with General, Voice Setup, Callouts and Audition pages.
- Saved switches for the 16 skillchains, Magic Burst and Cosmic Elucidation.

## 1.3

- Magic Burst variants: `magic_burst1.mp3`, `magic_burst2.mp3`, ... picked at random.

## 1.2

- Recordings ship as MP3. Clip length for ducking is read from WAV headers or estimated from MP3 frame headers.

## 1.1

- Magic Burst (message 252) and Cosmic Elucidation (message 302) follow the voice preset.
- Callout scope: Everyone, Party/Alliance or Self only.
- Per-caster Magic Burst cooldown.
- ZoneMusic duck length follows the clip that plays.
