--[[
* xtalmaps - travel systems, unlocks and teleporting.
*
* What is already unlocked comes from the game itself: when a teleport menu opens, the server
* also sends which destinations the character has. Nothing is assumed: without that information,
* the destination stays "unknown" and cannot be used.
--]]

local bit = require 'bit';

local travel = {
    points  = require('data.points'),
    by_zone = { },
    near    = { },      -- [system] = distance to the nearest NPC/object that works
    db      = nil,      -- { seen = { }, open = { } }, saved per character
    rev     = 0,        -- goes up when the unlocks change
    on      = false,    -- teleport with Uberwarp; when off, the map only shows what is unlocked
};

-- menus = menu numbers of the system; npc = names that open that menu; localz = only inside the zone.
travel.systems = {
    hp = { name = 'Home Point',      go = true, npc = { 'Home Point' }, menus = { 8700, 8701, 8702, 8703, 8704 } },
    sg = { name = 'Survival Guide',  go = true, npc = { 'Survival Guide' }, menus = { 8500, 8501 } },
    wp = { name = 'Waypoint',        go = true, npc = { 'Waypoint' }, menus = { 5000, 5001, 5002, 5003, 5004, 5005, 5006, 5007, 5008, 10121 } },
    pw = { name = 'Proto-Waypoint',  go = true, npc = { 'Proto-Waypoint' }, menus = { 10209, 10012, 345, 266, 141 } },
    uc = { name = 'Unity Warp',      go = true, npc = { 'Igsli', 'Urbiolaine', 'Teldro-Kesdrodo', 'Yonolala', 'Nunaarl Bthtrogg' }, menus = { 598, 3529, 879, 5149 } },
    rp = { name = 'Runic Portal',    go = true, npc = { 'Runic Portal' }, menus = { 101, 109, 117, 118 }, range = { 120, 215 } },
    aw = { name = 'Abyssea Warp',    go = true, npc = { 'Ivan', 'Ernst', 'Willis', 'Kierron', 'Vincent', 'Horst' }, menus = { 404, 795, 873, 339, 433, 10185 } },
    ab = { name = 'Abyssea Conflux', go = true, npc = { 'Veridical Conflux' }, menus = { 123 }, range = { 2132, 2139 }, localz = true },
    ep = { name = 'Eschan Portal',   go = true, npc = { 'Eschan Portal', 'Ethereal Ingress' }, menus = { 9701, 9100, 65, 14, 926, 222, 4, 1 }, localz = true },
    tp = { name = 'Telepoint' },
    op = { name = 'Outpost' },
    ch = { name = 'Chocobo' },
    sh = { name = 'Boats and airships' },
};
travel.order = { 'hp', 'sg', 'wp', 'pw', 'uc', 'rp', 'aw', 'ab', 'ep', 'tp', 'op', 'ch', 'sh' };

local RANGE = 6;        -- distance at which the game accepts the interaction

for i, p in ipairs(travel.points) do
    p.id    = i;
    p.key   = p.a and ('%s|%d|%s'):format(p.s, p.z, p.a) or nil;
    travel.by_zone[p.z] = travel.by_zone[p.z] or { };
    table.insert(travel.by_zone[p.z], p);
end

for _, s in pairs(travel.systems) do
    s.menu = { };
    for _, m in ipairs(s.menus or { }) do s.menu[m] = true; end
    if (s.range) then
        for m = s.range[1], s.range[2] do s.menu[m] = true; end
    end
end

---------------------------------------------------------------------------------------------------
-- Game
---------------------------------------------------------------------------------------------------

local function mem() return AshitaCore:GetMemoryManager(); end

function travel.zone()
    return mem():GetParty():GetMemberZone(0) or 0;
end

function travel.logged_in()
    return mem():GetPlayer():GetLoginStatus() == 2 and mem():GetPlayer():GetIsZoning() == 0;
end

function travel.level()
    return mem():GetPlayer():GetMainJobLevel() or 1;
end

-- x, y, height, direction
function travel.player()
    local i = mem():GetParty():GetMemberTargetIndex(0);
    if (i == nil or i == 0) then return nil; end
    local e = mem():GetEntity();
    return e:GetLocalPositionX(i), e:GetLocalPositionY(i), e:GetLocalPositionZ(i), e:GetLocalPositionYaw(i);
end

