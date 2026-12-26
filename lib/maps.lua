--[[
* xtalmaps - reads the game's own maps.
*
* The maps open from the same files the game uses, so a map pack installed
* with XIPivot shows up here by itself.
--]]

local ffi   = require 'ffi';
local bit   = require 'bit';
local d3d8  = require 'd3d8';

pcall(ffi.cdef, [[ typedef struct xmaps_FILE xmaps_FILE; ]]);
pcall(ffi.cdef, [[ int fopen_s(void** pFile, const char* filename, const char* mode); ]]);
pcall(ffi.cdef, [[ int fclose(void* stream); ]]);
pcall(ffi.cdef, [[ int fseek(void* stream, long offset, int origin); ]]);
pcall(ffi.cdef, [[ long ftell(void* stream); ]]);
pcall(ffi.cdef, [[ size_t fread(void* ptr, size_t size, size_t count, void* stream); ]]);

local maps = {
    zones   = { },      -- [zone] = { map, map, ... }
    source  = 'nenhuma',
};

local SIZE          = 512;                      -- map coordinates are in a 512 frame
local CACHE_MAX     = 3;                        -- each large texture takes about 20 MB
local DAT_BASE      = { [0] = 5312, [1] = 53295, [2] = 54295 };
local TABLE_SIG     = '8A0D????????5333C05684C95774??8A5424188B7424148B7C2410B9';
local FLOOR_SIG     = '8B542408568D4424108BF18B4C2410508B44240C';
local FLOOR_THIS    = '8B7424148B4424108B7C240C8B0D';

-- Floors repeated in the game's table.
local SKIP = {
    [191] = { [0] = true },
    [205] = { [1015] = true, [1016] = true, [18] = true },
    [226] = { [0] = true },
    [242] = { [0] = true },
};

local device, floor_fn, floor_ptr;
local cache, cache_n, tick = { }, 0, 0;

---------------------------------------------------------------------------------------------------
-- Map table
---------------------------------------------------------------------------------------------------

