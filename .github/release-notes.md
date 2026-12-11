**VanaCore / Japanese client edition.** This is a separate build. It does not replace the standard SCVoice release, which stays the latest release.

Thanks to **Shomachan** for reporting that SCVoice didn't work on CatsEyeXI with a Japanese client.

- **VanaCore:** SCVoice now finds its recordings in any install folder, including VanaCore's `addons\ashita\scvoice\`. Before, it only looked in the standard Ashita folder, so nothing played.
- **ZoneMusic ducking:** if a recording can't be opened, ZoneMusic is no longer ducked for nothing. SCVoice tells you once in chat which file failed.
- **Text size:** new setting on the General page (80% to 200%), saved per character. Also `/sc textsize 140`, `/sc textsize +`, `/sc textsize -`, `/sc textsize reset`.
- **Japanese clients:** callouts come from packet IDs, not chat text, so they work the same in Japanese and English.

Your settings, commands and recordings carry over. No changes to the sound pack.

**Standard Ashita:** extract `SCVoice-1.5-vanacore-addon.zip` into your Ashita folder. It creates `addons/scvoice/`.
**VanaCore:** copy the `addons/scvoice/` folder from the ZIP to `<VanaCore>\addons\ashita\scvoice\`.

Recordings: [SCVoice Sound Pack on Nexus Mods](https://www.nexusmods.com/finalfantasy11/mods/40) (audio only). Put the MP3s in the `sounds\` folder inside the addon folder.

The "Source code" archives are GitHub's automatic snapshots. Use `SCVoice-1.5-vanacore-addon.zip` to install.