local function serves(sys, name)
    if (name == nil or name == '') then return false; end
    for _, n in ipairs(sys.npc or { }) do
        if (name:sub(1, #n) == n) then return true; end
    end
    return false;
end

function travel.scan()
    local near, e = { }, mem():GetEntity();
    for i = 1, 0x3FF do
        local name = e:GetName(i);
        if (name ~= nil and name ~= '' and bit.band(e:GetRenderFlags0(i), 0x200) ~= 0) then
            local d = math.sqrt(e:GetDistance(i));
            if (d <= RANGE) then
                for id, s in pairs(travel.systems) do
                    if (s.go and serves(s, name) and (near[id] == nil or d < near[id])) then near[id] = d; end
                end
            end
        end
    end
    travel.near = near;
end

function travel.uberwarp()
    return AshitaCore:GetPluginManager():IsLoaded('Uberwarp') and true or false;
end

---------------------------------------------------------------------------------------------------
-- Unlocks
---------------------------------------------------------------------------------------------------

local function seen_key(p)
    return travel.systems[p.s].localz and ('%s|%d'):format(p.s, p.z) or p.s;
end

-- 'open', 'locked' or 'unknown'
function travel.state(p)
    if (p.key == nil) then return 'info'; end
    if (travel.db == nil or not travel.db.seen[seen_key(p)]) then return 'unknown'; end
    return travel.db.open[p.key] and 'open' or 'locked';
end

local function u16(s, o) return s:byte(o + 1) + s:byte(o + 2) * 256; end

-- Where the packet tells how the list is split: { byte, bit }, set = by expansion.
local LAYOUT = { hp = { 0x26, 0x04 }, sg = { 0x0D, 0x08 } };

-- Reads the menu the server sent. Returns the system learned and how many destinations are unlocked.
function travel.learn(data)
    if (travel.db == nil or #data < 0x2E) then return nil; end
    local menu, zone, index = u16(data, 0x2C), u16(data, 0x2A), u16(data, 0x28);
    local name = mem():GetEntity():GetName(index);

    for id, s in pairs(travel.systems) do
        if (s.go and s.menu[menu] and serves(s, name)) then
            -- Conflux: the first touch only activates the point and brings no list; and the normal list
            -- leaves out the point the character is at.
            local here;
            if (id == 'ab') then
                if (data:byte(0x20 + 1) == 2) then return nil; end
                here = name:match('#0*(%d+)$');
            end

            local open, total, changed = 0, 0, false;
            for _, p in ipairs(travel.points) do
                if (p.s == id and p.key and (not s.localz or p.z == zone)) then
                    local on = true;
                    if (p.b ~= nil) then
                        local byte = math.floor(p.b / 8);
                        if (byte >= 0x28) then
                            on = false;
                        else
                            on = bit.band(data:byte(byte + 1), bit.lshift(1, p.b % 8)) ~= 0;
                            if (p.i) then on = not on; end
                        end
                    end
                    if (here ~= nil and p.a == here) then on = true; end
                    total = total + 1;
                    if (on) then open = open + 1; end
                    if ((travel.db.open[p.key] or false) ~= on) then changed = true; end
                    travel.db.open[p.key] = on or nil;
                end
            end
            if (total == 0) then return nil; end
            local key = s.localz and ('%s|%d'):format(id, zone) or id;
            if (not travel.db.seen[key]) then changed = true; end
            travel.db.seen[key] = true;
            if (changed) then travel.rev = travel.rev + 1; end
            -- the player chooses there whether the list comes by region or by expansion
            local at = LAYOUT[id];
            if (at ~= nil) then
                local how = bit.band(data:byte(at[1] + 1), at[2]) ~= 0 and 'content' or 'region';
                travel.db.layout = travel.db.layout or { };
                if (travel.db.layout[id] ~= how) then travel.db.layout[id], changed = how, true; end
            end
            return id, open, total, changed;
        end
    end
    return nil;
end

---------------------------------------------------------------------------------------------------
-- Teleporting
---------------------------------------------------------------------------------------------------

-- Can it go now? Returns true, or false and the reason.
function travel.check(p)
    local s = travel.systems[p.s];
    if (p.key == nil) then
        return false, s.go and 'This is a departure point: talk to it to travel.' or 'For reference only: use it on site.';
    end
    local st = travel.state(p);
    if (st == 'locked') then return false, 'Your character has not unlocked this destination yet.'; end
    if (st == 'unknown') then return false, ('Open a %s menu once so the addon can learn what you have unlocked.'):format(s.name); end
    if (not travel.on) then return false, 'Teleporting is turned off in Options.'; end
    if (s.localz and travel.zone() ~= p.z) then return false, 'This one only works from inside its own zone.'; end
    if (not travel.uberwarp()) then return false, 'The Uberwarp plugin is not loaded: /load uberwarp'; end
    if (travel.near[p.s] == nil) then return false, ('Get close to a %s to use this destination.'):format(s.name); end
    return true;
end

local last = -10;

function travel.go(p)
    travel.scan();
    local ok, why = travel.check(p);
    if (not ok) then return false, why; end
    if (os.clock() - last < 3) then return false, 'A teleport was just sent, wait a moment.'; end
    last = os.clock();
    AshitaCore:GetChatManager():QueueCommand(1, ('/uw %s %s'):format(p.s, p.a));
    return true;
end

return travel;
