--[[
* xtalmaps - the game's own windows.
*
* XI has 8 window styles, each in a client file with a background and a frame. They are read from
* that file when needed. Nothing from the game comes with the addon.
--]]

local ffi   = require 'ffi';
local bit   = require 'bit';
local d3d8  = require 'd3d8';
local maps  = require 'lib.maps';
local scale = require 'lib.scale';
local push_clip = require('lib.compat').push_clip;

local skin = { FOLLOW = 0 };

local FIRST_FILE = 14;              -- styles 1 to 8 are files 14 to 21
local CONFIG_ID  = 18;              -- "Window Type" in the game's Config
local TILE, EDGE = 128, 16;
local STRETCH    = { [2] = true, [4] = true };     -- side with a gradient: stretched instead of repeated
local BRIGHT     = 58;              -- maximum average brightness of the background, so that light text stays readable

pcall(ffi.cdef, 'typedef int32_t (__cdecl* xmaps_cfg_get_t)(int32_t);');
pcall(ffi.cdef, 'typedef int32_t (__fastcall* xmaps_cfg_info_t)(int32_t, int32_t, int32_t);');

---------------------------------------------------------------------------------------------------
-- Textures
---------------------------------------------------------------------------------------------------

local loaded = { };

-- Wraps one of the game's DXT1 textures in a DDS and creates the video texture.
local function make(t, w, h)
    local bytes = w * h / 2;
    local out   = ffi.new('uint8_t[?]', 128 + bytes);
    local d     = ffi.cast('uint32_t*', out);
    d[0], d[1], d[2], d[3], d[4], d[5] = 0x20534444, 124, 0x81007, h, w, bytes;
    d[19], d[20], d[21], d[27] = 32, 0x4, 0x31545844, 0x1000;
    ffi.copy(out + 128, t + 69, bytes);
    local tex = ffi.new('IDirect3DTexture8*[1]');
    local hr  = ffi.C.D3DXCreateTextureFromFileInMemoryEx(d3d8.get_device(), out, 128 + bytes, w, h, 0, 0,
        ffi.C.D3DFMT_UNKNOWN, ffi.C.D3DPOOL_MANAGED, 0xFFFFFFFF, 0xFFFFFFFF, 0, nil, nil, tex);
    if (hr ~= 0 or tex[0] == nil) then return nil; end
    return { tex = tex[0], id = tonumber(ffi.cast('uint32_t', tex[0])) };
end

-- Average brightness, from 0 to 255, from the two colors of each block of 4x4 points.
local function brightness(t, w, h)
    local sum, n = 0, w * h / 8;
    for i = 0, n / 2 - 1 do
        for j = 0, 2, 2 do
            local at = 69 + i * 8 + j;
            local v = t[at] + t[at + 1] * 256;
            sum = sum + 0.30 * bit.rshift(v, 11) * 8 + 0.59 * bit.band(bit.rshift(v, 5), 63) * 4 + 0.11 * bit.band(v, 31) * 8;
        end
    end
    return sum / n;
end

local NAMES = { ['newtex  '] = 'bg', ['hfr1    '] = 'h', ['vfr1    '] = 'v', ['corner  '] = 'c' };

local function load(n)
    local buf, size = maps.read_file(AshitaCore:GetResourceManager():GetFilePath(FIRST_FILE + n - 1));
    if (buf == nil) then return nil; end
    local e, at = { }, 0;
    while (at + 16 <= size) do
        local v   = ffi.cast('uint32_t*', buf + at + 4)[0];
        local len = bit.band(bit.rshift(v, 7), 0x7FFFF) * 16;
        if (len == 0 or at + len > size) then break; end
        if (bit.band(v, 0x7F) == 0x20 and len > 100) then
            local t    = buf + at + 16;
            local w, h = ffi.cast('int32_t*', t + 21)[0], ffi.cast('int32_t*', t + 25)[0];
            local kind = NAMES[ffi.string(t + 9, 8)];
            if (kind ~= nil and ffi.string(t + 57, 4) == '1TXD' and w > 0 and h > 0 and w <= 2048 and h <= 2048 and len - 16 >= 69 + w * h / 2) then
                e[kind] = make(t, w, h);
                if (kind == 'bg') then e.tint = math.min(1, BRIGHT / math.max(1, brightness(t, w, h))); end
            end
        end
        at = at + len;
    end
    return e.bg ~= nil and e or nil;
end

-- The textures of style n (1 to 8), or nil when the file is no good.
function skin.get(n)
    if (n == nil or n < 1 or n > 8) then return nil; end
    if (loaded[n] == nil) then
        local ok, e = pcall(load, n);
        loaded[n] = ok and e or false;
        collectgarbage('collect');
    end
    return loaded[n] or nil;
end

