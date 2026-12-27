--[[
* xtalmaps - GPS: finds paths between zones.
*
* The points of a path are zone exits, boats and the teleports already unlocked.
* Paths that depend on a teleport not unlocked yet come after, marked in r.lock.
* Inside a zone the distance is a straight line, so the time is an estimate and
* the drawn line does not go around walls.
--]]

local maps   = require 'lib.maps';
local travel = require 'lib.travel';
local EXITS  = require 'data.exits';
local BOATS  = require 'data.boats';

local route = { };

local SPEED   = 5 / 1.3;    -- steps per second, with some slack for turns
local ZONING  = 15;         -- seconds to change zones
local WARP    = 25;         -- menu + teleport loading
local BOAT    = 900;        -- waiting + trip
local HASSLE  = 40;         -- each teleport has to save more than this; not part of the time shown
local LOCKED  = 300;        -- weight of each teleport to unlock: prefers the path that asks for fewer
local PORTAL  = 5000;       -- weight of each portal that needs story progress: only when nothing else gets there
local UNKNOWN = 60;         -- when the arrival position is not known

-- Areas the game only opens with story progress or an expansion.
local NEEDS = { };
local function needs(text, zones) for _, z in ipairs(zones) do NEEDS[z] = text; end end
needs('Zilart missions (sky access)', { 130, 177, 178 });
needs('Promathia missions', { 24, 25, 26, 27, 28, 29, 30, 32, 33, 34, 35, 9, 16, 18, 20, 22 });
needs('Aht Urhgan access', { 48, 50, 51, 52, 53, 54, 61, 62, 65, 68, 72, 79 });
needs('Adoulin access', { 256, 257, 258, 260, 261, 262, 263, 265, 266, 267, 268, 269, 270, 272, 273, 274, 276, 281 });
needs('Rhapsodies missions (Song of Hope)', { 291 });
needs('Rhapsodies missions', { 288, 289 });

-- Dungeons have corridors and doors: they count as a longer walk than open field.
local DUNGEON = { };
for z = 140, 213 do DUNGEON[z] = true; end
for _, z in ipairs({ 9, 11, 12, 16, 18, 20, 22, 27, 28, 62, 65, 68, 72, 85, 92, 99, 129, 138, 258, 268, 269, 270, 272, 273, 274, 276 }) do DUNGEON[z] = true; end

local exits_of, boats_of, origins_of = { }, { }, { };
local function push(t, k, v) t[k] = t[k] or { }; table.insert(t[k], v); end

do
    -- "(Exit)" on the map: only left out if there is another entrance to the same zone.
    local open = { };
    for _, e in ipairs(EXITS) do if (not e.o) then open[e.z * 1000 + e.t] = true; end end
    for _, e in ipairs(EXITS) do
        if (not e.o or not open[e.z * 1000 + e.t]) then push(exits_of, e.z, e); end
    end
end
do
    -- the right dock is the one named after the destination
    local WORD = { [248] = 'Selbina', [249] = 'Mhaura', [50] = 'Whitegate', [53] = 'Nashmau', [232] = "San d'Oria",
        [236] = 'Bastok', [240] = 'Windurst', [246] = 'Jeuno', [250] = 'Kazham' };
    local function dock(z, to)
        for _, p in ipairs(travel.by_zone[z] or { }) do
            if (p.s == 'sh' and p.n:find(WORD[to], 1, true)) then return p; end
        end
    end
    for _, b in ipairs(BOATS) do
        local p, q = dock(b[2], b[3]), dock(b[3], b[2]);
        if (p ~= nil and q ~= nil) then push(boats_of, b[2], { kind = b[1], p = p, q = q, t = b[3], need = b[4] }); end
    end
end
for _, p in ipairs(travel.points) do
    local s = travel.systems[p.s];
    -- Runic Portal, Unity and Abyssea start from their own NPCs; the others, from any point of the same kind.
    if (s.go and not s.localz and p.x ~= nil) then
        local own = (p.s == 'rp' or p.s == 'uc' or p.s == 'aw');
        if ((own and p.a == nil) or (not own and p.a ~= nil and p.n ~= 'Geomagnetic Fount')) then push(origins_of, p.z, p); end
    end
end

local function walk(a, x, y, f)
    if (a.x == nil or x == nil) then return UNKNOWN; end
    local t = math.sqrt((a.x - x) ^ 2 + (a.y - y) ^ 2) / SPEED;
    if (DUNGEON[a.z]) then t = t * 2 + 45; end
    if (a.f ~= nil and f ~= nil) then
        local same = false;
        for _, i in ipairs(a.f) do for _, j in ipairs(f) do if (i == j) then same = true; end end end
        if (not same) then t = t + 60; end
    end
    return t;
end

