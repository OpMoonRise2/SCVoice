-- Windower4 edition. Original voice policy/data: MoonRise (Eldorin).
_addon.name = 'SCVoice';
_addon.author = 'MoonRise (Eldorin)';
_addon.version = '0.1.0-dev';
_addon.commands = {'scvoice', 'sc'};
_addon.language = 'english';
local host = require('voice_host');
local ui = require('edition_ui');
local platform = require('platform_native');
local bit = require('bit');
local chat = host.chat;
local T = function(t) return t; end;
local addon = { path = windower.addon_path };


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
    ui_width=700,ui_height=560,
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
    ui_x = 120, ui_y = 100,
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

local sc_settings = host.load_settings(default_settings);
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

host.on_settings(function(new_settings)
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
    host.save_settings();
    print(chat.header('SCVoice'):append(chat.message('Settings saved!')));
end

-- Set the window text size (percent), clamp it, and save it for this
-- character right away, like ZoneMusic does.
local function set_ui_scale(percent)
    local v = math.floor((tonumber(percent) or 100) + 0.5);
    v = math.max(UI_SCALE_MIN, math.min(UI_SCALE_MAX, v));
    sc_settings.ui_scale = v;
    pcall(host.save_settings);
    return v;
end

local winmm = platform;

-- Publish only after playback succeeds; caller gates remain unchanged.
local voice_duck = require('voice_duck').new(host.root, 'scvoice');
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
    return host.root .. 'addons\\scvoice\\sounds\\';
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
        winmm.send('stop '  .. alias, nil, 0, nil);
        winmm.send('close ' .. alias, nil, 0, nil);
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
    winmm.send('close ' .. alias, nil, 0, nil);
    local open_cmd = string.format('open "%s" type mpegvideo alias %s', path, alias);
    local err = winmm.send(open_cmd, nil, 0, nil);
    if err == 0 then
        local vol = sc_settings.volume or 500;
        winmm.send(string.format('setaudio %s volume to %d', alias, vol), nil, 0, nil);
        err = winmm.send('play ' .. alias, nil, 0, nil);
        if err ~= 0 then winmm.send('close ' .. alias, nil, 0, nil); end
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
    return host.bits(e.data, 40, 32);
end

-- True when the packet's actor is inside the configured announce scope
-- (0=everyone, 1=party/alliance incl. self, 2=self only). Wrapped in pcall so a
-- party-manager API hiccup degrades to "out of scope" instead of erroring the
-- packet handler. Never consulted for the legacy scope 0.
local function actor_in_scope(actor)
    local scope = sc_config.scope[1];
    if scope == 0 then return true; end
    local ok, in_scope = pcall(function()

        if scope == 1 then
            for i = 0, 17 do
                if host.party_active(i) == 1 and host.party_id(i) == actor then
                    return true;
                end
            end
            return false;
        end
        return host.party_id(0) == actor;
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

host.on_packet(function(e)
    if not sc_config.enabled[1] then return; end
    if e.id ~= 0x28 or type(e.data) ~= 'string' or #e.data < 35 then return; end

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
    local category = host.bits(e.data, 82, 4);
    local msg_id   = host.bits(e.data, 230, 10);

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
    local sc_index = host.bits(e.data, 272, 6);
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

-- Shared Windower-native presentation; the policy closures remain above.
local function commit() save_settings(); end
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
        local lang = windower.ffxi.get_info().language; if lang then names.auto = lang:lower():sub(1,2) == 'ja' or lang:lower() == 'jp'; end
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
function names.label(k)
    return names.wants() and names.labels[k] or k;
end
names.selector = {kind='choice', label='Display names',
    options={{label='Auto',value=0},{label='English',value=1},{label='Japanese',value=2}},
    get=function() return names.mode()-1; end,
    set=function(i) names.choose(names.modes[i+1]); end};

local general = {
    names.selector,
    { kind='toggle', label='Enabled', get=function() return sc_config.enabled[1]; end,
      set=function(v) sc_config.enabled[1]=v; StopDisabledCallouts(); commit(); end },
    { kind='slider', label='Voice volume (%)', min=0, max=100, step=1,
      get=function() return sc_config.volume[1]; end, set=function(v) sc_config.volume[1]=v; commit(); end },
    { kind='choice', label='Voice preset', options={{label='Muted',value=0},{label='Occasional',value=1},{label='Balanced',value=2},{label='Spammy',value=3}},
      get=function() return sc_config.voice_preset[1]; end, set=function(v) sc_config.voice_preset[1]=v; commit(); end },
    { kind='choice', label='Hear callouts from', options={{label='Everyone',value=0},{label='Party / alliance',value=1},{label='Self',value=2}},
      get=function() return sc_config.scope[1]; end, set=function(v) sc_config.scope[1]=v; commit(); end },
    { kind='text', label='Callout switches stop only their own channels. Settings save for this character.' },
};
local callouts, audition = {}, {};
for _, name in ipairs(sc_callout_names) do
    local callout = name;
    callouts[#callouts+1] = { kind='toggle', label=function() return names.label(callout); end,
        get=function() return IsCalloutEnabled(callout); end,
        set=function(v) SetCalloutEnabled(callout,v); commit(); end };
    audition[#audition+1] = { kind='button', label=function() return names.label(callout); end, action=function()
        if callout=='Magic Burst' then play_magic_burst();
        elseif callout=='Cosmic Elucidation' then play_cosmic();
        else play_sc_variant(callout); end
    end };
end
table.insert(callouts,1,{kind='button',label='All on',action=function()
    for _,name in ipairs(sc_callout_names) do SetCalloutEnabled(name,true); end; commit();
end});
table.insert(callouts,2,{kind='button',label='All off',action=function()
    for _,name in ipairs(sc_callout_names) do SetCalloutEnabled(name,false); end; commit();
end});
local setup={general[3],general[4],
    {kind='text',label='Preset controls how often eligible callouts play. Scope selects Everyone, Party/Alliance, or Self.'}};
general={
    {kind='section',label='Playback'},general[1],general[2],
    {kind='section',label='Music integration'},
    {kind='text',label='Callouts duck ZoneMusic for the recording duration. SCVoice also works on its own.'},
    {kind='section',label='Quick start'},
    {kind='text',label='Choose a preset and scope under Voice Setup, then select Callouts and Audition.'},
};
local voices = {
    {kind='text',label='Default follows Display names. English or Japanese picks that recording set for one callout. Japanese clips live in sounds\\jp\\; missing ones play in English.'},
    {kind='button',label='All Default',action=function() for _,name in ipairs(sc_callout_names) do SetCalloutVoice(name,'default'); end; commit(); end},
    {kind='button',label='All English',action=function() for _,name in ipairs(sc_callout_names) do SetCalloutVoice(name,'english'); end; commit(); end},
    {kind='button',label='All Japanese',action=function() for _,name in ipairs(sc_callout_names) do SetCalloutVoice(name,'japanese'); end; commit(); end},
};
for _, name in ipairs(sc_callout_names) do
    local callout = name;
    voices[#voices+1] = { kind='choice', label=function() return names.label(callout); end,
        options={{label='Default',value=1},{label='English',value=2},{label='Japanese',value=3}},
        get=function() return voice_choice_index(callout); end,
        set=function(i) SetCalloutVoice(callout, VOICE_CHOICES[i]); commit(); end };
end
local panel = ui.new{ title='SCVoice',description='Skillchain callouts - choose who you hear and which recordings to audition.',save=commit,
    pages={{name='General',controls=general},{name='Voice Setup',controls=setup},{name='Callouts',controls=callouts},{name='Voices',controls=voices},{name='Audition',controls=audition}},
    size={get=function()return sc_settings.ui_width or 700,sc_settings.ui_height or 560;end,set=function(w,h)sc_settings.ui_width=w;sc_settings.ui_height=h;commit();end},
    scale={get=function() return sc_settings.ui_scale; end,set=set_ui_scale},
    position={get=function() return sc_settings.ui_x,sc_settings.ui_y; end,
        set=function(x,y) sc_settings.ui_x=x;sc_settings.ui_y=y;host.save_settings();end},
};
host.on_frame(function() panel:update(); end);
host.on_command(function(sub,value)
    if (sub or ''):lower()=='names' then names.choose(value);panel:update();return;end
    sub=(sub or ''):lower();
    if sub=='textsize' then
        local current=sc_settings.ui_scale;
        set_ui_scale(value=='+' and current+10 or value=='-' and current-10 or value=='reset' and 100 or tonumber(value) or current);
    elseif sub=='close' then panel:show(false);
    elseif sub=='ui' or sub=='show' then panel:show(true);
    else panel:toggle(); end
end);

host.on_unload(function()
    panel:destroy();
    pcall(save_settings);
    pcall(function()
        for i = 1, MAX_POLYPHONY do
            winmm.send('stop scv_sc_'  .. i, nil, 0, nil);
            winmm.send('close scv_sc_' .. i, nil, 0, nil);
            winmm.send('stop scv_sfx_' .. i, nil, 0, nil);
            winmm.send('close scv_sfx_' .. i, nil, 0, nil);
        end
    end);
end);

host.on_logout(function()
    mb_cooldowns = {};
    for i = 1, MAX_POLYPHONY do
        winmm.send('close scv_sc_' .. i, nil, 0, nil);
        winmm.send('close scv_sfx_' .. i, nil, 0, nil);
    end
end);
