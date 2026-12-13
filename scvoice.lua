--[[
* SCVoice 1.5  (any install folder, text size, 2026-12-10)
* Skillchain and Magic Burst voice callouts for Ashita v4.
* Public source snapshot; recordings are distributed separately.
*   1.1 changes:
*     - MB (msg 252) and Cosmic (msg 302) now honour the Voice Preset gate.
*     - New Callout Scope option: Everyone / Party+Alliance / Self only.
*     - MB cooldown is per caster (os.time) instead of one global timer.
*     - ZoneMusic duck length is derived from the measured length of the clip
*       actually played (falls back to the per-chain value).
*     - Persisted settings are clamped on load; RNG is seeded at startup.
*   1.2 changes:
*     - Sounds are shipped as MP3 (stereo 128 kbps CBR) instead of WAV to
*       reduce the size of the separately distributed voice pack. Original
*       recording masters are not required to install or run the addon.
*     - The addon now references .mp3 filenames; clip lengths for ducking are
*       read from RIFF/WAV headers or estimated from MP3 frame headers.
*   1.3 changes:
*     - Magic Burst callouts now support random variants: drop magic_burst1.mp3,
*       magic_burst2.mp3, ... into sounds\ and one is auto-detected and picked
*       at random per burst (falls back to magic_burst.mp3 if none exist).
*   1.4 changes:
*     - Resizable BeastVoice-style GUI with separate setup, callouts and audition pages.
*     - Saved switches for 16 skillchains, Magic Burst and Cosmic Elucidation.
*   1.5 changes:
*     - Sounds are found through addon.path, so the addon works in any folder,
*       including addons\ashita\scvoice\.
*     - A clip that MCI cannot open no longer ducks ZoneMusic, and the failure
*       is reported once in chat.
*     - Text size setting (80-200%, saved per character) and /sc textsize.
* Original author (1.0): MoonRise (Eldorin). All original functionality and
* the 1.0 author credit below are retained.
--]]
addon.name      = 'SCVoice';
addon.author    = 'MoonRise (Eldorin)';
addon.version   = '1.5';
addon.desc      = 'Skillchain Voice Callouts /sc or /scvoice for gui';
addon.link      = '';

require('common');
local chat = require('chat');
local ffi = require('ffi');
local imgui = require('imgui');
local settings = require('settings');

local sc_callout_names = {
    'Liquefaction', 'Impaction', 'Detonation', 'Scission', 'Reverberation',
    'Transfixion', 'Induration', 'Compression', 'Fusion', 'Fragmentation',
    'Gravitation', 'Distortion', 'Light', 'Darkness', 'Radiance', 'Umbra',
    'Magic Burst', 'Cosmic Elucidation',
};

local function normalize_callouts(values)
    if type(values) ~= 'table' then values = {}; end
    for _, name in ipairs(sc_callout_names) do
        if type(values[name]) ~= 'boolean' then values[name] = true; end
    end
    return values;
end

-- Per-callout voice language. 'default' follows Display names (Auto / English /
-- Japanese); 'english' or 'japanese' pins that callout to one recording set.
local VOICE_CHOICES = { 'default', 'english', 'japanese' };
local VOICE_TITLES = { 'Default', 'English', 'Japanese' };
local function normalize_voices(values)
    if type(values) ~= 'table' then values = {}; end
    for _, name in ipairs(sc_callout_names) do
        local v = values[name];
        if v ~= 'default' and v ~= 'english' and v ~= 'japanese' then values[name] = 'default'; end
    end
    return values;
end

local default_settings = T{
    display_names = 'auto',
    enabled = true,
    volume = 500,
    -- Voice Preset: 0=Muted, 1=Occasional(0.1x), 2=Balanced(0.5x), 3=Spammy(1.0x)
    voice_preset = 3,
    -- Callout Scope: 0=Everyone (any nearby actor, legacy), 1=Party/Alliance, 2=Self only
    scope = 0,
    callouts = normalize_callouts({}),
    voices = normalize_voices({}),
    -- Window text size in percent. General page or /sc textsize.
    ui_scale = 100,
};

local UI_SCALE_MIN, UI_SCALE_MAX, UI_SCALE_STEP = 80, 200, 10;

-- Clamp/coerce a persisted value to sane bounds (guards against hand-edited JSON).
local function clamp_num(v, lo, hi, fallback)
    if type(v) ~= 'number' or v ~= v then return fallback; end -- reject non-numbers and NaN
    if v < lo then return lo; end
    if v > hi then return hi; end
    return v;
end

-- Validate and clamp the loaded settings in place. Returns the same table so
-- the settings module keeps tracking the object it handed us.
local function normalize_settings(s)
    if type(s.enabled) == 'boolean' then
        s.enabled = s.enabled;
    else
        s.enabled = default_settings.enabled; -- missing / non-boolean -> default (on)
    end
    s.volume       = math.floor(clamp_num(s.volume, 0, 1000, default_settings.volume));
    s.voice_preset = math.floor(clamp_num(s.voice_preset, 0, 3, default_settings.voice_preset));
    s.scope        = math.floor(clamp_num(s.scope, 0, 2, default_settings.scope));
    s.callouts = normalize_callouts(s.callouts);
    s.voices = normalize_voices(s.voices);
    s.ui_scale     = math.floor(clamp_num(s.ui_scale, UI_SCALE_MIN, UI_SCALE_MAX, default_settings.ui_scale));
    return s;
end

-- math.random() is deterministic unless seeded; seed once so variant/preset
-- choices don't repeat identically after every addon load.
math.randomseed(os.time());
math.random();

local sc_settings = settings.load(default_settings);
normalize_settings(sc_settings);

local sc_config = {
    is_open      = { false },
    callouts     = {},
    enabled      = { sc_settings.enabled },
    volume       = { math.floor(sc_settings.volume / 10) },
    voice_preset = { sc_settings.voice_preset },
    scope        = { sc_settings.scope },
};

for _, name in ipairs(sc_callout_names) do sc_config.callouts[name] = { sc_settings.callouts[name] }; end