-- Simple priority queue.
local function heap()
    local h, n = { }, 0;
    return function (v)
        n = n + 1; h[n] = v;
        local i = n;
        while (i > 1) do
            local p = math.floor(i / 2);
            if (h[p].cost <= h[i].cost) then break; end
            h[p], h[i] = h[i], h[p]; i = p;
        end
    end, function ()
        if (n == 0) then return nil; end
        local top = h[1];
        h[1] = h[n]; h[n] = nil; n = n - 1;
        local i = 1;
        while (true) do
            local l, m = i * 2, i;
            if (l <= n and h[l].cost < h[m].cost) then m = l; end
            if (l + 1 <= n and h[l + 1].cost < h[m].cost) then m = l + 1; end
            if (m == i) then break; end
            h[m], h[i] = h[i], h[m]; i = m;
        end
        return top;
    end;
end

-- from = { z, x, y, f }; opt = { walk = on foot only, noboat = true, ban = { [destination key] = true } }
-- opt.all: also counts teleports not unlocked; opt.last: the last teleport must be one of them.
local function solve(from, target, opt, dests)
    local add, take = heap();
    local done = { };
    add({ id = 'start', cost = 0, pen = 0, z = from.z, x = from.x, y = from.y, f = from.f });
    while (true) do
        local a = take();
        if (a == nil) then return nil; end
        if (not done[a.id]) then
            done[a.id] = true;
            if (a.hub) then
                for _, p in ipairs(dests[a.hub] or { }) do
                    local miss = opt.all and travel.state(p) ~= 'open';
                    local shut = opt.last and miss or nil;
                    local extra = HASSLE + (miss and LOCKED or 0);
                    local id = shut and p.key .. '!' or p.key;
                    if (not opt.ban[p.key] and not done[id]) then
                        add({ id = id, shut = shut, pen = a.pen + extra, cost = a.cost + WARP + extra, z = p.z, x = p.x, y = p.y, f = p.f, prev = a,
                            step = { kind = 'warp', p = p, z = a.z, to = p.z } });
                    end
                end
            elseif (a.z == target and opt.last and not a.shut) then
                -- arrived without a locked teleport: not what this search is for
            elseif (a.z == target) then
                local steps, n = { }, a;
                while (n ~= nil) do
                    if (n.step ~= nil) then table.insert(steps, 1, n.step); end
                    n = n.prev;
                end
                return { cost = a.cost - a.pen, rank = a.cost, steps = steps, target = target };
            else
                for i, e in ipairs(exits_of[a.z] or { }) do
                    local id = ('e%d.%d%s'):format(a.z, i, a.shut and '!' or '');
                    if (not done[id]) then
                        local extra = e.p and PORTAL or 0;
                        add({ id = id, shut = a.shut, pen = a.pen + extra, cost = a.cost + walk(a, e.x, e.y, e.f) + ZONING + extra, z = e.t, x = e.ax, y = e.ay, f = e.tf and { e.tf } or nil, prev = a,
                            step = { kind = 'exit', need = e.t ~= 291 and NEEDS[e.t] ~= e.n and e.n or nil, portal = e.p, z = a.z, to = e.t, x = e.x, y = e.y, f = e.f, sx = a.x, sy = a.y, sf = a.f } });
                    end
                end
                if (not opt.walk) then
                    if (not opt.noboat) then
                        for i, b in ipairs(boats_of[a.z] or { }) do
                            local id = ('b%d.%d%s'):format(a.z, i, a.shut and '!' or '');
                            if (not done[id]) then
                                add({ id = id, shut = a.shut, pen = a.pen, cost = a.cost + walk(a, b.p.x, b.p.y, b.p.f) + BOAT, z = b.t, x = b.q.x, y = b.q.y, f = b.q.f, prev = a,
                                    step = { kind = 'boat', name = b.kind, need = b.need, z = a.z, to = b.t, x = b.p.x, y = b.p.y, f = b.p.f, sx = a.x, sy = a.y, sf = a.f } });
                            end
                        end
                    end
                    for _, p in ipairs(not a.shut and origins_of[a.z] or { }) do
                        local id = 'hub' .. p.s;
                        if (not done[id] and dests[p.s] ~= nil) then
                            add({ id = id, hub = p.s, pen = a.pen, cost = a.cost + walk(a, p.x, p.y, p.f), z = a.z, prev = a,
                                step = { kind = 'use', p = p, z = a.z, to = a.z, x = p.x, y = p.y, f = p.f, sx = a.x, sy = a.y, sf = a.f } });
                        end
                    end
                end
            end
        end
    end
end

