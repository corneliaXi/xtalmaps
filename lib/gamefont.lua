--[[
* xtalmaps - the game's own font.
*
* The XI chat letters are 16x16 drawings in a client file. This module reads that file, follows the
* outline of each letter and builds a TrueType font out of them. ImGui can then use the game's font like
* any other, sharp at any scale. Nothing from the game comes with the addon.
--]]

local ffi  = require 'ffi';
local bit  = require 'bit';
local maps = require 'lib.maps';

local gf = { };

local FILE   = 39542;               -- texture "font    moji": 64 letters per row, starting at the space
local FIRST, LAST = 32, 126;
local UNIT   = 64;                  -- font units per point of the drawing
local FINE   = 3;                   -- subdivisions of each point when following the outline
local LEVEL  = 0.42;                -- how much ink counts as inside the letter
local BASE   = 13;                  -- baseline, in points from the top

---------------------------------------------------------------------------------------------------
-- Letter drawings
---------------------------------------------------------------------------------------------------

local function find_texture(buf, size)
    local at = 0;
    while (at + 16 <= size) do
        local v   = ffi.cast('uint32_t*', buf + at + 4)[0];
        local len = bit.band(bit.rshift(v, 7), 0x7FFFF) * 16;
        if (len == 0) then return nil; end
        if (bit.band(v, 0x7F) == 0x20 and at + len <= size and ffi.string(buf + at + 17, 16) == 'font    moji    ') then
            return buf + at + 16, len - 16;
        end
        at = at + len;
    end
    return nil;
end

-- Returns ink(x, y), from 0 to 1, and how many points each letter is wide.
local function open_sheet(path)
    local buf, size = maps.read_file(path);
    if (buf == nil) then return nil; end
    local t, len = find_texture(buf, size);
    if (t == nil) then return nil; end
    local w, h = ffi.cast('int32_t*', t + 21)[0], ffi.cast('int32_t*', t + 25)[0];
    if (ffi.string(t + 57, 4) ~= '3TXD' or w < 1024 or w % 64 ~= 0 or len < 69 + w * h) then return nil; end
    local px, cell = t + 69, w / 64;
    local function green(v) return bit.band(bit.rshift(v, 5), 63) / 63; end
    -- The letter is white with a black outline: only the light part is ink.
    return function (x, y)
        local at   = (math.floor(y / 4) * (w / 4) + math.floor(x / 4)) * 16;
        local b    = px[at + (y % 4) * 2 + math.floor((x % 4) / 2)];
        local a, c = green(px[at + 8] + px[at + 9] * 256), green(px[at + 10] + px[at + 11] * 256);
        local k    = bit.band(bit.rshift(px[at + 12 + y % 4], (x % 4) * 2), 3);
        local lum  = k == 0 and a or (k == 1 and c or (k == 2 and (2 * a + c) / 3 or (a + 2 * c) / 3));
        return lum * (x % 2 == 0 and b % 16 or bit.rshift(b, 4)) / 15;
    end, cell, buf;
end

---------------------------------------------------------------------------------------------------
-- Outline
---------------------------------------------------------------------------------------------------

local function cubic(a, b, c, d, t)
    return b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)));
end

-- Sides of each case (bit 1: top left corner, 2: top right, 4: bottom right, 8: bottom
-- left). Sides: 1 top, 2 right, 3 bottom, 4 left. The ink is always on the same side.
local CASES = {
    [1] = { 4, 1 }, [2] = { 1, 2 }, [3] = { 4, 2 }, [4] = { 2, 3 }, [6] = { 1, 3 }, [7] = { 4, 3 }, [8] = { 3, 4 },
    [9] = { 3, 1 }, [11] = { 3, 2 }, [12] = { 2, 4 }, [13] = { 2, 1 }, [14] = { 1, 4 },
};