local StopDisabledCallouts;
local function IsCalloutEnabled(name)
    local toggle = name and sc_config.callouts[name];
    return not toggle or toggle[1] ~= false;
end

settings.register('settings', 'scvoice_settings_update', function(new_settings)
    if type(new_settings) ~= 'table' then return; end
    sc_settings = normalize_settings(new_settings);
    sc_config.enabled[1]      = sc_settings.enabled;
    sc_config.volume[1]       = math.floor(sc_settings.volume / 10);
    sc_config.voice_preset[1] = sc_settings.voice_preset;
    sc_config.scope[1]        = sc_settings.scope;
    for _, name in ipairs(sc_callout_names) do sc_config.callouts[name][1] = sc_settings.callouts[name]; end
    if StopDisabledCallouts then StopDisabledCallouts(); end
end);

local function save_settings()
    sc_settings.enabled      = sc_config.enabled[1];
    sc_settings.volume       = sc_config.volume[1] * 10;
    sc_settings.voice_preset = sc_config.voice_preset[1];
    sc_settings.scope        = sc_config.scope[1];
    for _, name in ipairs(sc_callout_names) do sc_settings.callouts[name] = sc_config.callouts[name][1]; end
    settings.save();
    print(chat.header('SCVoice'):append(chat.message('Settings saved!')));
end

-- Set the window text size (percent), clamp it, and save it for this
-- character right away, like ZoneMusic does.
local function set_ui_scale(percent)
    local v = math.floor((tonumber(percent) or 100) + 0.5);
    v = math.max(UI_SCALE_MIN, math.min(UI_SCALE_MAX, v));
    sc_settings.ui_scale = v;
    pcall(settings.save);
    return v;
end

ffi.cdef[[
    uint32_t mciSendStringA(const char* lpstrCommand, char* lpstrReturnString, uint32_t uReturnLength, void* hwndCallback);
]]
local winmm = ffi.load('winmm');

-- Publish only after playback succeeds; caller gates remain unchanged.
local voice_duck = require('voice_duck').new(AshitaCore:GetInstallPath(), 'scvoice');
local function signal_duck(duration)
    return voice_duck.publish(duration);
end

-- The script owns its audio root even when its sound pack is empty or partial.
-- Only absent path metadata uses the legacy folder; never mix duplicate packs.
local function sounds_dir()
    if addon ~= nil and type(addon.path) == 'string' and addon.path ~= '' then
        local base = addon.path:gsub('/', '\\'):gsub('\\+', '\\'):gsub('[^\\]+%.[lL][uU][aA]$', ''):gsub('\\+$', '');
        if base ~= '' then return base .. '\\sounds\\'; end
    end
    return AshitaCore:GetInstallPath() .. 'addons\\scvoice\\sounds\\';
end

-- Voice language. English recordings live in sounds\, Japanese in sounds\jp\.
-- A Japanese clip that is missing falls back to the English one.
local voice_auto_japanese = function() return false; end -- set once names exists
local function voice_is_japanese(callout)
    local v = sc_settings.voices and sc_settings.voices[callout];
    if v == 'japanese' then return true; end
    if v == 'english' then return false; end
    return voice_auto_japanese() == true;
end
local function voice_file_exists(p)
    local f = io.open(p, 'rb');
    if not f then return false; end
    f:close();
    return true;
end
local function voice_path(callout, filename)
    if voice_is_japanese(callout) then
        local jp = sounds_dir() .. 'jp\\' .. filename;
        if voice_file_exists(jp) then return jp; end
    end
    return sounds_dir() .. filename;