local function sign(r)
    local s = { };
    for _, st in ipairs(r.steps) do s[#s + 1] = st.kind .. st.to .. (st.p and st.p.id or ''); end
    return table.concat(s, '|');
end

local function finish(r, label, opt)
    r.label, r.opt = label, opt;
    r.zones, r.needs, r.missing, r.lock = 0, { }, { }, nil;
    local seen = { };
    for _, st in ipairs(r.steps) do
        if (st.kind == 'exit') then r.zones = r.zones + 1; end
        if (st.kind == 'warp') then
            local state = travel.state(st.p);
            if (state ~= 'open') then
                r.missing[#r.missing + 1] = { p = st.p, state = state };
                if (r.lock ~= 'locked') then r.lock = state; end
            end
        end
        for _, n in ipairs({ st.need or false, st.to ~= st.z and NEEDS[st.to] or false }) do
            if (n and not seen[n]) then seen[n] = true; r.needs[#r.needs + 1] = n; end
        end
    end
    return r;
end

-- Destinations of each system: only the unlocked ones or, with all, every one.
local function get_dests(all)
    local d = { };
    for _, p in ipairs(travel.points) do
        if (p.key ~= nil and not travel.systems[p.s].localz and (all or travel.state(p) == 'open')) then push(d, p.s, p); end
    end
    return d;
end

-- Paths that depend on a teleport not unlocked, one per system and zone, up to three.
-- "taken" holds the signatures already used; "limit" is the time on foot, not worth going over.
local function find_shut(from, target, taken, limit)
    local out, dests = { }, get_dests(true);
    for _, last in ipairs({ false, true }) do
        local ban = { };
        for _ = 1, 3 do
            local opt = { all = true, last = last or nil, ban = ban };
            local r = solve(from, target, opt, dests);
            if (r == nil or (limit ~= nil and r.cost >= limit)) then break; end
            finish(r, '', opt);
            if (r.lock == nil) then break; end      -- unlocking something is not worth it
            local miss = r.missing[#r.missing].p;
            r.label = 'With ' .. (miss.n:match('^[^:#]+') or miss.n):gsub('%s+$', '');
            if (not taken[sign(r)]) then
                taken[sign(r)] = true;
                out[#out + 1] = r;
            end
            local nb = { };
            for k in pairs(ban) do nb[k] = true; end
            for _, p in ipairs(travel.by_zone[miss.z]) do if (p.key and p.s == miss.s) then nb[p.key] = true; end end
            ban = nb;
        end
    end
    table.sort(out, function (a, b) return a.rank < b.rank; end);
    while (#out > 3) do table.remove(out); end
    return out;
end

-- Up to four possible paths, from fastest to slowest, then up to three locked ones.
function route.find(from, target)
    local out, seen, dests = { }, { }, get_dests(false);
    local function try(label, opt)
        opt.ban = opt.ban or { };
        local r = solve(from, target, opt, dests);
        if (r == nil or seen[sign(r)]) then return r; end
        seen[sign(r)] = true;
        out[#out + 1] = finish(r, label, opt);
        return r;
    end

    local best = try('Fastest', { });
    if (best == nil) then return find_shut(from, target, seen, nil); end
    local foot = try('On foot only', { walk = true });
    local ban, r = { }, best;
    for _ = 1, 2 do
        -- another option: without the last teleport used, nor the others that land in the same zone
        local last;
        for _, st in ipairs(r.steps) do if (st.kind == 'warp') then last = st.p; end end
        if (last == nil) then break; end
        local nb = { };
        for k in pairs(ban) do nb[k] = true; end
        for _, p in ipairs(travel.by_zone[last.z]) do if (p.key) then nb[p.key] = true; end end
        ban = nb;
        r = try('Alternative', { ban = ban });
        if (r == nil) then break; end
    end
    try('No boats', { noboat = true });
    table.sort(out, function (a, b) return a.rank < b.rank; end);
    while (#out > 4) do table.remove(out); end
    for _, l in ipairs(find_shut(from, target, seen, foot and foot.cost)) do out[#out + 1] = l; end
    return out;
end

-- Recalculates only the chosen path, to follow the character inside the zone.
function route.follow(from, r)
    local n = solve(from, r.target, r.opt, get_dests(r.opt.all));
    if (n == nil) then return nil; end
    finish(n, r.label, r.opt);
    return (n.lock == nil) == (r.lock == nil) and n or nil;
end

-- Rebuilds the list from where the character is now, keeping the chosen path.
-- Returns the list and its position, or nil if there is no way to get there anymore.
function route.again(from, r)
    local list = route.find(from, r.target);
    if (r.lock ~= nil) then
        -- everything missing was unlocked: go to the fastest possible one
        local left = 0;
        for _, m in ipairs(r.missing) do if (travel.state(m.p) ~= 'open') then left = left + 1; end end
        if (left == 0 and list[1] ~= nil) then return list, 1; end
    end
    local n = solve(from, r.target, r.opt, get_dests(r.opt.all));
    if (n ~= nil) then
        finish(n, r.label, r.opt);
        for i, o in ipairs(list) do if (sign(o) == sign(n)) then return list, i; end end
        if (r.lock ~= nil or n.lock == nil) then
            local at = #list + 1;
            for i = #list, 1, -1 do
                local o = list[i];
                if ((o.lock ~= nil and n.lock == nil) or ((o.lock == nil) == (n.lock == nil) and o.rank > n.rank)) then at = i; end
            end
            table.insert(list, at, n);
            return list, at;
        end
    end
    if (list[1] == nil or (list[1].lock ~= nil and r.lock == nil)) then return nil; end
    return list, 1;
end

function route.time(sec)
    local m = math.max(1, math.floor(sec / 60 + 0.5));
    return m < 60 and ('~%d min'):format(m) or ('~%dh%02d'):format(math.floor(m / 60), m % 60);
end

route.exits_of = exits_of;
return route;