local function add_map(zones, zone, floor, flags, scale, dat, ox, oy)
    local base = DAT_BASE[bit.band(flags, 0x0F)];
    if (base == nil or scale == 0 or zone == 0) then return 0; end
    if (SKIP[zone] and SKIP[zone][floor]) then return 0; end

    local list = zones[zone];
    if (list == nil) then list = { }; zones[zone] = list; end
    for _, m in ipairs(list) do
        if (m.floor == floor) then return 0; end
    end
    list[#list + 1] = { zone = zone, floor = floor, scale = scale, file = base + dat, ox = ox, oy = oy };
    return 1;
end

local function read_from_memory()
    local at = ashita.memory.find('FFXiMain.dll', 0, TABLE_SIG, 0, 0);
    if (at == nil or at == 0) then return nil; end
    local ptr = ashita.memory.read_uint32(at + 0x1C);
    if (ptr == nil or ptr == 0) then return nil; end

    local zones, count = { }, 0;
    for i = 0, 2047 do
        local p    = ptr + i * 14;
        local zone = ashita.memory.read_uint16(p);
        if (zone > 400) then break; end
        count = count + add_map(zones, zone,
            ashita.memory.read_uint8(p + 0x02), ashita.memory.read_uint8(p + 0x04),
            ashita.memory.read_int8(p + 0x05), ashita.memory.read_uint16(p + 0x08),
            ashita.memory.read_int16(p + 0x0A), ashita.memory.read_int16(p + 0x0C));
    end

    -- A strange reading must not become a wrong map on screen.
    if (count < 400 or zones[230] == nil or zones[102] == nil) then return nil; end
    return zones;
end

local function read_from_file()
    local zones = { };
    for _, m in ipairs(require('data.maptable')) do
        add_map(zones, m[1], m[2], m[3], m[4], m[5], m[6], m[7]);
    end
    return zones;
end

function maps.init()
    local ok, zones = pcall(read_from_memory);
    if (ok and zones ~= nil) then
        maps.zones, maps.source = zones, 'jogo';
    else
        maps.zones, maps.source = read_from_file(), 'arquivo';
    end

    pcall(function ()
        local fn  = ashita.memory.find('FFXiMain.dll', 0, FLOOR_SIG, 0, 0);
        local ptr = ashita.memory.find('FFXiMain.dll', 0, FLOOR_THIS, 0x0E, 0);
        if (fn ~= nil and fn ~= 0 and ptr ~= nil and ptr ~= 0) then
            floor_fn  = ffi.cast('int32_t(__thiscall*)(uint32_t, float, float, float)', fn);
            floor_ptr = ptr;
        end
    end);
end

function maps.get(zone, floor)
    local list = maps.zones[zone];
    if (list == nil) then return nil; end
    for _, m in ipairs(list) do
        if (m.floor == floor) then return m; end
    end
    return list[1];
end

-- Floor the character is on (only valid for the current zone).
function maps.player_floor(x, y, h)
    if (floor_fn == nil) then return nil; end
    local a = ashita.memory.read_uint32(floor_ptr);
    if (a == nil or a == 0) then return nil; end
    local this = ashita.memory.read_uint32(a);
    if (this == nil or this == 0) then return nil; end
    local ok, f = pcall(floor_fn, this, x, h, y);
    return ok and tonumber(f) or nil;
end

---------------------------------------------------------------------------------------------------
-- Coordinates
---------------------------------------------------------------------------------------------------

function maps.project(m, x, y)
    return x * m.scale / 5 - m.ox, -y * m.scale / 5 - m.oy;
end

-- Map grid square, such as "H-8".
function maps.grid(px, py)
    local c, r = math.floor((px + 16) / 32), math.floor((py + 16) / 32);
    if (c < 1 or c > 15 or r < 1 or r > 15) then return nil; end
    return ('%s-%d'):format(string.char(64 + c), r);
end

---------------------------------------------------------------------------------------------------
-- Map image
---------------------------------------------------------------------------------------------------

local function read_file(path)
    local fp = ffi.new('void*[1]');
    if (ffi.C.fopen_s(fp, path, 'rb') ~= 0 or fp[0] == nil) then return nil; end
    ffi.C.fseek(fp[0], 0, 2);
    local size = tonumber(ffi.C.ftell(fp[0]));
    ffi.C.fseek(fp[0], 0, 0);
    if (size < 0x100 or size > 64 * 1024 * 1024) then ffi.C.fclose(fp[0]); return nil; end
    local buf = ffi.new('uint8_t[?]', size);
    local got = tonumber(ffi.C.fread(buf, 1, size, fp[0]));
    ffi.C.fclose(fp[0]);
    if (got ~= size) then return nil; end
    return buf, size;
end

maps.read_file = read_file;

local function dds(w, h, bytes, dxt)
    local out = ffi.new('uint8_t[?]', 128 + bytes);
    local d   = ffi.cast('uint32_t*', out);
    d[0], d[1]      = 0x20534444, 124;          -- "DDS "
    d[2]            = dxt and 0x81007 or 0x100F;
    d[3], d[4]      = h, w;
    d[5]            = dxt and bytes or w * 4;
    d[19]           = 32;
    if (dxt) then
        d[20], d[21] = 0x4, 0x33545844;         -- "DXT3"
    else
        d[20], d[22] = 0x41, 32;
        d[23], d[24], d[25], d[26] = 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000;
    end
    d[27] = 0x1000;
    return out, out + 128;
end

-- Turns the DAT into a DDS in memory. The game stores "opaque" as half
-- alpha (0x80); here that becomes fully opaque.
function maps.decode(buf, size)
    if (size < 0x41 + 52) then return nil, 'file is too small'; end
    local hdr       = ffi.cast('uint8_t*', buf) + 0x41;
    local d         = ffi.cast('int32_t*', hdr);
    local w, h      = d[1], d[2];
    local kind      = ffi.cast('uint32_t*', hdr)[10];
    if (w < 64 or h < 64 or w > 4096 or h > 4096) then return nil, 'unexpected size'; end

    if (kind == 0x44585433) then
        local bytes = w * h;
        if (size < 0x41 + 52 + bytes) then return nil, 'file is incomplete'; end
        local out, px = dds(w, h, bytes, true);
        ffi.copy(px, hdr + 52, bytes);
        local top = 0;
        for i = 0, bytes - 16, 16 do
            for j = i, i + 7 do
                local a, b = px[j] % 16, bit.rshift(px[j], 4);
                if (a > top) then top = a; end
                if (b > top) then top = b; end
            end
            if (top > 8) then break; end
        end
        if (top <= 8) then
            local lut = ffi.new('uint8_t[256]');
            for v = 0, 255 do
                lut[v] = math.min(15, (v % 16) * 2 + 1) + 16 * math.min(15, bit.rshift(v, 4) * 2 + 1);
            end
            for i = 0, bytes - 16, 16 do
                for j = i, i + 7 do px[j] = lut[px[j]]; end
            end
        end
        return out, 128 + bytes, w, h;
    end

    if (kind == 0x0A) then
        if (size < 0x41 + 44 + 1024 + w * h) then return nil, 'file is incomplete'; end
        local pal = ffi.new('uint32_t[256]');
        ffi.copy(pal, hdr + 44, 1024);
        for i = 0, 255 do
            local a = math.min(255, bit.rshift(pal[i], 24) * 2);
            pal[i] = bit.bor(bit.band(pal[i], 0x00FFFFFF), bit.lshift(a, 24));
        end
        local out, raw = dds(w, h, w * h * 4, false);
        local px, src  = ffi.cast('uint32_t*', raw), hdr + 44 + 1024;
        for y = 0, h - 1 do
            local to, from = y * w, (h - 1 - y) * w;
            for x = 0, w - 1 do px[to + x] = pal[src[from + x]]; end
        end
        return out, 128 + w * h * 4, w, h;
    end

    return nil, ('unknown format (0x%X)'):format(kind);
end

local function load_texture(m)
    local path = AshitaCore:GetResourceManager():GetFilePath(m.file);
    if (path == nil or path == '') then return nil, 'map file not found'; end
    local buf, size = read_file(path);
    if (buf == nil) then return nil, 'could not open the map file'; end
    local out, bytes, w, h = maps.decode(buf, size);
    if (out == nil) then return nil, bytes; end

    device = device or d3d8.get_device();
    local tex = ffi.new('IDirect3DTexture8*[1]');
    -- Smaller levels (mipmaps) keep the map sharp when zoomed out.
    local hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(device, out, bytes, w, h, 0, 0,
        ffi.C.D3DFMT_UNKNOWN, ffi.C.D3DPOOL_MANAGED, 0xFFFFFFFF, 0xFFFFFFFF, 0, nil, nil, tex);
    if (hr ~= 0 or tex[0] == nil) then return nil, 'the video device rejected the map image'; end
    return tex[0];
end

-- Returns the texture address for ImGui, or nil and the reason.
function maps.texture(m)
    tick = tick + 1;
    local e = cache[m.file];
    if (e == nil) then
        if (cache_n >= CACHE_MAX) then
            local oldest;
            for k, v in pairs(cache) do
                if (oldest == nil or v.tick < cache[oldest].tick) then oldest = k; end
            end
            if (cache[oldest].tex ~= nil) then cache[oldest].tex:Release(); end
            cache[oldest], cache_n = nil, cache_n - 1;
        end
        local ok, tex, err = pcall(load_texture, m);
        e = { };
        if (ok and tex ~= nil) then
            e.tex = tex;
            e.id  = tonumber(ffi.cast('uint32_t', tex));
        else
            e.err = ok and err or tostring(tex);
        end
        cache[m.file], cache_n = e, cache_n + 1;
        collectgarbage('collect');      -- release the image copy left in memory right away
    end
    e.tick = tick;
    return e.id, e.err;
end

function maps.release()
    for _, e in pairs(cache) do
        if (e.tex ~= nil) then e.tex:Release(); end
    end
    cache, cache_n = { }, 0;
end

return maps;
