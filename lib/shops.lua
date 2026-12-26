--[[
* xtalmaps - what each vendor sells.
*
* Items and prices come from data/shops.lua and are approximate. Nothing is read from the game's shops: only
* the name, icon and description of each item come from the client files, through Ashita.
--]]

local ffi  = require 'ffi';
local bit  = require 'bit';
local d3d8 = require 'd3d8';
local DATA = require 'data.shops';
local NPCS = require 'data.npcs';

local shops = { all = { }, by_zone = { } };

local ICONS_MAX, ICONS_FRAME = 200, 6;
local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };
local ELEMENTS = { 'Fire', 'Ice', 'Wind', 'Earth', 'Lightning', 'Water', 'Light', 'Dark' };

-- Matches each vendor with its point on the map.
for z, list in pairs(NPCS) do
    for _, n in ipairs(list) do
        local v = DATA.npc[z] and DATA.npc[z][n[4]];
        if (v ~= nil and not (shops.by_zone[z] and shops.by_zone[z][n[4]])) then
            local s = { z = z, npc = n, name = n[4], stock = DATA.stock[v[1]], kind = v[2], note = v[3], unit = v[4] or 'gil' };
            shops.by_zone[z] = shops.by_zone[z] or { };
            shops.by_zone[z][n[4]] = s;
            shops.all[#shops.all + 1] = s;
        end
    end
end

function shops.get(zone, name)
    return shops.by_zone[zone] and shops.by_zone[zone][name] or nil;
end

---------------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------------

local info = { };

-- The client texts are in Shift-JIS, with their own symbols for the elements.
local function clean(text)
    text = text:gsub('\239([\31-\38])', function (e) return ELEMENTS[e:byte() - 30] .. ' '; end);
    text = text:gsub('\129\69', '- '):gsub('\129\64', ' '):gsub('[\128-\255].?', '');
    return text;
end

function shops.item(id)
    local e = info[id];
    if (e ~= nil) then return e; end
    e = { name = ('Item %d'):format(id), desc = '', level = 0, jobs = '' };
    local it = AshitaCore:GetResourceManager():GetItemById(id);
    if (it ~= nil) then
        local name, desc = it.Name[1], it.Description[1];
        if (name ~= nil and name ~= '') then e.name = clean(name); end
        if (desc ~= nil) then e.desc = clean(desc); end
        e.level = it.Level or 0;
        if (e.level > 0) then
            local t = { };
            for i, j in ipairs(JOBS) do
                if (bit.band(it.Jobs, bit.lshift(1, i)) ~= 0) then t[#t + 1] = j; end
            end
            e.jobs = #t == #JOBS and 'All jobs' or table.concat(t, ' ');
        end
    end
    info[id] = e;
    return e;
end

local icons, count, clock, budget = { }, 0, 0, 0;

-- Call once per frame: loads a few icons at a time, so the game does not stutter.
function shops.frame() clock, budget = clock + 1, ICONS_FRAME; end

local function drop_oldest()
    local old;
    for id, e in pairs(icons) do
        if (old == nil or e.at < icons[old].at) then old = id; end
    end
    if (icons[old].tex ~= nil) then icons[old].tex:Release(); end
    icons[old], count = nil, count - 1;
end

local function load_icon(id)
    local it = AshitaCore:GetResourceManager():GetItemById(id);
    if (it == nil or it.ImageSize == 0) then return nil; end
    local tex = ffi.new('IDirect3DTexture8*[1]');
    local hr = ffi.C.D3DXCreateTextureFromFileInMemoryEx(d3d8.get_device(), it.Bitmap, it.ImageSize, 0xFFFFFFFF, 0xFFFFFFFF, 1, 0,
        ffi.C.D3DFMT_A8R8G8B8, ffi.C.D3DPOOL_MANAGED, 0xFFFFFFFF, 0xFFFFFFFF, 0xFF000000, nil, nil, tex);
    if (hr ~= 0 or tex[0] == nil) then return nil; end
    return tex[0];
end

function shops.icon(id)
    local e = icons[id];
    if (e == nil) then
        if (budget <= 0) then return nil; end
        budget = budget - 1;
        if (count >= ICONS_MAX) then drop_oldest(); end
        local ok, tex = pcall(load_icon, id);
        e = { };
        if (ok and tex ~= nil) then
            e.tex, e.id = tex, tonumber(ffi.cast('uint32_t', tex));
        end
        icons[id], count = e, count + 1;
    end
    e.at = clock;
    return e.id;
end

function shops.release()
    for _, e in pairs(icons) do
        if (e.tex ~= nil) then e.tex:Release(); end
    end
    icons, count = { }, 0;
end

---------------------------------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------------------------------

local function number(n)
    local s = tostring(n):reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (s:gsub('^,', ''));
end

-- Price of a stock line. "~" when it changes with the guild's stock.
function shops.price(s, row)
    return (type(row[3]) == 'number' and '~' or '') .. number(row[2]) .. ' ' .. s.unit;
end

-- Condition for the item to be in the shop, or nil.
function shops.condition(row)
    local e = row[3];
    if (e == nil) then return nil; end
    if (type(e) == 'number') then
        if (row[4]) then return 'Only in stock when players sell it to the guild'; end
        return ('Up to %s gil when the guild is low on stock'):format(number(e));
    end
    if (e == 'c1') then return 'Only for citizens, with the nation ranked 1st in Conquest'; end
    if (e == 'c2') then return 'Only with the nation ranked 1st or 2nd in Conquest'; end
    if (e == 'a') then return 'Only while Aht Urhgan holds the Astral Candescence'; end
    if (e == 'v') then return 'Not always in stock'; end
    local k, rest = e:sub(1, 1), e:sub(2);
    if (k == 'g') then return 'Guild rank: ' .. rest; end
    if (k == 'k') then return 'Key item: ' .. rest; end
    if (k == 'j') then return 'Requires ' .. rest:gsub(' ', ' level '); end
    return nil;
end

---------------------------------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------------------------------

local function plain(s) return (s:lower():gsub("[^%w#]", '')); end

local index;
local function build()
    index = { };
    for _, s in ipairs(shops.all) do
        s.plain = plain(s.name);
        for i, row in ipairs(s.stock) do
            local name = shops.item(row[1]).name;
            index[#index + 1] = { s = s, row = row, at = i, name = name, plain = plain(name) };
        end
    end
    table.sort(index, function (a, b)
        if (a.name ~= b.name) then return a.name < b.name; end
        if (a.row[2] ~= b.row[2]) then return a.row[2] < b.row[2]; end
        if (a.s.z ~= b.s.z) then return a.s.z < b.s.z; end
        if (a.s.name ~= b.s.name) then return a.s.name < b.s.name; end
        return a.at < b.at;
    end);
end

-- Items with this text, the ones that start with it first. And the vendors with this name.
function shops.search(text, zone)
    if (index == nil) then build(); end
    local want = plain(text);
    local first, rest, who = { }, { }, { };
    for _, e in ipairs(index) do
        if (zone == nil or e.s.z == zone) then
            local at = e.plain:find(want, 1, true);
            if (at == 1) then first[#first + 1] = e; elseif (at ~= nil) then rest[#rest + 1] = e; end
        end
    end
    for _, s in ipairs(shops.all) do
        if ((zone == nil or s.z == zone) and s.plain:find(want, 1, true)) then who[#who + 1] = { s = s }; end
    end
    for _, e in ipairs(rest) do first[#first + 1] = e; end
    for _, e in ipairs(who) do first[#first + 1] = e; end
    return first;
end

return shops;
