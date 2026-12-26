--[[
* xtalmaps - menu options of each teleport.
*
* Tells, in order, what to choose in the menu of the NPC or crystal to reach a destination. The text is
* the game's own. Home Points and Survival Guides can list by region or by expansion, depending on the
* option the player left there: travel.learn stores which one is in use when the menu opens.
--]]

local MENUS  = require 'data.menus';
local travel = require 'lib.travel';

local menu = { };

-- The first choice of each system, the same for every destination.
local FIRST = {
    hp = 'Travel to another home point.',
    sg = 'Teleportation Assistance.',
    uc = 'Bring me to a Wanted encounter area.',
    aw = 'Teleporting to a cavernous maw.',
};

-- { name, page, { zones } } becomes [zone] = { name, page }
local function by_zone(list)
    local t = { };
    for _, g in ipairs(list) do
        for _, z in ipairs(g[3]) do t[z] = g; end
    end
    return t;
end

local GROUP = {
    hp = { region = by_zone(MENUS.hp.region), content = by_zone(MENUS.hp.content) },
    sg = { region = by_zone(MENUS.sg.region), content = by_zone(MENUS.sg.content) },
    uc = { region = by_zone(MENUS.uc) },
};

-- List of options up to the destination, or nil if the menu is not known.
function menu.path(p, zone_name)
    if (p.key == nil) then return nil; end
    local out = { FIRST[p.s] };
    local g = GROUP[p.s];
    if (g ~= nil) then
        local how = travel.db ~= nil and travel.db.layout ~= nil and travel.db.layout[p.s] or 'region';
        local at  = (g[how] or g.region)[p.z];
        if (at == nil) then return nil; end
        if (at[2] == 1) then out[#out + 1] = 'Next page.'; end
        out[#out + 1] = at[1];
        out[#out + 1] = zone_name(p.z) .. '.';
        if (p.s == 'hp') then
            local n = p.n:match('#(%d+)');
            local mark = n and MENUS.hp.mark[p.z * 10 + tonumber(n)];
            out[#out + 1] = ('Home Point #%s%s.'):format(n or '1', mark and ' ' .. mark or '');
        end
        return out;
    end
    local own = MENUS[p.s] and MENUS[p.s][p.a];
    if (own == nil) then return nil; end
    for _, o in ipairs(own) do out[#out + 1] = o; end
    return out;
end

return menu;