local function outline(ink, cell, ox, oy)
    local pad  = 2;
    local n    = (cell + pad * 2) * FINE;
    local grid = { };
    local function at(x, y)
        if (x < 0 or y < 0 or x >= cell or y >= cell) then return 0; end
        return ink(ox + x, oy + y);
    end
    -- Enlarges the drawing with a smooth curve.
    local rows = { };
    for y = -pad - 2, cell + pad + 2 do
        local r = { };
        for i = 0, n do
            local fx = i / FINE - pad;
            local x  = math.floor(fx);
            r[i] = cubic(at(x - 1, y), at(x, y), at(x + 1, y), at(x + 2, y), fx - x);
        end
        rows[y] = r;
    end
    for j = 0, n do
        local fy = j / FINE - pad;
        local y  = math.floor(fy);
        local a, b, c, d, g = rows[y - 1], rows[y], rows[y + 1], rows[y + 2], { };
        for i = 0, n do g[i] = cubic(a[i], b[i], c[i], d[i], fy - y) - LEVEL; end
        grid[j] = g;
    end

    local pts, nxt = { }, { };
    local function cross(side, i, j)
        local x1, y1, x2, y2, key;
        if (side == 1) then x1, y1, x2, y2, key = i, j, i + 1, j, (j * 1000 + i) * 2;
        elseif (side == 3) then x1, y1, x2, y2, key = i, j + 1, i + 1, j + 1, ((j + 1) * 1000 + i) * 2;
        elseif (side == 4) then x1, y1, x2, y2, key = i, j, i, j + 1, (j * 1000 + i) * 2 + 1;
        else x1, y1, x2, y2, key = i + 1, j, i + 1, j + 1, (j * 1000 + i + 1) * 2 + 1; end
        if (pts[key] == nil) then
            local a, b = grid[y1][x1], grid[y2][x2];
            local t = a / (a - b);
            pts[key] = { (x1 + (x2 - x1) * t) / FINE - pad + 0.5, (y1 + (y2 - y1) * t) / FINE - pad + 0.5 };
        end
        return key;
    end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local a, b, c, d = grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i];
            local case = (a > 0 and 1 or 0) + (b > 0 and 2 or 0) + (c > 0 and 4 or 0) + (d > 0 and 8 or 0);
            if (case == 5 or case == 10) then
                local joined = a + b + c + d > 0;
                local s;
                if (case == 5) then s = joined and { 4, 3, 2, 1 } or { 4, 1, 2, 3 };
                else s = joined and { 1, 4, 3, 2 } or { 1, 2, 3, 4 }; end
                nxt[cross(s[1], i, j)] = cross(s[2], i, j);
                nxt[cross(s[3], i, j)] = cross(s[4], i, j);
            elseif (CASES[case] ~= nil) then
                nxt[cross(CASES[case][1], i, j)] = cross(CASES[case][2], i, j);
            end
        end
    end

    local loops, used = { }, { };
    for start in pairs(nxt) do
        if (not used[start]) then
            local loop, k = { }, start;
            while (k ~= nil and not used[k]) do
                used[k] = true;
                loop[#loop + 1] = pts[k];
                k = nxt[k];
            end
            -- Removes the points that barely change the line.
            local keep = { };
            for i, p in ipairs(loop) do
                local a, b = keep[#keep] or loop[#loop], loop[i % #loop + 1];
                local dx, dy = b[1] - a[1], b[2] - a[2];
                local len = math.sqrt(dx * dx + dy * dy);
                if (len < 1e-6 or math.abs(dx * (p[2] - a[2]) - dy * (p[1] - a[1])) / len > 0.03 or len > 4) then keep[#keep + 1] = p; end
            end
            if (#keep >= 3) then loops[#loops + 1] = keep; end
        end
    end
    return loops;
end

---------------------------------------------------------------------------------------------------
-- TrueType file
---------------------------------------------------------------------------------------------------

local function u16(v) v = math.floor(v) % 65536; return string.char(math.floor(v / 256), v % 256); end
local function u32(v) return u16(math.floor(v / 65536)) .. u16(v % 65536); end
local function round(v) return math.floor(v + 0.5); end

local function glyph_data(loops, shift, scale)
    if (#loops == 0) then return '', 0, 0; end
    local ends, xs, ys, flags = { }, { }, { }, { };
    local x0, y0, x1, y1, px, py, n = 1e9, 1e9, -1e9, -1e9, 0, 0, 0;
    for _, loop in ipairs(loops) do
        for _, p in ipairs(loop) do
            local x, y = round((p[1] * scale + shift) * UNIT), round((BASE - p[2] * scale) * UNIT);
            xs[#xs + 1], ys[#ys + 1], flags[#flags + 1] = u16(x - px), u16(y - py), '\1';
            x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y);
            px, py, n = x, y, n + 1;
        end
        ends[#ends + 1] = u16(n - 1);
    end
    local s = u16(#loops) .. u16(x0) .. u16(y0) .. u16(x1) .. u16(y1) .. table.concat(ends) .. u16(0)
        .. table.concat(flags) .. table.concat(xs) .. table.concat(ys);
    return s .. ('\0'):rep(-#s % 4), x0, n;
end

-- Builds the font from the game's file. Returns the contents of the .ttf, or nil.
function gf.build(path)
    local ink, cell, keep = open_sheet(path);
    if (ink == nil) then return nil; end
    local scale = 16 / cell;

    local shapes, digit = { }, 0;
    for code = FIRST, LAST do
        local i = code - FIRST;
        local loops = outline(ink, cell, (i % 64) * cell, math.floor(i / 64) * cell);
        local a, b = 1e9, -1e9;
        for _, l in ipairs(loops) do
            for _, p in ipairs(l) do a, b = math.min(a, p[1] * scale), math.max(b, p[1] * scale); end
        end
        local g = { loops = loops, a = a, w = b - a };
        if (#loops == 0) then g.a, g.w = 0, 3; end
        if (code >= 48 and code <= 57) then digit = math.max(digit, g.w); end
        shapes[#shapes + 1] = g;
    end
    keep = nil;

    local glyf, loca, hmtx, at, maxp_n, maxp_c = { '' }, { u32(0), u32(0) }, { u16(8 * UNIT) .. u16(0) }, 0, 0, 0;
    for i, g in ipairs(shapes) do
        local code  = FIRST + i - 1;
        -- Digits share one width, so that prices line up.
        local width = code >= 48 and code <= 57 and digit or g.w;
        local data, left, n = glyph_data(g.loops, 0.7 - g.a + (width - g.w) / 2, scale);
        glyf[#glyf + 1], at = data, at + #data;
        loca[#loca + 1] = u32(at);
        hmtx[#hmtx + 1] = u16(round((width + 1.4) * UNIT)) .. u16(left);
        maxp_n, maxp_c = math.max(maxp_n, n), math.max(maxp_c, #g.loops);
    end

    local count = #shapes + 1;
    local em, up, down = 16 * UNIT, BASE * UNIT, -(16 - BASE) * UNIT;
    local name = 'FFXI';
    local tables = {
        { 'OS/2', u16(3) .. u16(8 * UNIT) .. u16(400) .. u16(5) .. u16(0) .. u16(0):rep(11) .. ('\0'):rep(10) .. u32(0):rep(4) .. 'NONE'
            .. u16(64) .. u16(FIRST) .. u16(LAST) .. u16(up) .. u16(down) .. u16(0) .. u16(up) .. u16(-down) .. u32(1) .. u32(0)
            .. u16(8 * UNIT) .. u16(11 * UNIT) .. u16(0) .. u16(32) .. u16(1) },
        { 'cmap', u16(0) .. u16(1) .. u16(3) .. u16(1) .. u32(12) .. u16(4) .. u16(32) .. u16(0) .. u16(4) .. u16(4) .. u16(1) .. u16(0)
            .. u16(LAST) .. u16(0xFFFF) .. u16(0) .. u16(FIRST) .. u16(0xFFFF) .. u16(1 - FIRST) .. u16(1) .. u16(0) .. u16(0) },
        { 'glyf', table.concat(glyf) },
        { 'head', u32(0x10000) .. u32(0x10000) .. u32(0) .. u32(0x5F0F3CF5) .. u16(3) .. u16(em) .. u32(0):rep(4)
            .. u16(0) .. u16(down) .. u16(em) .. u16(up) .. u16(0) .. u16(8) .. u16(2) .. u16(1) .. u16(0) },
        { 'hhea', u32(0x10000) .. u16(up) .. u16(down) .. u16(0) .. u16(em) .. u16(0) .. u16(0) .. u16(em) .. u16(1) .. u16(0):rep(6)
            .. u16(0) .. u16(count) },
        { 'hmtx', table.concat(hmtx) },
        { 'loca', table.concat(loca) },
        { 'maxp', u32(0x10000) .. u16(count) .. u16(maxp_n) .. u16(maxp_c) .. u16(0) .. u16(0) .. u16(2) .. u16(0):rep(8) },
        { 'name', u16(0) .. u16(2) .. u16(30) .. u16(3) .. u16(1) .. u16(0x409) .. u16(1) .. u16(#name * 2) .. u16(0)
            .. u16(3) .. u16(1) .. u16(0x409) .. u16(4) .. u16(#name * 2) .. u16(0) .. name:gsub('.', '\0%0') },
        { 'post', u32(0x30000) .. u32(0) .. u16(0) .. u16(0) .. u32(0):rep(5) },
    };
    local head = { u32(0x10000), u16(#tables), u16(128), u16(3), u16(#tables * 16 - 128) };
    local body, off = { }, 12 + #tables * 16;
    for _, t in ipairs(tables) do
        head[#head + 1] = t[1] .. u32(0) .. u32(off) .. u32(#t[2]);
        local data = t[2] .. ('\0'):rep(-#t[2] % 4);
        body[#body + 1], off = data, off + #data;
    end
    return table.concat(head) .. table.concat(body);
end

function gf.path()
    return AshitaCore:GetResourceManager():GetFilePath(FILE);
end

return gf;