function skin.release()
    for _, e in pairs(loaded) do
        for _, k in ipairs({ 'bg', 'h', 'v', 'c' }) do
            if (e and e[k] ~= nil) then e[k].tex:Release(); end
        end
    end
    loaded = { };
end

---------------------------------------------------------------------------------------------------
-- Style chosen in the game's Config
---------------------------------------------------------------------------------------------------

local reader, last, next_at = nil, 1, 0;

local function find_reader()
    local get  = ashita.memory.find('FFXiMain.dll', 0, '8B0D????????85C974??8B44240450E8????????C383C8FFC3', 0, 0);
    local info = ashita.memory.find('FFXiMain.dll', 0, '8B490485C974108B4424048D14808D04508D0481C2040033C0C20400', 0, 0);
    if (get == nil or get == 0 or info == nil or info == 0) then return false; end
    local this = ashita.memory.read_uint32(ashita.memory.read_uint32(get + 2));
    if (this == 0) then return nil; end
    -- The first option of the list can be 0 or 1: the allowed minimum tells which.
    local entry = ffi.cast('xmaps_cfg_info_t', info)(this, 0, CONFIG_ID);
    if (entry == 0) then return false; end
    local low = ffi.cast('int32_t*', entry)[6];
    get = ffi.cast('xmaps_cfg_get_t', get);
    return function () return get(CONFIG_ID) - low + 1; end
end

function skin.game_type()
    if (os.clock() < next_at) then return last; end
    next_at = os.clock() + 1;
    if (reader == nil) then
        local ok, r = pcall(find_reader);
        if (ok) then reader = r; else reader = false; end
    end
    if (reader) then
        local n = reader();
        if (n >= 1 and n <= 8) then last = n; end
    end
    return last;
end

---------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------

local function color(k, a)
    local v = math.floor(255 * k + 0.5);
    return math.floor(255 * a + 0.5) * 0x1000000 + v * 0x10101;
end

local UV0, UV1 = { 0, 0 }, { 1, 1 };

-- Draws on whole screen points: the game's textures are small and would blur.
function skin.window(dl, n, x, y, w, h, alpha, dark)
    local e = skin.get(n);
    if (e == nil) then return false; end
    local o, k = dl.o, scale.k;
    local m    = math.max(1, math.floor(k + 0.5));
    local x1, y1 = math.floor(x * k + 0.5), math.floor(y * k + 0.5);
    local x2, y2 = math.floor((x + w) * k + 0.5), math.floor((y + h) * k + 0.5);
    local col, step, inset = color(e.tint * (dark or 1), alpha), TILE * m, 3 * m;

    push_clip(o, { x1 + inset, y1 + inset }, { x2 - inset, y2 - inset }, false);
    for ty = y1, y2, step do
        for tx = x1, x2, step do
            o:AddImage(e.bg.id, { tx, ty }, { tx + step, ty + step }, UV0, UV1, col);
        end
    end
    o:PopClipRect();
    if (e.h == nil or e.v == nil or e.c == nil) then return true; end

    local white, s = 0xFFFFFFFF, EDGE * m;
    push_clip(o, { x1 + s, y1 }, { x2 - s, y2 }, false);
    for tx = x1 + s, x2 - s, s * 2 do
        o:AddImage(e.h.id, { tx, y1 }, { tx + s * 2, y1 + s }, { 0, 0 }, { 1, 0.5 }, white);
        o:AddImage(e.h.id, { tx, y2 - s }, { tx + s * 2, y2 }, { 0, 0.5 }, { 1, 1 }, white);
    end
    o:PopClipRect();
    push_clip(o, { x1, y1 + s }, { x2, y2 - s }, false);
    local len = STRETCH[n] and math.max(1, y2 - y1 - s * 2) or s * 2;
    for ty = y1 + s, y2 - s - 1, len do
        o:AddImage(e.v.id, { x1, ty }, { x1 + s, ty + len }, { 0, 0 }, { 0.5, 1 }, white);
        o:AddImage(e.v.id, { x2 - s, ty }, { x2, ty + len }, { 0.5, 0 }, { 1, 1 }, white);
    end
    o:PopClipRect();
    push_clip(o, { x1, y1 }, { x2, y2 }, false);
    o:AddImage(e.c.id, { x1, y1 }, { x1 + s, y1 + s }, { 0, 0 }, { 0.5, 0.5 }, white);
    o:AddImage(e.c.id, { x2 - s, y1 }, { x2, y1 + s }, { 0.5, 0 }, { 1, 0.5 }, white);
    o:AddImage(e.c.id, { x1, y2 - s }, { x1 + s, y2 }, { 0, 0.5 }, { 0.5, 1 }, white);
    o:AddImage(e.c.id, { x2 - s, y2 - s }, { x2, y2 }, { 0.5, 0.5 }, { 1, 1 }, white);
    o:PopClipRect();
    return true;
end

return skin;