end
-- Counts numbered takes <prefix>1.mp3, <prefix>2.mp3, ... in the callout's
-- voice folder, falling back to the English folder when it has none.
local function voice_variant_count(callout, prefix)
    local dirs = {};
    if voice_is_japanese(callout) then dirs[#dirs + 1] = sounds_dir() .. 'jp\\'; end
    dirs[#dirs + 1] = sounds_dir();
    for _, dir in ipairs(dirs) do
        local n = 0;
        while voice_file_exists(string.format('%s%s%d.mp3', dir, prefix, n + 1)) do n = n + 1; end
        if n > 0 then return n; end
    end
    return 0;
end
local function voice_choice_index(callout)
    local v = sc_settings.voices and sc_settings.voices[callout];
    return v == 'japanese' and 3 or v == 'english' and 2 or 1;
end
local function SetCalloutVoice(callout, choice)
    if type(sc_settings.voices) ~= 'table' then sc_settings.voices = normalize_voices({}); end
    sc_settings.voices[callout] = choice;
end

-- Cache of measured clip durations (seconds) per file path.
local media_duration_cache = {};

-- Returns the total duration (s) of an audio clip, or nil if it can't be read:
--   * RIFF/WAVE: data-chunk size / byte-rate from the header (standard PCM
--     layout: fmt byte-rate at file offset 28, data-chunk size at offset 40).
--   * MP3: skip an ID3v2 tag if present, read the first frame header, and
--     estimate CBR duration from the frame bitrate (approximate, +/- a few %).
-- Used to duck ZoneMusic for the full length of the clip that actually plays.
local function media_duration(path)
    local cached = media_duration_cache[path];
    if cached ~= nil then return cached; end

    local f = io.open(path, 'rb');
    if not f then return nil; end
    local head = f:read(128);
    if not head then f:close(); return nil; end

    if #head >= 44 and head:sub(1, 4) == 'RIFF' then
        f:close();
        local function u32(off)
            local b1, b2, b3, b4 = head:byte(off, off + 3);
            return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216;
        end
        local byte_rate = u32(29);
        local data_size = u32(41);
        if byte_rate > 0 then
            local dur = data_size / byte_rate;
            media_duration_cache[path] = dur;
            return dur;
        end
        return nil;
    end

    -- MP3 path.
    local skip = 0;
    if head:sub(1, 3) == 'ID3' and #head >= 10 then
        local a, b, c, d = head:byte(7, 10);
        skip = ((a or 0) * 2097152) + ((b or 0) * 16384) + ((c or 0) * 128) + (d or 0) + 10;
    end
    local file_size = f:seek('end');
    f:seek('set', skip);
    local hdr = f:read(4);
    f:close();

    if not hdr or #hdr < 4 then return nil; end
    local h0, h1, h2, h3 = hdr:byte(1, 4);
    if h0 ~= 0xFF then return nil; end
    local ver    = math.floor(h1 / 8) % 4;      -- 3=MPEG1, 2=MPEG2, 0=MPEG2.5
    local layer  = math.floor(h1 / 2) % 4;      -- Layer III == 1
    local bri    = math.floor(h2 / 16);         -- bitrate index
    local sri    = math.floor(h2 / 4) % 4;      -- sample-rate index
    if ver == 1 or layer ~= 1 or bri == 0 or bri == 15 or sri == 3 then return nil; end

    local bitrate_kbps;
    if ver == 3 then
        bitrate_kbps = ({ [1]=32,  [2]=40,  [3]=48,  [4]=56,  [5]=64,  [6]=80,  [7]=96,
                          [8]=112, [9]=128, [10]=160, [11]=192, [12]=224, [13]=256, [14]=320 })[bri];
    else
        bitrate_kbps = ({ [1]=8,   [2]=16,  [3]=24,  [4]=32,  [5]=40,  [6]=48,  [7]=56,
                          [8]=64,  [9]=80,  [10]=96, [11]=112, [12]=128, [13]=144, [14]=160 })[bri];
    end
    if not bitrate_kbps then return nil; end

    local dur = (file_size - skip) * 8 / (bitrate_kbps * 1000);
    if dur <= 0 then return nil; end
    media_duration_cache[path] = dur;
    return dur;
end

-- ============================================================
-- SOUND ENGINE
-- ============================================================
local sound_pool_index = 1;
local MAX_POLYPHONY    = 15;

-- Single active SC slot. A new SC interrupts and replaces the current one.
local active_sc_alias = nil;
local sound_slot_owners = {};

local function stop_alias(alias)
    if alias then
        winmm.mciSendStringA('stop '  .. alias, nil, 0, nil);
        winmm.mciSendStringA('close ' .. alias, nil, 0, nil);
    end
end

-- Stop only SCVoice-owned channels affected by a disabled switch.
StopDisabledCallouts = function()
    for alias, name in pairs(sound_slot_owners) do
        if not sc_config.enabled[1] or not IsCalloutEnabled(name) then
            stop_alias(alias);
            sound_slot_owners[alias] = nil;
            if active_sc_alias == alias then active_sc_alias = nil; end
        end
    end
end;

local function SetCalloutEnabled(name, enabled)
    sc_config.callouts[name][1] = enabled;
    sc_settings.callouts[name] = enabled;
    StopDisabledCallouts();
end

-- Paths whose MCI open already failed, so the chat warning shows once.
local mci_failed = {};

-- Returns true only when MCI opened and started the clip. Callers duck
-- ZoneMusic on true, so a clip that cannot play never ducks the music.
local function mci_play(path, alias)
    local f = io.open(path, 'r');
    if not f then return false; end
    io.close(f);
    winmm.mciSendStringA('close ' .. alias, nil, 0, nil);
    local open_cmd = string.format('open "%s" type mpegvideo alias %s', path, alias);
    local err = winmm.mciSendStringA(open_cmd, nil, 0, nil);
    if err == 0 then
        local vol = sc_settings.volume or 500;
        winmm.mciSendStringA(string.format('setaudio %s volume to %d', alias, vol), nil, 0, nil);
        err = winmm.mciSendStringA('play ' .. alias, nil, 0, nil);
        if err ~= 0 then winmm.mciSendStringA('close ' .. alias, nil, 0, nil); end
    end
    if err ~= 0 then
        if not mci_failed[path] then
            mci_failed[path] = true;
            print(chat.header('SCVoice'):append(chat.error(string.format(
                'Could not play %s (MCI error %d).', path, tonumber(err) or -1))));
        end
        return false;
    end
    return true;
end

-- ============================================================
-- SKILLCHAIN DATA
-- ============================================================

-- Packet SC index -> name (action packet, bit 272, 6 bits wide)
-- Index 0 = no skillchain.
-- Ordering verified against Ivaar/Ashita-addons Skillchains.lua `skillchain` table,
-- which indexes this array directly with the bit-272 value. The previous ordering
-- was wrong at every index except 15/16, which is why a real chain mis-announced
-- (e.g. raw index 13 -> 'Detonation' here, was 'Darkness' before).
local SC_INDEX_TO_NAME = {
    [1]  = 'Light',
    [2]  = 'Darkness',
    [3]  = 'Gravitation',
    [4]  = 'Fragmentation',
    [5]  = 'Distortion',
    [6]  = 'Fusion',
    [7]  = 'Compression',
    [8]  = 'Liquefaction',
    [9]  = 'Induration',
    [10] = 'Reverberation',
    [11] = 'Transfixion',
    [12] = 'Scission',
    [13] = 'Detonation',
    [14] = 'Impaction',
    [15] = 'Radiance',
    [16] = 'Umbra',
};

-- Per-skillchain config: variant count + duck duration (s) fallback.
-- Files are named sc_<lowercase name><n>.mp3 (n = 1..count), e.g. sc_light1.mp3, sc_light2.mp3.
-- One variant is chosen at random per trigger. Lead-in spacing is baked into the source audio.
-- Takes are auto-detected: drop sc_<name>3.mp3, 4.mp3, ... in sounds\ (or sounds\jp\).
-- count below is only a fallback if no numbered files are found.
local SC_DATA = {
    -- Tier 1
    ['Liquefaction']  = { count=2, duck=2.0 },
    ['Impaction']     = { count=2, duck=2.0 },
    ['Detonation']    = { count=2, duck=2.0 },
    ['Scission']      = { count=2, duck=2.0 },
    ['Reverberation'] = { count=2, duck=2.5 },
    ['Transfixion']   = { count=2, duck=2.0 },
    ['Induration']    = { count=2, duck=2.0 },
    ['Compression']   = { count=2, duck=2.0 },
    -- Tier 2
    ['Fusion']        = { count=2, duck=2.5 },
    ['Fragmentation'] = { count=2, duck=2.5 },
    ['Gravitation']   = { count=2, duck=2.5 },
    ['Distortion']    = { count=2, duck=2.5 },
    -- Tier 3
    ['Light']         = { count=2, duck=3.0 },
    ['Darkness']      = { count=2, duck=3.0 },
    ['Radiance']      = { count=2, duck=3.0 },
    ['Umbra']         = { count=2, duck=3.0 },
};
-- Note: Cosmic Elucidation (Tenzen, NPC-only) is NOT in this table. It is played
-- via play_cosmic() from the msg-302 branch below, which picks a random numbered
-- take sc_cosmic_elucidation1.mp3, 2.mp3, ... (falls back to sc_cosmic_elucidation.mp3).

-- Build the clip filename for a given skillchain + variant index.
local function sc_filename(sc_name, n)
    -- Lowercase + spaces to underscores (e.g. 'Cosmic Elucidation' -> 'cosmic_elucidation').
    return string.format('sc_%s%d.mp3', (sc_name:lower():gsub(' ', '_')), n);
end

-- Picks a random variant for the skillchain and plays it immediately.
-- Interrupts any SC currently playing.
local last_sc_take = {};
local function play_sc_variant(sc_name)
    if not sc_config.enabled[1] or not IsCalloutEnabled(sc_name) then return; end
    local d = SC_DATA[sc_name];
    if not d then return; end

    -- Auto-detect numbered takes sc_<name>1.mp3, 2.mp3, ... in the voice's folder
    -- (sounds\jp\ for Japanese, else sounds\). Falls back to SC_DATA count.
    local count = voice_variant_count(sc_name, 'sc_' .. (sc_name:lower():gsub(' ', '_')));
    if count < 1 then count = d.count or 1; end
    local n = (count > 1) and math.random(1, count) or 1;
    if count > 1 and n == (last_sc_take[sc_name] or 0) then n = (n % count) + 1; end
    last_sc_take[sc_name] = n;
    local path = voice_path(sc_name, sc_filename(sc_name, n));

    -- Interrupt whatever SC is currently playing
    stop_alias(active_sc_alias);
    if active_sc_alias then sound_slot_owners[active_sc_alias] = nil; end
    active_sc_alias = nil;

    local alias = 'scv_sc_' .. sound_pool_index;
    sound_pool_index = sound_pool_index + 1;
    if sound_pool_index > MAX_POLYPHONY then sound_pool_index = 1; end

    if mci_play(path, alias) then
        active_sc_alias = alias;
        sound_slot_owners[alias] = sc_name;
        -- Duck ZoneMusic for the full measured length of the clip actually
        -- played; fall back to the per-chain config if it can't be measured.
        signal_duck(media_duration(path) or (d.duck or 2.5));
    end
end

-- Fallback: play a single named file (for magic burst). Does NOT interrupt an SC.
local function play_single(filename, duck_duration)
    if not sc_config.enabled[1] then return; end
    local callout = filename:match('^magic_burst') and 'Magic Burst'
                 or (filename:match('^sc_cosmic_elucidation') and 'Cosmic Elucidation' or nil);
    if not IsCalloutEnabled(callout) then return; end
    local path = voice_path(callout, filename);
    local alias = 'scv_sfx_' .. sound_pool_index;
    sound_pool_index = sound_pool_index + 1;
    if sound_pool_index > MAX_POLYPHONY then sound_pool_index = 1; end
    if not mci_play(path, alias) then return; end
    sound_slot_owners[alias] = callout;
    -- Duck for the measured length of this clip (fallback: the passed duration).
    signal_duck(media_duration(path) or (duck_duration or 2.5));
end

-- Magic Burst variant support, mirroring the skillchain sc_<name><n>.mp3 scheme:
-- numbered variants magic_burst1.mp3, magic_burst2.mp3, ... are auto-detected
-- at trigger time and one is picked at random per burst. Just drop new files
-- into sounds\ (no code/config change needed). Falls back to the legacy single
-- magic_burst.mp3 when no numbered variants exist.
local function magic_burst_variant_count()
    return voice_variant_count('Magic Burst', 'magic_burst');
end

local last_magic_burst_take = 0;
local function play_magic_burst()
    if not sc_config.enabled[1] then return; end
    local count = magic_burst_variant_count();
    local filename;
    if count > 0 then
        local n = math.random(1, count);
        if count > 1 and n == last_magic_burst_take then n = (n % count) + 1; end
        last_magic_burst_take = n;
        filename = string.format('magic_burst%d.mp3', n);
    else
        filename = 'magic_burst.mp3'; -- legacy single-file behaviour
    end
    play_single(filename, 2.5);
end

-- Cosmic Elucidation variant support, same scheme as Magic Burst: numbered takes
-- sc_cosmic_elucidation1.mp3, sc_cosmic_elucidation2.mp3, ... are auto-detected at
-- trigger time and one is picked at random, never the same take twice in a row.
-- Falls back to the legacy single sc_cosmic_elucidation.mp3 when none exist.
local function cosmic_variant_count()
    return voice_variant_count('Cosmic Elucidation', 'sc_cosmic_elucidation');
end

local last_cosmic_take = 0;
local function play_cosmic()
    if not sc_config.enabled[1] then return; end
    local count = cosmic_variant_count();
    local filename;
    if count > 0 then
        local n = math.random(1, count);
        if count > 1 and n == last_cosmic_take then n = (n % count) + 1; end
        last_cosmic_take = n;
        filename = string.format('sc_cosmic_elucidation%d.mp3', n);
    else
        filename = 'sc_cosmic_elucidation.mp3'; -- legacy single-file behaviour
    end
    play_single(filename, 3.5);
end

-- ============================================================
-- PRESET / RATE GATE
-- ============================================================
local SC_PRESET_MULT = { [0]=0.0, [1]=0.1, [2]=0.5, [3]=1.0 };

local function sc_should_play()
    local preset = sc_config.voice_preset[1];
    if preset == 3 then return true;  end
    if preset == 0 then return false; end
    local rate = math.floor(100 * (SC_PRESET_MULT[preset] or 1.0));
    return math.random(1, 100) <= rate;
end

-- ============================================================
-- SCOPE FILTER
-- ============================================================
-- Actor server id of the 0x28 sender (packet bits 40..71) - the same offset
-- used by the tHotBar/LuAshitacast-style action parser and Ivaar's addon.
local function packet_actor(e)
    return ashita.bits.unpack_be(e.data_raw, 0, 40, 32);
end

-- True when the packet's actor is inside the configured announce scope
-- (0=everyone, 1=party/alliance incl. self, 2=self only). Wrapped in pcall so a
-- party-manager API hiccup degrades to "out of scope" instead of erroring the
-- packet handler. Never consulted for the legacy scope 0.
local function actor_in_scope(actor)
    local scope = sc_config.scope[1];
    if scope == 0 then return true; end
    local ok, in_scope = pcall(function()
        local party = AshitaCore:GetMemoryManager():GetParty();
        if scope == 1 then
            for i = 0, 17 do
                if party:GetMemberIsActive(i) == 1 and party:GetMemberServerId(i) == actor then
                    return true;
                end
            end
            return false;
        end
        return party:GetMemberServerId(0) == actor;
    end);
    return ok and in_scope or false;
end

-- ============================================================
-- TRIGGER: PACKET (0x28 action packet)
-- Fires at animation start. Callout plays immediately; lead-in spacing
-- is baked into the source audio, so no scheduled delay is used.
-- ============================================================
local MB_COOLDOWN = 3.0;
-- Per-actor last-MB-callout timestamps (os.time seconds): one caster's burst no
-- longer suppresses another's inside the cooldown window.
local mb_cooldowns = {};

-- Keep the cooldown map bounded: entries older than MB_COOLDOWN can no longer
-- gate anything, so drop them whenever a new callout is allowed.
local function prune_mb_cooldowns(now)
    for actor, ts in pairs(mb_cooldowns) do
        if (now - ts) >= MB_COOLDOWN then
            mb_cooldowns[actor] = nil;
        end
    end
end

ashita.events.register('packet_in', 'scvoice_packet', function(e)
    if not sc_config.enabled[1] then return; end
    if e.id ~= 0x28 then return; end

    -- Action category: bit 82, 4 bits wide.
    --   1 = melee auto-attack   2 = ranged auto-attack   3 = weapon skill
    --   4 = magic (spell finish) 6 = job ability  11 = monster TP move  13 = pet ability
    -- Verified against Ivaar/Ashita-addons Skillchains.lua. The 6-bit skillchain
    -- property at bit 272 is only meaningful on a CLOSING weapon skill. On every
    -- other category those bits carry unrelated data that can decode to a nonzero
    -- index:
    --   - melee/ranged rounds: added-effect (enspell) data   -> false "Reverberation"
    --   - cat 4 spell finish (cures, Protect, Reraise, etc.)  -> false "Fusion"
    -- Ivaar gates the bit-272 read behind a skills[category][param] lookup plus a
    -- category-4/Immanence check. SCVoice has no skills table, so the equivalent
    -- safe gate is category == 3. A non-closing WS reports sc_index 0, so
    -- (category == 3 and sc_index ~= 0) isolates exactly a real closed skillchain.
    local category = ashita.bits.unpack_be(e.data_raw, 0, 82, 4);
    local msg_id   = ashita.bits.unpack_be(e.data_raw, 0, 230, 10);

    -- Magic burst (msg 252) rides the spell-finish packet (category 4), separate
    -- from the skillchain path. Handle it BEFORE the category/sc_index gates so it
    -- is not swallowed by the early returns below. It now passes the same preset
    -- gate as SC callouts and honours the callout scope, with a per-caster
    -- cooldown instead of one global timer.
    if msg_id == 252 then
        if IsCalloutEnabled('Magic Burst') and sc_should_play() then
            local actor = packet_actor(e);
            if actor_in_scope(actor) then
                local now = os.time();
                if (mb_cooldowns[actor] == nil) or ((now - mb_cooldowns[actor]) >= MB_COOLDOWN) then
                    mb_cooldowns[actor] = now;
                    prune_mb_cooldowns(now);
                    -- play_magic_burst -> play_single so MB does not interrupt an in-flight SC callout
                    play_magic_burst();
                end
            end
        end
    end

    -- Cosmic Elucidation (msg 302): Tenzen's unique NPC-only skillchain. It arrives as
    -- a mob skill (LSB mob_skill 1396 / category 11), not a category-3 closing WS, and
    -- is identified by its message id rather than the bit-272 property. Handle here,
    -- before the category gate. Single unique line via play_single (no variant digit)
    -- -> sc_cosmic_elucidation.mp3. Preset-gated like the other callouts; the actor
    -- scope is intentionally NOT applied, since an NPC actor can never match a player
    -- scope and this is a rare, unique event line.
    if msg_id == 302 then
        if IsCalloutEnabled('Cosmic Elucidation') and sc_should_play() then
            play_cosmic();
        end
        return;
    end

    -- Skillchain callout path: weapon-skill closing actions only.
    if category ~= 3 then return; end

    -- Skillchain property: bit 272, 6 bits wide
    -- Ashita v4: ashita.bits.unpack_be(data_raw, byteOffset, bitOffset, bitLength)
    local sc_index = ashita.bits.unpack_be(e.data_raw, 0, 272, 6);
    if sc_index == 0 then return; end

    -- DEBUG: uncomment to print the raw index + resolved name on every closing WS.
    -- Close several DIFFERENT known skillchains and confirm the index varies and
    -- matches the table. If the index is constant across different chains, the
    -- bit-272 offset is wrong for this client and needs a capture-based fix.
    -- print(chat.header('SCVoice'):append(chat.message(string.format(
    --     'raw sc_index=%d -> %s', sc_index, tostring(SC_INDEX_TO_NAME[sc_index])))));

    local sc_name = SC_INDEX_TO_NAME[sc_index];
    if not sc_name or not IsCalloutEnabled(sc_name) then return; end

    -- Only announce chains closed by actors inside the configured scope.
    if not actor_in_scope(packet_actor(e)) then return; end

    if not sc_should_play() then return; end

    play_sc_variant(sc_name);
end);

-- ============================================================
-- GUI TICKER (d3d_present)
-- ============================================================
-- A resizable voice-control window shared visually with BeastVoice.
local sc_gui_page = 0;

-- Text size. S is the saved setting (1.0 = 100%); every pixel size in the
-- window goes through px() so buttons and panels grow with the text.
local S = 1.0;
-- Localized display names only. Playback and configuration use the original keys.
local names = { labels = {
    ['Compression'] = '収縮',
    ['Cosmic Elucidation'] = 'コズミックエルシデーション',
    ['Darkness'] = '闇',
    ['Detonation'] = '炸裂',
    ['Distortion'] = '湾曲',
    ['Fragmentation'] = '分解',
    ['Fusion'] = '核熱',
    ['Gravitation'] = '重力',
    ['Impaction'] = '衝撃',
    ['Induration'] = '硬化',
    ['Light'] = '光',
    ['Liquefaction'] = '溶解',
    ['Magic Burst'] = 'マジックバースト',
    ['Radiance'] = '極光',
    ['Reverberation'] = '振動',
    ['Scission'] = '切断',
    ['Transfixion'] = '貫通',
    ['Umbra'] = '黒闇',
}, modes = { 'auto', 'english', 'japanese' }, titles = { 'Auto', 'English', 'Japanese' } };
function names.mode()
    local v = sc_settings.display_names;
    return v == 'japanese' and 3 or v == 'english' and 2 or 1;
end
function names.wants()
    local mode = names.mode();
    if mode ~= 1 then return mode == 3; end
    if names.auto == nil then
        local ok, zone = pcall(function() return AshitaCore:GetResourceManager():GetString('zones.names', 230); end); if ok and type(zone) == 'string' and zone ~= '' then names.auto = zone:find('[\128-\255]') ~= nil; end
    end
    return names.auto;
end
voice_auto_japanese = function() return names.wants() == true; end
function names.choose(v)
    v = tostring(v or ''):lower();
    if v == 'jp' or v == 'ja' then v = 'japanese'; elseif v == 'en' then v = 'english'; end
    for _, mode in ipairs(names.modes) do
        if mode == v then
            sc_settings.display_names = mode;
            save_settings();
            return;
        end
    end
    print('Display names: ' .. names.titles[names.mode()] .. ' (names auto | english | japanese)');
end
function names.begin_frame()
    names.active = false;
    if not names.wants() then return; end
    if not names.tried then
        names.tried = true;
        local dir = (os.getenv('WINDIR') or 'C:\\Windows') .. '\\Fonts\\';
        for _, file in ipairs({'YuGothM.ttc','YuGothR.ttc','meiryo.ttc','msgothic.ttc'}) do
            local f = io.open(dir .. file, 'rb');
            if f then
                f:close();
                local ok, font = pcall(imgui.AddFontFromFileTTF, dir .. file, 18);
                if ok and font then names.font = font; return; end
            end
        end
        print('Japanese display names unavailable: could not load Yu Gothic, Meiryo or MS Gothic.');
    elseif names.font then
        imgui.PushFont(names.font);
        names.active = true;
    end
end
function names.finish()
    if names.active then imgui.PopFont(); names.active = false; end
end
function names.label(k)
    return names.active and names.labels[k] or k;
end
function names.selector()
    if imgui.BeginCombo('Display names##voice_names', names.titles[names.mode()]) then
        for i, label in ipairs(names.titles) do
            if imgui.Selectable(label .. '##voice_names_' .. i, names.mode() == i) then names.choose(names.modes[i]); end
        end
        imgui.EndCombo();
    end
end

local function px(n) return n * S; end

-- ImGui scales text per window, and child panels are windows of their own,
-- so this runs on the main window and again inside every child.
local function scale_fonts()
    if imgui.SetWindowFontScale ~= nil then pcall(imgui.SetWindowFontScale, S); end
end

local function sc_help(text)
    imgui.PushStyleColor(ImGuiCol_Text, {0.62, 0.68, 0.76, 1.0});
    imgui.TextWrapped(text);
    imgui.PopStyleColor(1);
end

local function sc_section(label)
    imgui.Spacing();
    imgui.TextColored({0.94, 0.73, 0.43, 1.0}, label);
    imgui.Separator();
end

ashita.events.register('d3d_present', 'scvoice_tick', function()
    if not sc_config.is_open[1] then return; end
    local preset_names = { 'Muted', 'Occasional', 'Balanced', 'Spammy' };
    local scope_names = { 'Everyone', 'Party/Alliance', 'Self Only' };
    local colors = {
        { ImGuiCol_WindowBg, {0.065, 0.080, 0.105, 0.98} },
        { ImGuiCol_ChildBg, {0.090, 0.110, 0.145, 1.0} },
        { ImGuiCol_Border, {0.23, 0.28, 0.35, 0.75} },
        { ImGuiCol_Text, {0.90, 0.93, 0.97, 1.0} },
        { ImGuiCol_TitleBg, {0.10, 0.12, 0.16, 1.0} },
        { ImGuiCol_TitleBgActive, {0.15, 0.19, 0.24, 1.0} },
        { ImGuiCol_FrameBg, {0.13, 0.17, 0.22, 1.0} },
        { ImGuiCol_FrameBgHovered, {0.19, 0.24, 0.31, 1.0} },
        { ImGuiCol_FrameBgActive, {0.23, 0.29, 0.37, 1.0} },
        { ImGuiCol_Button, {0.17, 0.22, 0.29, 1.0} },
        { ImGuiCol_ButtonHovered, {0.26, 0.33, 0.43, 1.0} },
        { ImGuiCol_ButtonActive, {0.33, 0.39, 0.47, 1.0} },
        { ImGuiCol_Header, {0.25, 0.31, 0.40, 1.0} },
        { ImGuiCol_HeaderHovered, {0.32, 0.39, 0.49, 1.0} },
        { ImGuiCol_HeaderActive, {0.39, 0.45, 0.54, 1.0} },
        { ImGuiCol_CheckMark, {0.94, 0.73, 0.43, 1.0} },
        { ImGuiCol_SliderGrab, {0.79, 0.59, 0.32, 1.0} },
        { ImGuiCol_SliderGrabActive, {0.98, 0.79, 0.48, 1.0} },
    };
    for _, color in ipairs(colors) do imgui.PushStyleColor(color[1], color[2]); end
    S = (sc_settings.ui_scale or 100) / 100;
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, {px(16), px(14)});
    imgui.PushStyleVar(ImGuiStyleVar_WindowRounding, px(7));
    imgui.PushStyleVar(ImGuiStyleVar_ChildRounding, px(5));
    imgui.PushStyleVar(ImGuiStyleVar_FrameRounding, px(4));
    imgui.PushStyleVar(ImGuiStyleVar_FramePadding, {px(9), px(6)});
    imgui.PushStyleVar(ImGuiStyleVar_ItemSpacing, {px(10), px(9)});
    imgui.SetNextWindowSizeConstraints({px(620), px(460)}, {px(1200), px(1000)});
    names.begin_frame();
    imgui.SetNextWindowSize({px(700), px(560)}, ImGuiCond_FirstUseEver);
    if imgui.Begin('SCVoice', sc_config.is_open, 0) then
        scale_fonts();
        imgui.TextColored({0.94, 0.73, 0.43, 1.0}, 'SCVOICE');
        imgui.SameLine(); imgui.Text('Skillchain callouts');
        sc_help('Choose who you hear, how often they speak, and which recordings to audition.');
        imgui.Separator();

        local available_w, available_h = imgui.GetContentRegionAvail();
        local body_h = math.max(px(160), available_h - px(76));
        imgui.BeginChild('##sc_navigation', {px(156), body_h}, ImGuiChildFlags_Borders);
        scale_fonts();
        imgui.TextColored(sc_config.enabled[1] and {0.40,0.82,0.63,1.0} or {0.88,0.52,0.43,1.0}, sc_config.enabled[1] and 'ACTIVE' or 'PAUSED');
        sc_help(preset_names[sc_config.voice_preset[1] + 1] .. '\n' .. scope_names[sc_config.scope[1] + 1]);
        imgui.Spacing();
        for i, label in ipairs({'General', 'Voice Setup', 'Callouts', 'Audition'}) do
            local active = sc_gui_page == i - 1;
            if active then
                imgui.PushStyleColor(ImGuiCol_Button, {0.38,0.29,0.18,1.0});
                imgui.PushStyleColor(ImGuiCol_Text, {1.0,0.82,0.55,1.0});
            end
            if imgui.Button(label, {-1, px(34)}) then sc_gui_page = i - 1; end
            if active then imgui.PopStyleColor(2); end
        end
        imgui.Spacing(); imgui.Separator();
        if imgui.Checkbox('Enabled', sc_config.enabled) then sc_settings.enabled = sc_config.enabled[1]; StopDisabledCallouts(); end
        imgui.EndChild(); imgui.SameLine();

        imgui.BeginChild('##sc_content', {0, body_h}, ImGuiChildFlags_Borders);
        scale_fonts();
        imgui.PushItemWidth(-1);
        if sc_gui_page == 0 then
            names.selector();
            sc_section('Playback');
            imgui.Text(string.format('Volume - %d%%', sc_config.volume[1]));
            imgui.SetNextItemWidth(-1);
            if imgui.SliderInt('##scvol', sc_config.volume, 0, 100) then sc_settings.volume = sc_config.volume[1] * 10; end
            sc_help('Adjust the callout volume independently of your voice preset.');
            -- Text size: scales the whole window. Saved for this character as
            -- soon as it changes; also /sc textsize.
            sc_section('Text size');
            local pct = sc_settings.ui_scale or 100;
            if imgui.Button('-##sc_text_smaller', {px(40), px(30)}) then set_ui_scale(pct - UI_SCALE_STEP); end
            imgui.SameLine();
            imgui.Text(string.format('%d%%', pct));
            imgui.SameLine();
            if imgui.Button('+##sc_text_larger', {px(40), px(30)}) then set_ui_scale(pct + UI_SCALE_STEP); end
            sc_help(string.format('%d%% to %d%%. Saved for this character. Also /sc textsize.', UI_SCALE_MIN, UI_SCALE_MAX));
            sc_section('Music integration');
            sc_help('When ZoneMusic is installed, callouts send a ducking signal based on the recorded clip length. SCVoice also works on its own.');
            sc_section('Quick start');
            sc_help('Choose a preset and callout scope under Voice Setup. Use Audition to preview your recordings, then Save Settings to keep your choices.');
        elseif sc_gui_page == 1 then
            sc_section('Voice preset');
            imgui.SetNextItemWidth(-1);
            if imgui.BeginCombo('##scpreset', preset_names[sc_config.voice_preset[1] + 1]) then
                for i = 0, 3 do
                    if imgui.Selectable(preset_names[i+1], sc_config.voice_preset[1] == i) then
                        sc_config.voice_preset[1] = i; sc_settings.voice_preset = i;
                    end
                end
                imgui.EndCombo();
            end
            local descriptions = {
                'Muted disables automatic callouts. Audition remains available while the addon is enabled.',
                'Occasional allows a 10% chance for each eligible automatic callout.',
                'Balanced allows a 50% chance for each eligible automatic callout.',
                'Spammy allows every eligible automatic callout. Magic Burst cooldowns still apply.',
            };
            sc_help(descriptions[sc_config.voice_preset[1] + 1]);
            sc_section('Callout scope');
            imgui.SetNextItemWidth(-1);
            if imgui.BeginCombo('##scscope', scope_names[sc_config.scope[1] + 1]) then
                for i = 0, 2 do
                    if imgui.Selectable(scope_names[i+1], sc_config.scope[1] == i) then
                        sc_config.scope[1] = i; sc_settings.scope = i;
                    end
                end
                imgui.EndCombo();
            end
            sc_help('Everyone includes nearby actors. Party/Alliance limits callouts to active members. Self Only limits them to your own actions.');
            sc_help('Magic Bursts keep their existing per-caster cooldown. Cosmic Elucidation retains its separate encounter callout.');
        elseif sc_gui_page == 2 then
            sc_section('Choose your callouts');
            sc_help('Enable individual skillchains and special callouts. Turning one off also stops its current recording.');
            if imgui.Button('All On', {px(140), px(32)}) then
                for _, name in ipairs(sc_callout_names) do SetCalloutEnabled(name, true); end
            end
            imgui.SameLine();
            if imgui.Button('All Off', {px(140), px(32)}) then
                for _, name in ipairs(sc_callout_names) do SetCalloutEnabled(name, false); end
            end
            if imgui.Button('All Default##scvoice_all_default', {px(140), px(32)}) then
                for _, name in ipairs(sc_callout_names) do SetCalloutVoice(name, 'default'); end
            end
            imgui.SameLine();
            if imgui.Button('All English##scvoice_all_english', {px(140), px(32)}) then
                for _, name in ipairs(sc_callout_names) do SetCalloutVoice(name, 'english'); end
            end
            imgui.SameLine();
            if imgui.Button('All Japanese##scvoice_all_japanese', {px(140), px(32)}) then
                for _, name in ipairs(sc_callout_names) do SetCalloutVoice(name, 'japanese'); end
            end
            sc_help('Voice: Default follows Display names. English or Japanese picks that recording set for one callout. Japanese clips live in sounds\\jp\\; missing ones play in English.');
            imgui.Separator();
            for _, name in ipairs(sc_callout_names) do
                local toggle = sc_config.callouts[name];
                if imgui.Checkbox(names.label(name) .. '##sccallout_' .. name, toggle) then SetCalloutEnabled(name, toggle[1]); end
                imgui.SameLine(px(300));
                imgui.PushItemWidth(px(150));
                if imgui.BeginCombo('##scvoice_' .. name, VOICE_TITLES[voice_choice_index(name)]) then
                    for i, title in ipairs(VOICE_TITLES) do
                        if imgui.Selectable(title .. '##scvoice_' .. name .. '_' .. i, voice_choice_index(name) == i) then SetCalloutVoice(name, VOICE_CHOICES[i]); end
                    end
                    imgui.EndCombo();
                end
                imgui.PopItemWidth();
            end
            sc_help('Callout switches also apply to Audition. Preset and scope filters still control automatic playback. Save Settings keeps these choices.');
        else
            sc_section('Audition recordings');
            sc_help('Preview buttons bypass automatic preset and scope filters. Enable SCVoice to hear them. Each skillchain preview selects a recorded variation.');
            for _, group in ipairs({
                {'Tier 1', {'Transfixion','Liquefaction','Scission','Reverberation','Detonation','Induration','Impaction','Compression'}},
                {'Tier 2', {'Fusion','Fragmentation','Gravitation','Distortion'}},
                {'Tier 3 / higher', {'Light','Darkness','Radiance','Umbra'}},
            }) do
                sc_section(group[1]);
                local width = imgui.GetContentRegionAvail();
                local button_w = math.max(px(130), (width - px(10)) / 2);
                for i, name in ipairs(group[2]) do
                    if imgui.Button(names.label(name), {button_w, px(32)}) then play_sc_variant(name); end
                    if i % 2 == 1 then imgui.SameLine(); end
                end
            end
            sc_section('Special callouts');
            if imgui.Button(names.label('Cosmic Elucidation'), {-1, px(32)}) then play_cosmic(); end
            if imgui.Button(names.label('Magic Burst'), {-1, px(32)}) then play_magic_burst(); end
        end
        imgui.PopItemWidth();
        imgui.EndChild();
        imgui.Spacing();
        if imgui.Button('Save Settings', {px(156), px(32)}) then save_settings(); end
        imgui.SameLine();
        if imgui.Button('Close', {px(90), px(32)}) then sc_config.is_open[1] = false; end
        sc_help('Changes apply immediately. Save keeps them for your next session.');
    end
    imgui.End();
    names.finish();
    imgui.PopStyleVar(6);
    imgui.PopStyleColor(#colors);
end);

-- ============================================================
-- COMMANDS
-- ============================================================
ashita.events.register('command', 'scvoice_cmd', function(e)
    local args = e.command:args();
    if #args > 0 and (args[1] == '/scvoice' or args[1] == '/sc') then
        e.blocked = true;
        -- Window text size: /sc textsize [80-200 | + | - | reset]
        if args[2] and args[2]:lower() == 'names' then names.choose(args[3]); return; end
        if #args > 1 and args[2]:lower() == 'textsize' then
            local cur = sc_settings.ui_scale or 100;
            local want = args[3];
            if want == '+' or want == 'up' then
                cur = cur + UI_SCALE_STEP;
            elseif want == '-' or want == 'down' then
                cur = cur - UI_SCALE_STEP;
            elseif want == 'reset' then
                cur = 100;
            elseif tonumber(want) ~= nil then
                cur = tonumber(want);
            end
            local v = set_ui_scale(cur);
            print(chat.header('SCVoice'):append(chat.message(string.format(
                'Window text size: %d%% (allowed %d-%d)', v, UI_SCALE_MIN, UI_SCALE_MAX))));
            return;
        end
        sc_config.is_open[1] = not sc_config.is_open[1];
    end
end);

-- ============================================================
-- UNLOAD
-- ============================================================
ashita.events.register('unload', 'scvoice_unload', function()
    pcall(save_settings);
    pcall(function()
        for i = 1, MAX_POLYPHONY do
            winmm.mciSendStringA('stop scv_sc_'  .. i, nil, 0, nil);
            winmm.mciSendStringA('close scv_sc_' .. i, nil, 0, nil);
            winmm.mciSendStringA('stop scv_sfx_' .. i, nil, 0, nil);
            winmm.mciSendStringA('close scv_sfx_' .. i, nil, 0, nil);
        end
    end);
end);
