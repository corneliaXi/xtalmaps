--[[
* xtalmaps - the window.
--]]

local bit    = require 'bit';
local imgui  = require 'lib.scale';
local maps   = require 'lib.maps';
local travel = require 'lib.travel';
local menu   = require 'lib.menu';
local theme  = require 'lib.theme';
local REGIONS = require 'data.regions';
local EXITS   = require 'data.exits';
local LINKS   = require 'data.links';
local NPCS    = require 'data.npcs';
local NMS     = require 'data.nms';
local BOXES   = require 'data.treasure';
local route   = require 'lib.route';
local shops   = require 'lib.shops';
local skin    = require 'lib.skin';
local fonts   = require 'lib.fonts';

-- The leveling guide has its own license (CC BY-NC-SA) and is optional: without data/leveling.lua, the tab is hidden.
local has_guide, GUIDE = pcall(require, 'data.leveling');
if (not has_guide) then GUIDE = { tips = { }, secs = { }, camps = { } }; end
local PAGES = { { 'tele', 'Teleports' } };
if (has_guide) then PAGES[2] = { 'level', 'Leveling Guidance' }; end
PAGES[#PAGES + 1] = { 'shop', 'Shops' };

local c = theme.c;
local ui = {
    open = { false },
    cfg  = nil,         -- saved settings
    dirty = false,
    reset = false,
};

local view = { zone = 0, floor = 0, zoom = 1, x = 256, y = 256 };
local here = { zone = 0, floor = nil, x = nil, y = nil, h = nil, yaw = 0 };
local history, follow, picked, picked_at = { }, true, nil, 0;
local msg  = { text = nil, good = false, till = 0 };
local drag = { on = false, moved = 0 };
local find, find_zone = { '' }, { '' };
local tab  = 'all';
local list_cache = { };
local pending, ask = nil, false;
local lvl = { band = 'me', camp = nil, find = { '' }, open = { }, shut = { } };
local PANEL_W, PANEL_MIN = 292, 38;      -- width of the panels, and their height when minimized
local shop = { open = false, min = false, sel = nil, item = nil, wide = false, scope = 'all', find = { '' }, search = { '' } };
local gps = { open = false, min = false, find = { '' }, target = nil, list = nil, pick = 1, on = nil };

-- Shows one panel in full. In a narrow window only one fits, and the other is minimized.
local function show_panel(p)
    p.open, p.min = true, false;
    if (not shop.wide) then
        local other = p == gps and shop or gps;
        other.min = true;
    end
end

local TITLE_H, FOOT_H, STRIP_W, PAD = 30, 24, 40, 8;
local ZOOM_MAX = 10;
local NM_HOW = {
    w = 'Appears by itself from time to time', p = 'Sometimes takes the place of a common monster',
    c = 'Called at a ??? or by an NPC', m = 'Appears in a quest or mission', f = 'Caught by fishing',
    x = 'Only appears under certain conditions',
};
local NM_WILD = { w = true, p = true };
-- Chests, coffers and lost articles: name, option, and the warning that the place is only a possibility.
local BOX = {
    c = { 'Treasure Chest', 'box_chest', 'Possible place only: it may not be here now' },
    o = { 'Treasure Coffer', 'box_coffer', 'Possible place only: it may not be here now' },
    l = { 'Lost Article', 'box_lost', 'Possible places only: it moves once taken' },
};
local COMPACT_H = 40;     -- height of the collapsed window: only the title bar

local exits_by_zone, region_of = { }, { };
for _, e in ipairs(EXITS) do
    exits_by_zone[e.z] = exits_by_zone[e.z] or { };
    table.insert(exits_by_zone[e.z], e);
end
for i, r in ipairs(REGIONS) do
    for _, z in ipairs(r[2]) do region_of[z] = i; end
end

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------

local names = { };
function ui.zone_name(z)
    local n = names[z];
    if (n == nil) then
        n = AshitaCore:GetResourceManager():GetString('zones.names', z);
        n = (n ~= nil and n ~= '') and n:gsub('%z.*', '') or ('Zone %d'):format(z);
        names[z] = n;
    end
    return n;
end

local function has(list, v)
    for _, x in ipairs(list or { }) do if (x == v) then return true; end end
    return false;
end

local function clamp(v, a, b) return math.max(a, math.min(b, v)); end
local function plain(s) return (s:lower():gsub("[^%w#]", '')); end

local function say(text, good)
    msg.text, msg.good, msg.till = text, good, os.clock() + 6;
end

local function remember()
    history[#history + 1] = { zone = view.zone, floor = view.floor, zoom = view.zoom, x = view.x, y = view.y, free = view.free };
    if (#history > 40) then table.remove(history, 1); end
end

local function show(zone, floor, x, y, zoom)
    local m = maps.get(zone, floor);
    view.zone, view.floor = zone, m and m.floor or 0;
    view.zoom, view.free = zoom or 1, false;
    if (m ~= nil and x ~= nil) then
        view.x, view.y = maps.project(m, x, y);
    else
        view.x, view.y = 256, 256;
    end
end

function ui.goto_zone(zone, floor, x, y, zoom)
    if (zone ~= view.zone or (floor or view.floor) ~= view.floor) then remember(); end
    show(zone, floor, x, y, zoom);
    follow = (zone == here.zone and view.floor == (here.floor or view.floor));
end

-- Passages between the maps of the same area (A to A, B to B...).
local link_on, link_at = nil, 0;

local function map_index(zone, floor)
    for i, m in ipairs(maps.zones[zone] or { }) do
        if (m.floor == floor) then return i; end
    end
    return nil;
end

local function link_targets(zone, e)
    local out = { };
    for _, i in ipairs(e[6]) do
        local o = LINKS[zone][i];
        local n = o and map_index(zone, o[1]);
        if (n ~= nil) then
            local at = maps.grid(o[2], o[3]);
            local s  = o[1] == e[1] and 'Same map' or ('Map %d'):format(n);
            out[#out + 1] = { e = o, i = i, text = at and ('%s (%s)'):format(s, at) or s };
        end
    end
    return out;
end

-- With more than one destination, each click goes to the next one of the same letter.
local function goto_link(zone, e, at)
    local list = link_targets(zone, e);
    if (#list == 0) then return; end
    local to = list[1];
    for _, t in ipairs(list) do
        if (t.i > at) then to = t; break; end
    end
    remember();
    show(zone, to.e[1], nil, nil, math.max(view.zoom, 2));
    follow = (zone == here.zone and view.floor == (here.floor or view.floor));
    view.x, view.y, view.free = to.e[2], to.e[3], true;
    link_on, link_at = to.e, os.clock();
end

local function goto_point(p)
    ui.goto_zone(p.z, p.f and (has(p.f, view.floor) and p.z == view.zone and view.floor or p.f[1]) or nil, p.x, p.y, p.x and math.max(view.zoom, 2) or 1);
    picked, picked_at = p, os.clock();
end

local function goto_player()
    ui.goto_zone(here.zone, here.floor, here.x, here.y, math.max(view.zoom, 2));
    follow = true;
end

local function back()
    local h = table.remove(history);
    if (h == nil) then return; end
    view.zone, view.floor, view.zoom, view.x, view.y = h.zone, h.floor, h.zoom, h.x, h.y;
    view.free = h.free;
    follow = (view.zone == here.zone and view.floor == here.floor);
end

local function do_teleport(p)
    local ok, why = travel.go(p);
    if (ok) then
        say(('Teleporting: %s, %s'):format(ui.zone_name(p.z), p.n), true);
    else
        say(why, false);
    end
end

local function teleport(p)
    if (not travel.on) then return; end
    local ok, why = travel.check(p);
    if (not ok) then say(why, false); return; end
    if (ui.cfg.confirm) then pending, ask = p, true; else do_teleport(p); end
end

function ui.lookup(text)
    local want = plain(text);
    local best;
    for z in pairs(maps.zones) do
        local n = plain(ui.zone_name(z));
        if (region_of[z] and n:find(want, 1, true)) then
            if (n == want) then best = z; break; end
            if (best == nil or #n < #plain(ui.zone_name(best))) then best = z; end
        end
    end
    return best;
end

function ui.search(text)
    local z = ui.lookup(text);
    if (z ~= nil) then ui.goto_zone(z); ui.open[1] = true; end
    return z;
end

local function tip(lines)
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 10, 8 });
    imgui.BeginTooltip();
    theme.popup();
    for _, l in ipairs(lines) do
        imgui.PushStyleColor(ImGuiCol_Text, l[2]);
        imgui.PushTextWrapPos(320);
        imgui.TextUnformatted(l[1]);
        imgui.PopTextWrapPos();
        imgui.PopStyleColor();
    end
    imgui.EndTooltip();
    imgui.PopStyleVar();
end

-- What a chest, coffer or lost article needs, and where it was seen.
local function box_lines(b)
    local info = BOXES[view.zone];
    if (b[4] == 'l') then
        local at = { };
        for _, q in ipairs(b[5]) do at[#at + 1] = ('%s-%d'):format(string.char(64 + q[1]), q[2]); end
        return 'For the assignment ' .. info.quest, 'Seen at: ' .. table.concat(at, ', ');
    end
    local n = 0;
    for _, o in ipairs(info) do if (o[4] == b[4]) then n = n + 1; end end
    return 'Needs: ' .. (b[4] == 'c' and info.chest or info.coffer), ('One of %d possible places in this area'):format(n);
end

local WHITE, DIM = theme.tone.white, theme.tone.dim;
local GOOD, WARN = { 0.55, 0.90, 0.51, 1 }, { 1.00, 0.80, 0.43, 1 };

-- Adds to a tooltip what to choose in the menu to reach the destination.
local function menu_lines(lines, p)
    local path = menu.path(p, ui.zone_name);
    if (path == nil) then return; end
    lines[#lines + 1] = { 'In the menu, choose:', DIM };
    for _, o in ipairs(path) do lines[#lines + 1] = { '> ' .. o, WHITE }; end
end

local function point_tip(p)
    local ok, why = travel.check(p);
    local lines = { { p.n, WHITE }, { ui.zone_name(p.z), DIM } };
    menu_lines(lines, p);
    local n = #lines + 1;
    if (travel.on) then
        lines[n] = ok and { 'Click to teleport', GOOD } or { why, WARN };
    elseif (travel.state(p) == 'open') then
        lines[n] = { 'Unlocked', GOOD };
    elseif (travel.state(p) == 'locked') then
        lines[n] = { 'Not unlocked yet', WARN };
    else
        lines[n] = { why, WARN };
    end
    tip(lines);
end

-- Button with a hand-drawn icon, to look the same all over the window.
local function icon_button(id, x, y, w, h, icon, hint, on, off)
    local dl = imgui.GetWindowDrawList();
    imgui.SetCursorScreenPos({ x, y });
    local hit = imgui.InvisibleButton(id, { w, h });
    local hot = imgui.IsItemHovered();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, hot and c.btn_hot or (on and c.btn_on or c.btn), 6);
    dl:AddRect({ x, y }, { x + w, y + h }, on and c.gold or theme.fade(c.frame_light, 0.55), 6, 0, 1);
    local color  = off and theme.fade(c.dim, 0.5) or (on and c.gold or c.text);
    local cx, cy = x + w / 2, y + h / 2;
    if (icon == '+' or icon == '-') then
        -- hand-drawn, so that both have the same size in any font
        dl:AddRectFilled({ cx - 5, cy - 1 }, { cx + 5, cy + 1 }, color, 0);
        if (icon == '+') then dl:AddRectFilled({ cx - 1, cy - 5 }, { cx + 1, cy + 5 }, color, 0); end
    else
        dl:AddIcon(cx, cy, color, icon);
    end
    if (hot and hint) then tip({ { hint, WHITE } }); end
    return hit;
end

---------------------------------------------------------------------------------------------------
-- Game state
---------------------------------------------------------------------------------------------------

local next_scan = 0;

function ui.update()
    here.x, here.y, here.h, here.yaw = travel.player();
    if (os.clock() < next_scan) then return; end
    next_scan = os.clock() + 0.3;
    if (travel.on) then travel.scan(); end

    local zone  = travel.zone();
    local floor = here.x and maps.player_floor(here.x, here.y, here.h) or nil;
    if (floor ~= nil) then
        local m = maps.get(zone, floor);
        floor = (m ~= nil and m.floor == floor) and floor or nil;
    end
    if (zone ~= here.zone) then
        here.zone, here.floor = zone, floor;
        picked = nil;
        if (zone ~= 0) then show(zone, floor); follow = true; end
        gps.moved = true;
    elseif (floor ~= nil and floor ~= here.floor) then
        here.floor = floor;
        if (follow and view.zone == zone) then
            view.floor = maps.get(zone, floor).floor;
        end
    end
    -- changed zones, or unlocked a teleport: rebuild the route from here
    if ((gps.moved or gps.rev ~= travel.rev) and gps.on ~= nil and here.x ~= nil and zone ~= 0) then
        gps.moved, gps.rev, gps.at = false, travel.rev, nil;
        if (zone == gps.on.target) then
            say('You have arrived: ' .. ui.zone_name(zone), true);
            gps.on, gps.list = nil, nil;
            if (gps.npc == nil) then gps.target = nil; end
        else
            local list, i = route.again(ui.from(), gps.on);
            if (list ~= nil) then
                gps.on, gps.list, gps.pick = list[i], list, i;
            else
                say('Route lost: no path found from here.', false);
                gps.on, gps.list = nil, nil;
            end
        end
    end
    -- walked inside the zone, or chose another one: rebuild the steps of the chosen route from here
    if (gps.on ~= nil and here.x ~= nil and zone == gps.zone) then
        local at = gps.at;
        if (at == nil or at.on ~= gps.on or at.f ~= here.floor or (at.x - here.x) ^ 2 + (at.y - here.y) ^ 2 > 400) then
            local r = at ~= nil and route.follow(ui.from(), gps.on) or nil;
            if (r ~= nil) then gps.on, gps.list[gps.pick] = r, r; end
            gps.at = { x = here.x, y = here.y, f = here.floor, on = gps.on };
        end
    else
        gps.at = nil;
    end
    gps.zone = zone;
end

---------------------------------------------------------------------------------------------------
-- GPS
---------------------------------------------------------------------------------------------------

function ui.from()
    return { z = here.zone, x = here.x, y = here.y, f = here.floor and { here.floor } or nil };
end

-- Filter at the top of the list: all, only the possible ones or only the ones still locked.
local function route_shown(r)
    local f = ui.cfg.route_show;
    return (f ~= 'open' and f ~= 'locked') or (f == 'locked') == (r.lock ~= nil);
end

function ui.plan(target, npc)
    gps.npc = npc;
    show_panel(gps);
    gps.target, gps.find[1] = target, '';
    gps.list, gps.pick, gps.on, gps.moved, gps.at = nil, 1, nil, false, nil;
    if (target == here.zone) then return; end
    gps.list, gps.rev = route.find(ui.from(), target), travel.rev;
    gps.on = gps.list[1];
    for i, r in ipairs(gps.list) do
        if (route_shown(r)) then gps.pick, gps.on = i, r; break; end
    end
end

local function step_text(st)
    if (st.kind == 'use') then
        return ICON_FA_LOCATION_CROSSHAIRS, ('Go to: %s'):format(st.p.n), ui.zone_name(st.z);
    elseif (st.kind == 'warp') then
        return ICON_FA_PAPER_PLANE, ('Teleport to %s'):format(ui.zone_name(st.to)), st.p.n;
    elseif (st.kind == 'boat') then
        return ICON_FA_SHIP, ('%s to %s'):format(st.name, ui.zone_name(st.to)), ui.zone_name(st.z);
    end
    return ICON_FA_PERSON_WALKING, ('Head to %s'):format(ui.zone_name(st.to)), (st.portal and st.portal .. ' in ' or 'exit in ') .. ui.zone_name(st.z);
end

-- What to do to unlock a teleport missing from the path.
local UNLOCK = { hp = 'Touch %s in %s%s.', sg = 'Open the %s in %s%s.', wp = 'Touch the %s in %s%s.', pw = 'Examine the %s in %s%s.' };

local function unlock_text(m)
    local p, zone = m.p, ui.zone_name(m.p.z);
    if (m.state == 'unknown') then
        return ('Open a %s menu once. The addon does not know yet if you have %s.'):format(travel.systems[p.s].name, zone);
    end
    if (UNLOCK[p.s] == nil) then return ('Unlock %s for %s.'):format(travel.systems[p.s].name, zone); end
    local map = p.x ~= nil and maps.get(p.z, p.f and p.f[1] or nil) or nil;
    local cell = map and maps.grid(maps.project(map, p.x, p.y)) or nil;
    return UNLOCK[p.s]:format(p.n, zone, cell and (' (%s)'):format(cell) or '');
end

local function show_step(st)
    if (st.kind == 'warp') then
        goto_point(st.p);
    else
        ui.goto_zone(st.z, st.f and st.f[1] or nil, st.x, st.y, 1.6);
    end
end

-- Title of a panel: clicking it minimizes or opens it again. Returns true when closed with the X.
local function panel_title(p, id, text, iw)
    local dl, fs = imgui.GetWindowDrawList(), imgui.GetFontSize();
    local x, y   = imgui.GetCursorScreenPos();
    if (imgui.InvisibleButton('##title' .. id, { iw - 28, 22 })) then
        if (p.min) then show_panel(p); else p.min = true; end
    end
    local hot = imgui.IsItemHovered();
    if (hot) then dl:AddRectFilled({ x - 3, y - 1 }, { x + iw - 30, y + 22 }, c.row_hot, 5); end
    local ax, ay = x + 6, y + 10.5;
    if (p.min) then
        dl:AddTriangleFilled({ ax - 3, ay - 5 }, { ax - 3, ay + 5 }, { ax + 4, ay }, c.gold);
    else
        dl:AddTriangleFilled({ ax - 5, ay - 3 }, { ax + 5, ay - 3 }, { ax, ay + 4 }, c.gold);
    end
    dl:PushClipRect({ x, y }, { x + iw - 32, y + 22 }, true);
    dl:AddText({ x + 17, y + 10.5 - fs / 2 }, c.gold, text);
    dl:PopClipRect();
    if (hot) then tip({ { text, WHITE }, { p.min and 'Click to open' or 'Click to minimize', DIM } }); end
    local close = icon_button('##close' .. id, x + iw - 24, y, 24, 22, ICON_FA_XMARK, 'Close');
    if (not p.min) then imgui.SetCursorScreenPos({ x, y + 25 }); end
    return close;
end

local function draw_route_filter(w)
    local dl, fs = imgui.GetWindowDrawList(), imgui.GetFontSize();
    local x, y   = imgui.GetCursorScreenPos();
    local n = { all = #gps.list, open = 0, locked = 0 };
    for _, r in ipairs(gps.list) do
        local k = r.lock and 'locked' or 'open';
        n[k] = n[k] + 1;
    end
    local now = ui.cfg.route_show;
    if (n[now] == nil) then now = 'all'; end
    local cx = x;
    for _, o in ipairs({ { 'all', 'All', 'All the routes' }, { 'open', 'Available', 'Only what you can use now' },
        { 'locked', 'Locked', 'Only the ones that need a teleport you do not have yet' } }) do
        local text = ('%s %d'):format(o[2], n[o[1]]);
        local cw   = imgui.CalcTextSize(text) + 16;
        imgui.SetCursorScreenPos({ cx, y });
        if (imgui.InvisibleButton('##show' .. o[1], { cw, 22 })) then
            ui.cfg.route_show, ui.dirty = o[1], true;
            -- the chosen one left the list: move to the first one shown
            if (gps.list[gps.pick] == nil or not route_shown(gps.list[gps.pick])) then
                for i, r in ipairs(gps.list) do
                    if (route_shown(r)) then gps.pick, gps.on = i, r; break; end
                end
            end
        end
        local hot, on = imgui.IsItemHovered(), now == o[1];
        dl:AddRectFilled({ cx, y }, { cx + cw, y + 22 }, on and c.btn_on or (hot and c.panel_hot or c.chip), 11);
        if (on) then dl:AddRect({ cx, y }, { cx + cw, y + 22 }, c.gold, 11, 0, 1); end
        dl:AddText({ cx + 8, y + 11 - fs / 2 }, on and c.gold or c.text, text);
        if (hot) then tip({ { o[3], WHITE } }); end
        cx = cx + cw + 5;
    end
    imgui.SetCursorScreenPos({ x, y + 27 });
end

-- One line of the route list; locked ones are faded, with a padlock or "?".
local function draw_route_row(i, r)
    local dl, fs = imgui.GetWindowDrawList(), imgui.GetFontSize();
    local x, y   = imgui.GetCursorScreenPos();
    if (imgui.Selectable('##r' .. i, i == gps.pick)) then gps.pick, gps.on = i, r; end
    local hot, tx = imgui.IsItemHovered(), x;
    if (r.lock ~= nil) then
        if (r.lock == 'locked') then
            imgui.push_icon(15);
            dl:AddIcon(x + 7, y + fs / 2, c.gold, ICON_FA_LOCK);
            imgui.pop_icon();
        else
            dl:AddText({ x + 7 - imgui.CalcTextSize('?') / 2, y }, c.gold, '?');
        end
        tx = x + 19;
    end
    dl:AddText({ tx, y }, r.lock and theme.fade(c.text, 0.5) or c.text, ('%s  %s'):format(r.label, route.time(r.cost)));
    if (hot and r.lock ~= nil) then
        local lines = { { r.lock == 'locked' and 'Not unlocked yet' or 'Not known yet', WARN } };
        for _, m in ipairs(r.missing) do lines[#lines + 1] = { unlock_text(m), WHITE }; end
        tip(lines);
    end
end

-- The menu options, one per line, below the teleport step.
local function draw_menu_path(p, x, w, shut)
    local path = menu.path(p, ui.zone_name);
    if (path == nil) then return; end
    local dl, fs = imgui.GetWindowDrawList(), imgui.GetFontSize();
    imgui.PushStyleColor(ImGuiCol_Text, shut and { 0.93, 0.89, 0.78, 0.55 } or { 0.93, 0.89, 0.78, 1 });
    for _, o in ipairs(path) do
        local _, y = imgui.GetCursorScreenPos();
        dl:AddTriangleFilled({ x + 1, y + fs / 2 - 4 }, { x + 1, y + fs / 2 + 4 }, { x + 6, y + fs / 2 }, shut and theme.fade(c.gold, 0.5) or c.gold);
        imgui.SetCursorScreenPos({ x + 12, y });
        imgui.TextUnformatted(o);
    end
    imgui.PopStyleColor();
    imgui.Dummy({ 1, 2 });
end

local function draw_gps(x, y, w, h)
    local dl = imgui.GetWindowDrawList();
    theme.box(dl, x, y, w, h);
    imgui.SetCursorScreenPos({ x + 8, y + 8 });
    if (imgui.BeginChild('##gps', { w - 14, h - 14 }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
        if (panel_title(gps, 'gps', gps.min and gps.target and ('Route: ' .. ui.zone_name(gps.target)) or 'Route', w - 22)) then gps.open = false; end
        if (gps.min) then imgui.EndChild(); return; end
        imgui.SetNextItemWidth(w - 34);
        imgui.InputTextWithHint('##destination', 'Where do you want to go?', gps.find, 64);
        local want = plain(gps.find[1]);
        if (want ~= '') then
            local n = 0;
            for _, r in ipairs(REGIONS) do
                for _, z in ipairs(r[2]) do
                    if (n < 40 and plain(ui.zone_name(z)):find(want, 1, true)) then
                        n = n + 1;
                        if (imgui.Selectable(('%s##d%d'):format(ui.zone_name(z), z), false)) then ui.plan(z); end
                    end
                end
            end
            if (n == 0) then imgui.TextUnformatted('No area with that name.'); end
        elseif (gps.target ~= nil) then
            imgui.PushTextWrapPos(w - 26);
            imgui.TextUnformatted('Destination: ' .. ui.zone_name(gps.target));
            if (gps.npc ~= nil) then
                imgui.TextUnformatted(('Look for %s at %s.'):format(gps.npc.name, maps.grid(maps.project(maps.get(gps.npc.z, gps.npc.npc[3][1]), gps.npc.npc[1], gps.npc.npc[2]))));
            end
            if (gps.target == here.zone) then
                imgui.TextUnformatted('You are already in this area.');
                if (gps.npc ~= nil and imgui.Button('End route##npc')) then gps.target, gps.npc = nil, nil; end
            elseif (gps.list == nil or #gps.list == 0) then
                imgui.TextUnformatted('No path found. This area may have a special entrance, or need a teleport you have not unlocked yet.');
            else
                draw_route_filter(w);
                local shown = 0;
                for i, r in ipairs(gps.list) do
                    if (route_shown(r)) then draw_route_row(i, r); shown = shown + 1; end
                end
                if (shown == 0) then
                    imgui.TextUnformatted(ui.cfg.route_show == 'locked' and 'No locked routes to this area.' or 'No route with what you have unlocked. See Locked for what is missing.');
                end
                imgui.Separator();
                local r = gps.list[gps.pick];
                local steps = route_shown(r) and r.steps or { };
                if (r.lock ~= nil and #steps > 0) then
                    imgui.PushStyleColor(ImGuiCol_Text, { 1.00, 0.80, 0.43, 1 });
                    imgui.TextUnformatted('To use this route:');
                    imgui.PopStyleColor();
                    for _, m in ipairs(r.missing) do imgui.TextUnformatted('- ' .. unlock_text(m)); end
                    imgui.Separator();
                end
                for i, st in ipairs(steps) do
                    local icon, a, b = step_text(st);
                    if (st.kind == 'warp' and travel.state(st.p) ~= 'open') then icon = ICON_FA_LOCK; end
                    local px, py = imgui.GetCursorScreenPos();
                    if (imgui.InvisibleButton('##step' .. i, { w - 34, 38 })) then show_step(st); end
                    local cdl = imgui.GetWindowDrawList();
                    if (imgui.IsItemHovered()) then
                        cdl:AddRectFilled({ px, py }, { px + w - 34, py + 38 }, c.panel_hot, 5);
                        local lines = { { ('%d. %s'):format(i, a), WHITE }, { b, DIM } };
                        if (st.kind == 'warp') then menu_lines(lines, st.p); end
                        lines[#lines + 1] = { 'Click to view on the map', GOOD };
                        tip(lines);
                    end
                    cdl:PushClipRect({ px, py }, { px + w - 34, py + 38 }, true);
                    cdl:AddIcon(px + 13, py + 11, c.gold, icon);
                    cdl:AddText({ px + 26, py + 2 }, r.lock and theme.fade(c.text, 0.6) or c.text, ('%d. %s'):format(i, a));
                    cdl:AddText({ px + 26, py + 19 }, r.lock and theme.fade(c.dim, 0.65) or c.dim, b);
                    cdl:PopClipRect();
                    if (st.kind == 'warp') then
                        draw_menu_path(st.p, px + 26, w, r.lock ~= nil);
                        local ok = travel.check(st.p);
                        if (ok and imgui.Button('Teleport now##t' .. i)) then teleport(st.p); end
                    end
                end
                for _, n in ipairs(#steps > 0 and r.needs or { }) do
                    imgui.PushStyleColor(ImGuiCol_Text, { 1.00, 0.80, 0.43, 1 });
                    imgui.TextUnformatted('May require: ' .. n);
                    imgui.PopStyleColor();
                end
                if (next(travel.db.seen) == nil) then
                    imgui.TextUnformatted('No teleports used: open a Home Point menu once to include yours.');
                end
                if (imgui.Button('End route')) then gps.on, gps.list, gps.target, gps.npc = nil, nil, nil, nil; end
            end
            imgui.PopTextWrapPos();
        else
            imgui.PushTextWrapPos(w - 26);
            imgui.TextUnformatted('Type an area name. The route starts where you are. Routes that need a teleport you do not have yet show a lock.');
            imgui.PopTextWrapPos();
        end
    end
    imgui.EndChild();
end

---------------------------------------------------------------------------------------------------
-- Teleport list: the unlocked ones and, in "This map", also the missing ones
---------------------------------------------------------------------------------------------------

local STATE_ORDER = { open = 1, locked = 2, unknown = 3 };

local function build_list()
    local all = tab == 'map' and not ui.cfg.only_open;
    local key = ('%s|%s|%d|%d|%s'):format(tab, find[1], travel.rev, tab == 'map' and view.zone or 0, tostring(all));
    if (list_cache.key == key) then return list_cache.list; end
    local list, want = { }, plain(find[1]);
    for _, p in ipairs(travel.points) do
        if (p.key and (tab == 'all' or p.s == tab or (tab == 'map' and p.z == view.zone)) and (all or travel.state(p) == 'open')) then
            local zone, st = ui.zone_name(p.z), travel.state(p);
            if (want == '' or plain(zone .. p.n):find(want, 1, true)) then
                list[#list + 1] = { p = p, zone = zone, st = st, o = STATE_ORDER[st] };
            end
        end
    end
    local rank = { };
    for i, s in ipairs(travel.order) do rank[s] = i; end
    table.sort(list, function (a, b)
        if (a.o ~= b.o) then return a.o < b.o; end
        if (a.zone ~= b.zone) then return a.zone < b.zone; end
        if (a.p.s ~= b.p.s) then return rank[a.p.s] < rank[b.p.s]; end
        return a.p.id < b.p.id;
    end);
    list_cache.key, list_cache.list = key, list;
    return list;
end

local function learned(sys)
    local s = travel.systems[sys];
    for k in pairs(travel.db.seen) do
        if (k == sys or (s.localz and k:sub(1, 3) == sys .. '|')) then return true; end
    end
    return false;
end

local function draw_tabs(x, y, w)
    local dl = imgui.GetWindowDrawList();
    local cx = x;
    local function chip(id, label, sys, hint)
        local tw = label and imgui.CalcTextSize(label) or 0;
        local cw = sys and 30 or tw + 18;
        imgui.SetCursorScreenPos({ cx, y });
        if (imgui.InvisibleButton('##tab' .. id, { cw, 24 })) then tab = id; end
        local hot, on = imgui.IsItemHovered(), tab == id;
        dl:AddRectFilled({ cx, y }, { cx + cw, y + 24 }, on and c.btn_on or (hot and c.panel_hot or c.chip), 12);
        if (on) then dl:AddRect({ cx, y }, { cx + cw, y + 24 }, c.gold, 12, 0, 1); end
        if (sys) then
            theme.icon(dl, sys, cx + cw / 2, y + 12, 8, learned(sys) and 'open' or 'unknown');
        else
            dl:AddText({ cx + 9, y + 12 - imgui.GetFontSize() / 2 }, on and c.gold or c.text, label);
        end
        if (hot) then
            local lines = { { hint, WHITE } };
            if (sys and not learned(sys)) then
                lines[2] = { ('Unlocks not known yet. Open a %s menu once.'):format(travel.systems[sys].name), WARN };
            end
            tip(lines);
        end
        cx = cx + cw + 5;
    end
    chip('all', 'All', nil, 'All unlocked teleports');
    chip('map', 'This map', nil, 'All the teleports on the map being shown, unlocked or not');
    for _, s in ipairs(travel.order) do
        if (travel.systems[s].go) then chip(s, nil, s, travel.systems[s].name); end
    end

    local left = x + w - cx - 4;
    if (left > 70) then
        local sw = math.min(left, 210);
        imgui.SetCursorScreenPos({ x + w - sw, y + 1 });
        imgui.SetNextItemWidth(sw);
        imgui.InputTextWithHint('##search', 'Search teleports', find, 64);
    end
end

local function draw_list(x, y, w, h)
    local dl = imgui.GetWindowDrawList();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, c.list, 6);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.fade(c.frame_light, 0.45), 6, 0, 1);
    imgui.SetCursorScreenPos({ x + 4, y + 4 });
    if (imgui.BeginChild('##list', { w - 8, h - 8 }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
        local list = build_list();
        if (#list == 0) then
            imgui.SetCursorPos({ 8, 6 });
            imgui.PushTextWrapPos(w - 24);
            local any = next(travel.db.seen) ~= nil;
            if (tab == 'map' and find[1] == '' and (any or not ui.cfg.only_open)) then
                imgui.TextUnformatted(ui.cfg.only_open and 'No unlocked teleports on this map.' or 'There are no teleports on this map.');
            elseif (find[1] ~= '' or (any and (tab == 'all' or tab == 'map' or learned(tab)))) then
                imgui.TextUnformatted(tab == 'map' and not ui.cfg.only_open and 'No teleports match this filter.' or 'No unlocked teleports match this filter.');
            else
                local who = (tab ~= 'all' and tab ~= 'map') and travel.systems[tab].name or 'Home Point, Survival Guide, Waypoint and any others you use';
                imgui.TextUnformatted(('Your unlocks are not known yet. Open this menu once: %s. The list will show up here and is saved for this character.'):format(who));
            end
            imgui.PopTextWrapPos();
        else
            local cdl     = imgui.GetWindowDrawList();
            local aw      = w - 8 - 14;
            local cols    = math.max(1, math.floor(aw / 270));
            local cw, rh  = math.floor(aw / cols), 24;
            local rows    = math.ceil(#list / cols);
            local ox, oy  = imgui.GetCursorScreenPos();
            local top     = math.floor(imgui.GetScrollY() / rh);
            for r = top, math.min(rows - 1, top + math.ceil(h / rh) + 1) do
                for k = 0, cols - 1 do
                    local it = list[r * cols + k + 1];
                    if (it ~= nil) then
                        local p, px, py = it.p, ox + k * cw, oy + r * rh;
                        local have     = it.st == 'open';
                        local go, side = have and travel.check(p), have and travel.on and 34 or 4;
                        imgui.SetCursorScreenPos({ px, py });
                        if (imgui.InvisibleButton('##p' .. p.id, { cw - side, rh - 2 })) then goto_point(p); end
                        local hot = imgui.IsItemHovered();
                        if (hot or picked == p) then
                            cdl:AddRectFilled({ px, py }, { px + cw - 4, py + rh - 2 }, hot and c.row_hot or c.row_on, 5);
                        end
                        if (hot) then
                            local lines = { { it.zone, WHITE }, { p.n, DIM } };
                            if (it.st == 'locked') then lines[3] = { 'Not unlocked yet', WARN };
                            elseif (it.st == 'unknown') then lines[3] = { ('Not known yet. Open a %s menu once.'):format(travel.systems[p.s].name), WARN }; end
                            menu_lines(lines, p);
                            lines[#lines + 1] = { 'Click to view on the map', DIM };
                            tip(lines);
                        end
                        theme.icon(cdl, p.s, px + 13, py + rh / 2 - 1, 8, have and 'open' or 'off');
                        local tx, ty = px + 28, py + rh / 2 - 1 - imgui.GetFontSize() / 2;
                        if (not have) then
                            -- padlock: not unlocked yet; "?": the menu of that system has not been opened yet
                            if (it.st == 'locked') then
                                imgui.push_icon(15);
                                cdl:AddIcon(px + 34, py + rh / 2 - 1, c.gold, ICON_FA_LOCK);
                                imgui.pop_icon();
                            else
                                cdl:AddText({ px + 34 - imgui.CalcTextSize('?') / 2, ty }, c.gold, '?');
                            end
                            tx = px + 46;
                        end
                        cdl:PushClipRect({ px, py }, { px + cw - side - 2, py + rh }, true);
                        cdl:AddText({ tx, ty }, have and c.text or theme.fade(c.text, 0.5), it.zone);
                        local tw = imgui.CalcTextSize(it.zone);
                        local short = p.s == 'hp' and p.n:match('#%d+') or (p.s == 'sg' and '' or p.n);
                        if (short ~= p.a) then cdl:AddText({ tx + 6 + tw, ty }, have and c.dim or theme.fade(c.dim, 0.55), short); end
                        cdl:PopClipRect();
                        if (have and travel.on) then
                            if (icon_button('##go' .. p.id, px + cw - 32, py + 1, 26, rh - 4, ICON_FA_PAPER_PLANE, nil, go, not go)) then teleport(p); end
                            if (imgui.IsItemHovered()) then point_tip(p); end
                        end
                    end
                end
            end
            imgui.SetCursorScreenPos({ ox, oy + rows * rh - 1 });
            imgui.Dummy({ 1, 1 });
        end
    end
    imgui.EndChild();
end

---------------------------------------------------------------------------------------------------
-- Leveling Guidance
---------------------------------------------------------------------------------------------------

-- The list follows the BG Wiki page: section (Level 50-70), range (Level 55-60) and the camps of each one.
local SECS = GUIDE.secs;

local function range(a, z) return a == z and tostring(a) or ('%d-%d'):format(a, z); end

local function my_level() return clamp(travel.level(), 1, 99); end

-- Section of the character: at 50, the one that starts at 50 already applies.
local function my_section()
    local at, me = 1, my_level();
    for i, sec in ipairs(SECS) do if (me >= sec.a) then at = i; end end
    return at;
end

local SENSES = { { 's', 'sight' }, { 'o', 'sound' }, { 'c', 'scent' }, { 'h', 'low HP' }, { 'm', 'magic' } };

local function senses(d)
    if (d:find('p', 1, true)) then return 'does not attack first'; end
    local t, link = { }, d:find('l', 1, true) ~= nil;
    for _, k in ipairs(SENSES) do if (d:find(k[1], 1, true)) then t[#t + 1] = k[2]; end end
    if (#t == 0) then return link and 'links' or ''; end
    return 'detects by ' .. table.concat(t, ' and ') .. (link and ', links' or '');
end

local function foe(m) return m[2] > 0 and ('%s (%s)'):format(m[1], range(m[2], m[3])) or m[1]; end

local function foes(camp)
    local t = { };
    for _, m in ipairs(camp.m) do t[#t + 1] = foe(m); end
    return table.concat(t, ', ');
end

local function camp_tip(k)
    local lines = { { ('%s, level %s'):format(ui.zone_name(k.z), range(k.a, k.b)), WHITE }, { k.q .. (k.w ~= '' and ('. ' .. k.w) or ''), DIM } };
    for _, m in ipairs(k.m) do
        local d = senses(m[4]);
        lines[#lines + 1] = { foe(m) .. (d ~= '' and (': ' .. d) or ''), WHITE };
    end
    if (k.t) then lines[#lines + 1] = { k.t, DIM }; end
    for i, m in ipairs(k.o or { }) do
        lines[#lines + 1] = { (i == 1 and 'Beware of ' or 'and ') .. ('%s: %s'):format(m[1], senses(m[2])), WARN };
    end
    if (k.tr) then lines[#lines + 1] = { 'Training pages: ' .. k.tr, DIM }; end
    if (k.r) then lines[#lines + 1] = { ('Records of Eminence: Combat (Region) > Combat (%s) > Conflict: %s'):format(k.r, ui.zone_name(k.z)), DIM }; end
    lines[#lines + 1] = { 'Click to view on the map', GOOD };
    tip(lines);
end

-- Lines of the list, with the height of each one. Searching opens everything and hides what does not match.
local function camp_rows()
    local want, rows, y = plain(lvl.find[1]), { }, 0;
    local function add(kind, h, t) t.kind, t.y, t.h = kind, y, h; rows[#rows + 1] = t; y = y + h; end
    if (want == '') then add('tips', 24, { text = 'EXP tips', list = GUIDE.tips }); end
    for i, sec in ipairs(SECS) do
        local subs, by = { }, { };
        for _, k in ipairs(GUIDE.camps) do
            if (k.s == i and (want == '' or plain(ui.zone_name(k.z) .. foes(k)):find(want, 1, true))) then
                local id = ('%d|%d-%d'):format(i, k.a, k.b);
                if (by[id] == nil) then by[id] = { id = id, a = k.a, b = k.b, list = { } }; subs[#subs + 1] = by[id]; end
                table.insert(by[id].list, k);
            end
        end
        if (#subs > 0) then
            local open = want ~= '' or lvl.open[i] == true;
            add('sec', 28, { i = i, sec = sec, on = open });
            if (open) then
                for _, sub in ipairs(subs) do
                    local shown = want ~= '' or not lvl.shut[sub.id];
                    add('sub', 24, { sub = sub, on = shown });
                    if (shown) then for _, k in ipairs(sub.list) do add('camp', 40, { k = k }); end end
                end
                if (want == '') then add('tips', 24, { text = 'First time leveling up?', list = sec.tips, inner = true }); end
            end
        end
    end
    return rows, y;
end

local function show_camp(k)
    lvl.camp = k;
    ui.goto_zone(k.z, k.f);
    local x, y = 0, 0;
    for _, q in ipairs(k.c) do x, y = x + q[1] * 32, y + q[2] * 32; end
    if (#k.c > 0) then view.x, view.y, view.zoom = x / #k.c, y / #k.c, 1.5; end
end

-- Opens a single section and scrolls the list to it.
local function pick_band(id)
    lvl.band, lvl.open, lvl.find[1] = id, { [id == 'me' and my_section() or id] = true }, '';
    lvl.jump = true;
end

local function draw_bands(x, y, w)
    local dl, cx = imgui.GetWindowDrawList(), x;
    local mine   = ('My level: %d'):format(my_level());
    -- Wide fonts get less padding in the buttons, so that the search box fits on the same line.
    local sum = imgui.CalcTextSize(mine);
    for _, sec in ipairs(SECS) do sum = sum + imgui.CalcTextSize(range(sec.a, sec.b)); end
    local pad = clamp((w - 116 - sum) / (#SECS + 1) - 3, 6, 14);
    local function chip(id, label, hint)
        local cw = imgui.CalcTextSize(label) + pad;
        imgui.SetCursorScreenPos({ cx, y });
        if (imgui.InvisibleButton('##range' .. tostring(id), { cw, 24 })) then pick_band(id); end
        local hot, on = imgui.IsItemHovered(), lvl.band == id;
        dl:AddRectFilled({ cx, y }, { cx + cw, y + 24 }, on and c.btn_on or (hot and c.panel_hot or c.chip), 12);
        if (on) then dl:AddRect({ cx, y }, { cx + cw, y + 24 }, c.gold, 12, 0, 1); end
        dl:AddText({ cx + pad / 2, y + 12 - imgui.GetFontSize() / 2 }, on and c.gold or c.text, label);
        if (hot) then tip({ { hint, WHITE } }); end
        cx = cx + cw + 3;
    end
    chip('me', mine, 'Good areas for your current job');
    for i, sec in ipairs(SECS) do chip(i, range(sec.a, sec.b), 'Open ' .. sec.n); end
    local left = x + w - cx - 4;
    if (left > 60) then
        local sw = math.min(left, 180);
        imgui.SetCursorScreenPos({ x + w - sw, y + 1 });
        imgui.SetNextItemWidth(sw);
        imgui.InputTextWithHint('##search_camp', 'Area or enemy', lvl.find, 64);
    end
end

local function fold_mark(dl, x, y, open, col)
    if (open) then dl:AddTriangleFilled({ x - 5, y - 3 }, { x + 5, y - 3 }, { x, y + 4 }, col);
    else dl:AddTriangleFilled({ x - 3, y - 5 }, { x - 3, y + 5 }, { x + 4, y }, col); end
end

local function draw_camp(cdl, k, ox, py, rw, i)
    local fs = imgui.GetFontSize();
    imgui.SetCursorScreenPos({ ox + 28, py });
    if (imgui.InvisibleButton('##camp' .. i, { rw - 106, 38 })) then show_camp(k); end
    local hot = imgui.IsItemHovered();
    if (hot or lvl.camp == k) then cdl:AddRectFilled({ ox + 28, py }, { ox + rw - 80, py + 38 }, hot and c.row_hot or c.row_on, 5); end
    cdl:PushClipRect({ ox + 28, py }, { ox + rw - 82, py + 40 }, true);
    local zn = ui.zone_name(k.z);
    local tx = ox + 46 + imgui.CalcTextSize(zn);
    cdl:AddText({ ox + 36, py + 3 }, c.text, zn);
    cdl:AddText({ tx, py + 3 }, c.cyan, k.q);
    cdl:AddText({ tx + 10 + imgui.CalcTextSize(k.q), py + 3 }, c.dim, k.w);
    cdl:AddText({ ox + 36, py + 5 + fs }, c.dim, foes(k));
    cdl:PopClipRect();
    if (hot) then camp_tip(k); end
    imgui.SetCursorScreenPos({ ox + rw - 72, py + 7 });
    if (imgui.Button(('Route##rc%d'):format(i), { 66, 24 })) then show_camp(k); ui.plan(k.z); end
end

local function draw_camps(x, y, w, h)
    local dl = imgui.GetWindowDrawList();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, c.list, 6);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.fade(c.frame_light, 0.45), 6, 0, 1);
    -- "My level" follows the job: when the section changes, the new one opens.
    if (lvl.band == 'me' and lvl.mine ~= my_section()) then lvl.mine = my_section(); pick_band('me'); end
    imgui.SetCursorScreenPos({ x + 4, y + 4 });
    if (imgui.BeginChild('##camps', { w - 8, h - 8 }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
        local rows, total = camp_rows();
        local me = my_level();
        if (#rows == 0) then
            imgui.SetCursorPos({ 8, 6 });
            imgui.TextUnformatted('No areas match this filter.');
        else
            if (lvl.jump) then
                local to;
                for _, r in ipairs(rows) do
                    if (r.kind == 'sec' and r.on and to == nil) then to = r.y; end
                    if (lvl.band == 'me' and r.kind == 'sub' and me >= r.sub.a and me <= r.sub.b) then to = r.y - 28; break; end
                end
                imgui.SetScrollY(to or 0);
                lvl.jump = false;
            end
            local cdl, rw, fs = imgui.GetWindowDrawList(), w - 24, imgui.GetFontSize();
            local ox, oy = imgui.GetCursorScreenPos();
            local top    = imgui.GetScrollY();
            -- The section title stays at the top while the list scrolls. The button comes before the lines so it gets the click.
            local pin, pin_hot;
            for _, r in ipairs(rows) do if (r.kind == 'sec' and r.y < top) then pin = r.on and r or nil; end end
            if (pin ~= nil) then
                imgui.SetCursorScreenPos({ ox, oy + top });
                if (imgui.InvisibleButton('##section', { rw - 6, 26 }) and lvl.find[1] == '') then lvl.open[pin.i] = false; imgui.SetScrollY(pin.y); end
                pin_hot = imgui.IsItemHovered();
                cdl:PushClipRect({ ox, oy + top + 28 }, { ox + rw, oy + top + h }, true);
            end
            for i, r in ipairs(rows) do
                if (r.y + r.h > top - 40 and r.y < top + h + 40) then
                    local py = oy + r.y;
                    local ty = py + r.h / 2 - 1 - fs / 2;
                    if (r.kind == 'camp') then
                        draw_camp(cdl, r.k, ox, py, rw, i);
                    else
                        local ind = r.kind == 'sec' and 0 or ((r.kind == 'sub' or r.inner) and 14 or 0);
                        imgui.SetCursorScreenPos({ ox + ind, py });
                        local hit = imgui.InvisibleButton('##row' .. i, { rw - 6 - ind, r.h - 2 });
                        local hot = imgui.IsItemHovered();
                        if (r.kind == 'sec') then
                            if (hit and lvl.find[1] == '') then lvl.open[r.i] = not r.on; end
                            cdl:AddRectFilled({ ox, py }, { ox + rw - 6, py + r.h - 2 }, hot and c.panel_hot or c.chip, 5);
                            fold_mark(cdl, ox + 13, py + r.h / 2 - 1, r.on, c.gold);
                            cdl:AddText({ ox + 26, ty }, c.gold, r.sec.n);
                        elseif (r.kind == 'sub') then
                            if (hit and lvl.find[1] == '') then lvl.shut[r.sub.id] = r.on; end
                            if (hot) then cdl:AddRectFilled({ ox + ind, py }, { ox + rw - 6, py + r.h - 2 }, c.row_hot, 5); end
                            fold_mark(cdl, ox + 24, py + r.h / 2 - 1, r.on, c.text);
                            local label = 'Level ' .. range(r.sub.a, r.sub.b);
                            cdl:AddText({ ox + 36, ty }, c.white, label);
                            if (me >= r.sub.a and me <= r.sub.b) then cdl:AddText({ ox + 46 + imgui.CalcTextSize(label), ty }, c.good, 'your level'); end
                        else
                            cdl:AddText({ ox + ind + 8, ty }, hot and c.white or c.cyan, r.text);
                            if (hot) then
                                local lines = { };
                                for n, text in ipairs(r.list) do lines[#lines + 1] = { text, n % 2 == 1 and WHITE or DIM }; end
                                tip(lines);
                            end
                        end
                    end
                end
            end
            if (pin ~= nil) then
                local py = oy + top;
                cdl:PopClipRect();
                cdl:AddRectFilled({ ox, py }, { ox + rw - 6, py + 26 }, pin_hot and c.panel_hot or c.chip, 5);
                fold_mark(cdl, ox + 13, py + 13, true, c.gold);
                cdl:AddText({ ox + 26, py + 13 - fs / 2 }, c.gold, pin.sec.n);
            end
            imgui.SetCursorScreenPos({ ox, oy + total - 1 });
            imgui.Dummy({ 1, 1 });
        end
    end
    imgui.EndChild();
end

---------------------------------------------------------------------------------------------------
-- Shops
---------------------------------------------------------------------------------------------------

-- "K-9" of the vendor on its own map.
local function shop_grid(s)
    if (s.grid == nil) then
        local m = maps.get(s.z, s.npc[3][1]);
        s.grid = '';
        if (m ~= nil) then s.grid = maps.grid(maps.project(m, s.npc[1], s.npc[2])) or ''; end
    end
    return s.grid;
end

local function shop_place(s)
    local g = shop_grid(s);
    return ui.zone_name(s.z) .. (g ~= '' and (' (%s)'):format(g) or '');
end

local function open_shop(s, item, move)
    shop.sel, shop.item, shop.find[1], shop.jump = s, item, '', item ~= nil;
    show_panel(shop);
    if (move) then
        local f = has(s.npc[3], view.floor) and s.z == view.zone and view.floor or s.npc[3][1];
        ui.goto_zone(s.z, f, s.npc[1], s.npc[2], math.max(view.zoom, 3));
        follow = false;
    end
end

local function shop_route(s)
    ui.plan(s.z, s);
end

local function item_tip(s, row)
    local it = shops.item(row[1]);
    local lines = { { it.name, WHITE } };
    if (it.level > 0) then lines[#lines + 1] = { ('Lv %d  %s'):format(it.level, it.jobs), DIM }; end
    if (it.desc ~= '') then lines[#lines + 1] = { it.desc, DIM }; end
    lines[#lines + 1] = { shops.price(s, row), GOOD };
    local cond = shops.condition(row);
    if (cond ~= nil) then lines[#lines + 1] = { cond, WARN }; end
    tip(lines);
end

local function item_icon(dl, id, x, y, size)
    dl:AddRectFilled({ x, y }, { x + size, y + size }, c.slot, 4);
    local tex = shops.icon(id);
    if (tex ~= nil) then dl:AddImage(tex, { x, y }, { x + size, y + size }, { 0, 0 }, { 1, 1 }, c.white); end
end

-- Vendor panel, next to the map.
local function draw_shop(x, y, w, h)
    local dl, s, fs = imgui.GetWindowDrawList(), shop.sel, imgui.GetFontSize();
    theme.box(dl, x, y, w, h);
    imgui.SetCursorScreenPos({ x + 8, y + 8 });
    if (imgui.BeginChild('##shop', { w - 14, h - 14 }, ImGuiChildFlags_None, bit.bor(ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse))) then
        local cdl    = imgui.GetWindowDrawList();
        local ox, oy = imgui.GetCursorScreenPos();
        local iw     = w - 22;
        if (panel_title(shop, 'loja', s.name, iw)) then shop.open, shop.sel = false, nil; end
        if (shop.min) then imgui.EndChild(); return; end
        cdl:PushClipRect({ ox, oy }, { ox + iw, oy + 27 + fs }, true);
        cdl:AddText({ ox, oy + 25 }, c.dim, shop_place(s));
        cdl:PopClipRect();
        imgui.SetCursorScreenPos({ ox, oy + fs + 30 });
        imgui.PushTextWrapPos(iw);
        imgui.PushStyleColor(ImGuiCol_Text, DIM);
        imgui.TextUnformatted(('%s, %d items'):format(s.kind, #s.stock));
        imgui.PopStyleColor();
        if (s.note ~= '') then
            imgui.PushStyleColor(ImGuiCol_Text, WARN);
            imgui.TextUnformatted(s.note);
            imgui.PopStyleColor();
        end
        imgui.PopTextWrapPos();
        if (s.z ~= here.zone and imgui.Button('Route to this NPC', { iw, 24 })) then shop_route(s); end
        if (#s.stock > 10) then
            imgui.SetNextItemWidth(iw);
            imgui.InputTextWithHint('##search_item', 'Search in this shop', shop.find, 64);
        end

        local list, want = { }, plain(shop.find[1]);
        for _, row in ipairs(s.stock) do
            if (want == '' or plain(shops.item(row[1]).name):find(want, 1, true)) then list[#list + 1] = row; end
        end
        local _, ly = imgui.GetCursorScreenPos();
        local lh    = oy + h - 14 - fs - 8 - ly;
        if (lh > 40 and imgui.BeginChild('##items', { iw, lh }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
            local idl, rh, rw = imgui.GetWindowDrawList(), 28, iw - 14;
            if (shop.jump) then
                shop.jump = false;
                for i, row in ipairs(list) do
                    if (row[1] == shop.item) then imgui.SetScrollY(math.max(0, (i - 3) * rh)); end
                end
            end
            local rx, ry = imgui.GetCursorScreenPos();
            local top    = math.floor(imgui.GetScrollY() / rh);
            for i = top + 1, math.min(#list, top + math.ceil(lh / rh) + 1) do
                local row, py = list[i], ry + (i - 1) * rh;
                imgui.SetCursorScreenPos({ rx, py });
                imgui.InvisibleButton('##item' .. i, { rw, rh - 2 });
                local hot = imgui.IsItemHovered();
                if (hot or row[1] == shop.item) then
                    idl:AddRectFilled({ rx, py }, { rx + rw, py + rh - 2 }, hot and c.row_hot or c.row_on, 5);
                end
                item_icon(idl, row[1], rx + 2, py + 2, 22);
                local price = shops.price(s, row);
                local pw    = imgui.CalcTextSize(price);
                local ty    = py + rh / 2 - 1 - fs / 2;
                idl:AddText({ rx + rw - pw - 4, ty }, c.gold, price);
                idl:PushClipRect({ rx, py }, { rx + rw - pw - 10, py + rh }, true);
                idl:AddText({ rx + 30, ty }, shops.condition(row) and type(row[3]) ~= 'number' and c.warn or c.text, shops.item(row[1]).name);
                idl:PopClipRect();
                if (hot) then item_tip(s, row); end
            end
            imgui.SetCursorScreenPos({ rx, ry + math.max(1, #list) * rh - 1 });
            imgui.Dummy({ 1, 1 });
            if (#list == 0) then idl:AddText({ rx + 4, ry + 4 }, c.dim, 'No items match this filter.'); end
        end
        if (lh > 40) then imgui.EndChild(); end
        cdl:AddText({ ox, oy + h - 14 - fs - 4 }, c.dim, 'Approximate items and prices');
    end
    imgui.EndChild();
end

local function shop_list()
    local key = ('%s|%s|%d'):format(shop.scope, shop.search[1], shop.scope == 'map' and view.zone or 0);
    if (shop.key == key) then return shop.list; end
    local zone = shop.scope == 'map' and view.zone or nil;
    local list;
    if (plain(shop.search[1]) ~= '') then
        list = shops.search(shop.search[1], zone);
    else
        list = { };
        for _, s in ipairs(shops.all) do
            if (zone == nil or s.z == zone) then list[#list + 1] = { s = s }; end
        end
        table.sort(list, function (a, b)
            if (a.s.z ~= b.s.z) then return ui.zone_name(a.s.z) < ui.zone_name(b.s.z); end
            return a.s.name < b.s.name;
        end);
    end
    shop.key, shop.list = key, list;
    return list;
end

local function draw_shop_tabs(x, y, w)
    local dl, cx = imgui.GetWindowDrawList(), x;
    for _, o in ipairs({ { 'all', 'All areas', 'Shops of every area' }, { 'map', 'This map', 'Only shops on the map being shown' } }) do
        local cw = imgui.CalcTextSize(o[2]) + 18;
        imgui.SetCursorScreenPos({ cx, y });
        if (imgui.InvisibleButton('##scope' .. o[1], { cw, 24 })) then shop.scope = o[1]; end
        local hot, on = imgui.IsItemHovered(), shop.scope == o[1];
        dl:AddRectFilled({ cx, y }, { cx + cw, y + 24 }, on and c.btn_on or (hot and c.panel_hot or c.chip), 12);
        if (on) then dl:AddRect({ cx, y }, { cx + cw, y + 24 }, c.gold, 12, 0, 1); end
        dl:AddText({ cx + 9, y + 12 - imgui.GetFontSize() / 2 }, on and c.gold or c.text, o[2]);
        if (hot) then tip({ { o[3], WHITE } }); end
        cx = cx + cw + 5;
    end
    local sw = math.min(x + w - cx - 4, 300);
    imgui.SetCursorScreenPos({ x + w - sw, y + 1 });
    imgui.SetNextItemWidth(sw);
    imgui.InputTextWithHint('##search_shop', 'Search an item or NPC', shop.search, 64);
end

local function draw_shop_list(x, y, w, h)
    local dl = imgui.GetWindowDrawList();
    dl:AddRectFilled({ x, y }, { x + w, y + h }, c.list, 6);
    dl:AddRect({ x, y }, { x + w, y + h }, theme.fade(c.frame_light, 0.45), 6, 0, 1);
    imgui.SetCursorScreenPos({ x + 4, y + 4 });
    if (imgui.BeginChild('##shops', { w - 8, h - 8 }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
        local list = shop_list();
        if (shop.shown ~= list) then shop.shown = list; imgui.SetScrollY(0); end
        if (#list == 0) then
            imgui.SetCursorPos({ 8, 6 });
            imgui.TextUnformatted(plain(shop.search[1]) == '' and 'No shops on this map.' or 'No item or NPC matches this search.');
        else
            local cdl, rh, rw, fs = imgui.GetWindowDrawList(), 40, w - 24, imgui.GetFontSize();
            local ox, oy = imgui.GetCursorScreenPos();
            local top    = math.floor(imgui.GetScrollY() / rh);
            for i = top + 1, math.min(#list, top + math.ceil(h / rh) + 1) do
                local e, py = list[i], oy + (i - 1) * rh;
                local s, id = e.s, e.row and e.row[1] or nil;
                imgui.SetCursorScreenPos({ ox, py });
                if (imgui.InvisibleButton('##vendor' .. i, { rw - 78, rh - 2 })) then open_shop(s, id, true); end
                local hot = imgui.IsItemHovered();
                if (hot or (shop.sel == s and shop.item == id)) then
                    cdl:AddRectFilled({ ox, py }, { ox + rw - 80, py + rh - 2 }, hot and c.row_hot or c.row_on, 5);
                end
                cdl:PushClipRect({ ox, py }, { ox + rw - 82, py + rh }, true);
                if (id ~= nil) then
                    item_icon(cdl, id, ox + 5, py + 6, 26);
                    cdl:AddText({ ox + 40, py + 3 }, c.text, e.name);
                    cdl:AddText({ ox + 50 + imgui.CalcTextSize(e.name), py + 3 }, c.gold, shops.price(s, e.row));
                    cdl:AddText({ ox + 40, py + 5 + fs }, c.dim, s.name .. ', ' .. shop_place(s));
                else
                    theme.dot(cdl, ox + 18, py + 19, s.npc[6], 5);
                    cdl:AddText({ ox + 40, py + 3 }, c.text, s.name);
                    cdl:AddText({ ox + 40, py + 5 + fs }, c.dim, ('%s, %s, %d items'):format(shop_place(s), s.kind, #s.stock));
                end
                cdl:PopClipRect();
                if (hot) then
                    if (id ~= nil) then item_tip(s, e.row); else tip({ { s.name, WHITE }, { s.note ~= '' and s.note or s.kind, DIM }, { 'Click to see what they sell', GOOD } }); end
                end
                imgui.SetCursorScreenPos({ ox + rw - 72, py + 7 });
                if (imgui.Button(('Route##rl%d'):format(i), { 66, 24 })) then open_shop(s, id, true); shop_route(s); end
            end
            imgui.SetCursorScreenPos({ ox, oy + #list * rh - 1 });
            imgui.Dummy({ 1, 1 });
        end
    end
    imgui.EndChild();
end

-- Collapses the window to the title bar, or opens it again at the previous height.
function ui.compact(on)
    local cfg = ui.cfg;
    if ((cfg.compact or false) == on) then return; end
    if (on) then cfg.full_w, cfg.full_h = ui.size[1], ui.size[2]; else ui.grow = true; end
    cfg.compact, ui.dirty = on, true;
end

function ui.find_item(text)
    ui.compact(false);
    ui.cfg.page, ui.cfg.list, ui.open[1], ui.dirty = 'shop', true, true, true;
    shop.scope, shop.search[1] = 'all', text;
end

---------------------------------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------------------------------

function ui.set_scale(k)
    k = clamp(math.floor(k * 20 + 0.5) / 20, imgui.MIN, imgui.MAX);
    if (k ~= ui.cfg.scale) then ui.cfg.scale = k; ui.dirty = true; end
    return k;
end

local function draw_options()
    local cfg = ui.cfg;
    local dl = imgui.GetWindowDrawList();
    imgui.TextUnformatted('Window style');
    local on = { cfg.style < 1 or cfg.style > 8 };
    if (imgui.Checkbox('Same as the game', on)) then
        cfg.style = on[1] and skin.FOLLOW or (theme.type or 1);
        ui.dirty = true;
    end
    local ox, oy = imgui.GetCursorScreenPos();
    for n = 1, 8 do
        local px, py = ox + ((n - 1) % 4) * 58, oy + math.floor((n - 1) / 4) * 34;
        imgui.SetCursorScreenPos({ px, py });
        if (imgui.InvisibleButton('##style' .. n, { 52, 30 })) then cfg.style = n; ui.dirty = true; end
        local hot = imgui.IsItemHovered();
        local e   = skin.get(n);
        if (e ~= nil) then
            dl:AddImage(e.bg.id, { px, py }, { px + 52, py + 30 }, { 0, 0 }, { 0.74, 0.43 }, c.white);
        else
            dl:AddRectFilled({ px, py }, { px + 52, py + 30 }, theme.rgba(0, 0, 0), 0);
        end
        local using = theme.type == n;
        dl:AddRect({ px, py }, { px + 52, py + 30 }, using and c.gold or (hot and c.white or c.frame_light), 0, 0, using and 2.5 or 1);
        local label = tostring(n);
        dl:AddText({ px + 26 - imgui.CalcTextSize(label) / 2, py + 15 - imgui.GetFontSize() / 2 }, c.white, label);
        if (hot) then tip({ { ('Window type %d of the game'):format(n), WHITE } }); end
    end
    imgui.SetCursorScreenPos({ ox, oy + 72 });
    imgui.TextUnformatted('Background opacity');
    imgui.SetNextItemWidth(226);
    on = { cfg.opacity * 100 };
    if (imgui.SliderFloat('##opacity', on, 30, 100, '%.0f%%')) then cfg.opacity = on[1] / 100; ui.dirty = true; end
    imgui.TextUnformatted('Font');
    imgui.SetNextItemWidth(226);
    if (imgui.BeginCombo('##font', cfg.font)) then
        for _, name in ipairs(fonts.names) do
            if (imgui.Selectable(name, name == cfg.font)) then cfg.font = name; ui.dirty = true; end
        end
        imgui.EndCombo();
    end
    imgui.Separator();
    imgui.TextUnformatted(('Window scale: %d%%'):format(math.floor(cfg.scale * 100 + 0.5)));
    if (imgui.Button('-##smaller', { 34, 24 })) then ui.set_scale(cfg.scale - 0.05); end
    imgui.SameLine();
    if (imgui.Button('+##larger', { 34, 24 })) then ui.set_scale(cfg.scale + 0.05); end
    imgui.SameLine();
    if (imgui.Button('Default##default', { 74, 24 })) then ui.set_scale(0.85); end
    on = { cfg.icon };
    imgui.TextUnformatted('Map icon size');
    imgui.SetNextItemWidth(226);
    if (imgui.SliderFloat('##icons', on, 0.7, 1.8, '%.1f')) then cfg.icon = on[1]; ui.dirty = true; end
    imgui.Separator();
    on = { cfg.uberwarp };
    if (imgui.Checkbox('Teleport with Uberwarp', on)) then cfg.uberwarp = on[1]; ui.dirty = true; end
    if (imgui.IsItemHovered()) then
        tip({ { 'Click an unlocked icon to teleport, when close to a travel point of the same kind', WHITE }, { 'Needs the Uberwarp plugin. When off, the map only shows what you have unlocked.', DIM } });
    end
    if (cfg.uberwarp) then
        on = { cfg.confirm };
        if (imgui.Checkbox('Confirm before teleporting', on)) then cfg.confirm = on[1]; ui.dirty = true; end
    end
    on = { cfg.only_open };
    if (imgui.Checkbox('Hide teleports I have not unlocked', on)) then cfg.only_open = on[1]; ui.dirty = true; end
    on = { cfg.lock };
    if (imgui.Checkbox('Lock the window in place', on)) then cfg.lock = on[1]; ui.dirty = true; end
end

---------------------------------------------------------------------------------------------------
-- Region, zone and floor menus
---------------------------------------------------------------------------------------------------

local function zone_item(z)
    if (imgui.Selectable(('%s##z%d'):format(ui.zone_name(z), z), z == view.zone)) then
        ui.goto_zone(z);
        imgui.CloseCurrentPopup();
    end
end

local function begin_popup(id, x, y)
    imgui.SetNextWindowPos({ x, y }, ImGuiCond_Appearing);
    imgui.PushStyleVar(ImGuiStyleVar_WindowPadding, { 10, 8 });
    local on = imgui.BeginPopup(id);
    imgui.PopStyleVar();
    if (on) then theme.popup(); end
    return on;
end

local function draw_header(x, y)
    local dl    = imgui.GetWindowDrawList();
    local reg   = region_of[view.zone];
    local list  = maps.zones[view.zone] or { };
    local floor = 1;
    for i, m in ipairs(list) do if (m.floor == view.floor) then floor = i; end end

    local rows = {
        { 'reg', reg and REGIONS[reg][1] or 'Other areas' },
        { 'zon', ui.zone_name(view.zone) },
    };
    if (#list > 1) then rows[3] = { 'flo', ('Map %d of %d'):format(floor, #list) }; end

    local w = 190;
    for _, r in ipairs(rows) do w = math.max(w, imgui.CalcTextSize(r[2]) + 44); end
    local rh = 24;
    dl:AddRectFilled({ x, y }, { x + w, y + #rows * rh + 8 }, c.panel, 7);
    dl:AddRect({ x, y }, { x + w, y + #rows * rh + 8 }, theme.fade(c.frame_light, 0.6), 7, 0, 1);
    for i, r in ipairs(rows) do
        local ry = y + 4 + (i - 1) * rh;
        imgui.SetCursorScreenPos({ x + 4, ry });
        if (imgui.InvisibleButton('##h' .. r[1], { w - 8, rh })) then
            find_zone[1] = '';
            imgui.OpenPopup('##pop' .. r[1]);
        end
        if (imgui.IsItemHovered()) then dl:AddRectFilled({ x + 4, ry }, { x + w - 4, ry + rh }, c.panel_hot, 5); end
        local ty = ry + rh / 2;
        dl:AddTriangleFilled({ x + 13, ty - 5 }, { x + 13, ty + 5 }, { x + 20, ty }, c.gold);
        dl:AddText({ x + 28, ty - imgui.GetFontSize() / 2 }, i == 3 and c.dim or c.text, r[2]);
    end

    if (view.zone ~= here.zone and region_of[view.zone] and (gps.on == nil or gps.on.target ~= view.zone)) then
        local ry = y + #rows * rh + 12;
        local s  = 'Route to here';
        local bw = imgui.CalcTextSize(s) + 42;
        imgui.SetCursorScreenPos({ x, ry });
        if (imgui.InvisibleButton('##route_here', { bw, 26 })) then ui.plan(view.zone); end
        dl:AddRectFilled({ x, ry }, { x + bw, ry + 26 }, imgui.IsItemHovered() and c.panel_hot or c.panel, 7);
        dl:AddRect({ x, ry }, { x + bw, ry + 26 }, theme.fade(c.frame_light, 0.6), 7, 0, 1);
        dl:AddIcon(x + 18, ry + 13, c.gold, ICON_FA_ROUTE);
        dl:AddText({ x + 32, ry + 13 - imgui.GetFontSize() / 2 }, c.text, s);
    end

    if (begin_popup('##popreg', x + w + 4, y)) then
        imgui.SetNextItemWidth(230);
        if (imgui.IsWindowAppearing()) then imgui.SetKeyboardFocusHere(); end
        imgui.InputTextWithHint('##search_zone', 'Search maps by name', find_zone, 64);
        if (imgui.BeginChild('##regs', { 230, 330 }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
            local want = plain(find_zone[1]);
            for i, r in ipairs(REGIONS) do
                if (want == '') then
                    if (imgui.Selectable(r[1], i == reg)) then
                        ui.goto_zone(r[2][1]);
                        imgui.CloseCurrentPopup();
                    end
                else
                    for _, z in ipairs(r[2]) do
                        if (plain(ui.zone_name(z)):find(want, 1, true)) then zone_item(z); end
                    end
                end
            end
        end
        imgui.EndChild();
        imgui.EndPopup();
    end
    if (begin_popup('##popzon', x + w + 4, y)) then
        local zs = reg and REGIONS[reg][2] or { view.zone };
        if (imgui.BeginChild('##zons', { 230, math.min(330, #zs * (imgui.GetFontSize() + 4) + 6) }, ImGuiChildFlags_None, ImGuiWindowFlags_None)) then
            for _, z in ipairs(zs) do zone_item(z); end
        end
        imgui.EndChild();
        imgui.EndPopup();
    end
    if (begin_popup('##popflo', x + w + 4, y)) then
        for i, m in ipairs(list) do
            local mark = (view.zone == here.zone and m.floor == here.floor) and '  (you are here)' or '';
            if (imgui.Selectable(('Map %d%s##f%d'):format(i, mark, m.floor), m.floor == view.floor)) then
                remember();
                view.floor = m.floor;
                follow = (view.zone == here.zone and m.floor == here.floor);
                imgui.CloseCurrentPopup();
            end
        end
        imgui.EndPopup();
    end
end

---------------------------------------------------------------------------------------------------
-- Buttons on the left
---------------------------------------------------------------------------------------------------

local function zoom_at(z, ax, ay, k)
    z = clamp(z, 1, ZOOM_MAX);
    if (z == 1 and view.zoom > 1) then view.free = false; end      -- zooming all the way out centers it again
    if (ax ~= nil) then
        -- keeps the point under the cursor still
        view.x = view.x + ax / k * (1 - view.zoom / z);
        view.y = view.y + ay / k * (1 - view.zoom / z);
    end
    view.zoom = z;
end

local function draw_strip(x, y, h)
    local cfg, b, gap = ui.cfg, 30, 5;
    local function toggle(id, icon, hint, key)
        if (icon_button(id, x, y, b, b, icon, hint, cfg[key])) then cfg[key] = not cfg[key]; ui.dirty = true; end
        y = y + b + gap;
    end
    local bottom = y + h;

    if (icon_button('##me', x, y, b, b, ICON_FA_LOCATION_CROSSHAIRS, 'Go to my position', follow)) then goto_player(); end
    y = y + b + gap;
    if (icon_button('##back', x, y, b, b, ICON_FA_ROTATE_LEFT, 'Back to the previous map', false, #history == 0)) then back(); end
    y = y + b + gap;

    local sh = clamp(bottom - y - 2 * 26 - 7 * (b + gap) - 14, 24, 190);
    if (icon_button('##zoom_in', x, y, b, 22, '+', 'Zoom in')) then zoom_at(view.zoom * 1.35); end
    y = y + 25;
    imgui.SetCursorScreenPos({ x + 6, y });
    local z = { math.log(view.zoom) / math.log(ZOOM_MAX) };
    if (imgui.VSliderFloat('##zoom', { 18, sh }, z, 0, 1, '')) then zoom_at(ZOOM_MAX ^ z[1]); end
    y = y + sh + 3;
    if (icon_button('##zoom_out', x, y, b, 22, '-', 'Zoom out')) then zoom_at(view.zoom / 1.35); end
    y = y + 22 + gap + 4;

    if (icon_button('##route', x, y, b, b, ICON_FA_ROUTE, 'Route: how to get to an area', gps.open)) then
        if (gps.open and not gps.min) then gps.open = false; else show_panel(gps); end
    end
    y = y + b + gap;
    toggle('##npcs', ICON_FA_USERS, cfg.npcs and 'Hide NPCs' or 'Show NPCs', 'npcs');
    toggle('##nms', ICON_FA_SKULL, cfg.nms and 'Hide notorious monsters' or 'Show notorious monsters', 'nms');
    toggle('##boxes', ICON_FA_BOX, cfg.boxes and 'Hide chests, coffers and lost articles' or 'Show chests, coffers and lost articles', 'boxes');
    toggle('##labels', ICON_FA_FONT, 'Show exit names on the map', 'labels');
    if (icon_button('##leg', x, y, b, b, ICON_FA_LAYER_GROUP, 'Choose what shows on the map')) then imgui.OpenPopup('##layers'); end
    local ly = y;
    y = y + b + gap;
    toggle('##lock', cfg.lock and ICON_FA_LOCK or ICON_FA_LOCK_OPEN, cfg.lock and 'Window locked: click to unlock' or 'Lock the window in place', 'lock');

    if (begin_popup('##layers', x + b + 8, math.max(0, ly - 560))) then
        imgui.TextUnformatted('Show on the map');
        imgui.Separator();
        for _, s in ipairs(travel.order) do
            local px, py = imgui.GetCursorScreenPos();
            theme.icon(imgui.GetWindowDrawList(), s, px + 10, py + 11, 9, 'open');
            imgui.SetCursorScreenPos({ px + 26, py });
            local on = { not cfg.hidden[s] };
            if (imgui.Checkbox(travel.systems[s].name .. '##leg' .. s, on)) then cfg.hidden[s] = (not on[1]) or false; ui.dirty = true; end
        end
        local px, py = imgui.GetCursorScreenPos();
        theme.exit(imgui.GetWindowDrawList(), px + 10, py + 11, 0, -1, 6);
        imgui.SetCursorScreenPos({ px + 26, py });
        local on = { cfg.exits };
        if (imgui.Checkbox('Zone exits', on)) then cfg.exits = on[1]; ui.dirty = true; end
        px, py = imgui.GetCursorScreenPos();
        theme.link(imgui.GetWindowDrawList(), px + 10, py + 11, 8, 8, 1);
        imgui.GetWindowDrawList():AddText({ px + 10 - imgui.CalcTextSize('A') / 2, py + 11 - imgui.GetFontSize() / 2 }, theme.c.white, 'A');
        imgui.SetCursorScreenPos({ px + 26, py });
        on = { cfg.links };
        if (imgui.Checkbox('Passages inside the area', on)) then cfg.links = on[1]; ui.dirty = true; end
        imgui.Separator();
        for i, kd in ipairs(theme.npc_order) do
            px, py = imgui.GetCursorScreenPos();
            theme.dot(imgui.GetWindowDrawList(), px + 10, py + 11, kd, 4);
            imgui.SetCursorScreenPos({ px + 26, py });
            on = { not cfg.npc_off[kd] };
            if (imgui.Checkbox('NPC: ' .. theme.npc[kd][2] .. '##npc' .. kd, on)) then cfg.npc_off[kd] = (not on[1]) or false; ui.dirty = true; end
        end
        for _, o in ipairs({ { 'nm_wild', 'NM: appears by itself' }, { 'nm_called', 'NM: needs to be called, or a condition' } }) do
            px, py = imgui.GetCursorScreenPos();
            theme.monster(imgui.GetWindowDrawList(), px + 10, py + 11, o[1] == 'nm_called', 4);
            imgui.SetCursorScreenPos({ px + 26, py });
            on = { cfg[o[1]] };
            if (imgui.Checkbox(o[2], on)) then
                cfg[o[1]] = on[1];
                if (on[1]) then cfg.nms = true; end
                ui.dirty = true;
            end
        end
        for _, k in ipairs({ 'c', 'o', 'l' }) do
            local o = BOX[k];
            px, py = imgui.GetCursorScreenPos();
            theme.chest(imgui.GetWindowDrawList(), px + 10, py + 11, k, 4);
            imgui.SetCursorScreenPos({ px + 26, py });
            on = { cfg[o[2]] };
            if (imgui.Checkbox(o[1] .. '##' .. o[2], on)) then
                cfg[o[2]] = on[1];
                if (on[1]) then cfg.boxes = true; end
                ui.dirty = true;
            end
        end
        imgui.Separator();
        on = { cfg.border };
        if (imgui.Checkbox('Map letters and numbers always in view', on)) then cfg.border = on[1]; ui.dirty = true; end
        imgui.EndPopup();
    end
end

---------------------------------------------------------------------------------------------------
-- Map
---------------------------------------------------------------------------------------------------

local function draw_map(x, y, w, h)
    local cfg, dl = ui.cfg, imgui.GetWindowDrawList();
    local m       = maps.get(view.zone, view.floor);
    local fit     = math.min(w, h) / 512;
    local k       = fit * view.zoom;
    local hw, hh  = w / 2 / k, h / 2 / k;
    -- Dragging with the mouse can go past the edge by up to 40% of the window. Otherwise the map stays centered.
    local function limit(v, half)
        local slack = view.free and half * 0.8 or (half >= 256 and 0 or 40 / k);
        local low   = math.min(half, 256) - slack;
        return clamp(v, low, 512 - low);
    end
    view.x, view.y = limit(view.x, hw), limit(view.y, hh);
    local mx, my  = imgui.GetMousePos();
    local cx, cy  = x + w / 2, y + h / 2;
    local function sx(px) return cx + (px - view.x) * k; end
    local function sy(py) return cy + (py - view.y) * k; end

    dl:AddRectFilled({ x, y }, { x + w, y + h }, c.backing, 8);
    dl:PushClipRect({ x, y }, { x + w, y + h }, true);

    imgui.SetCursorScreenPos({ x, y });
    imgui.SetNextItemAllowOverlap();
    imgui.InvisibleButton('##map', { w, h }, ImGuiButtonFlags_MouseButtonLeft);
    local hovered, active = imgui.IsItemHovered(), imgui.IsItemActive();
    local clicked = false;
    if (active) then
        if (not drag.on) then drag.on, drag.x, drag.y, drag.moved = true, mx, my, 0; end
        local dx, dy = mx - drag.x, my - drag.y;
        drag.moved = drag.moved + math.abs(dx) + math.abs(dy);
        if (drag.moved > 4) then
            view.free = true;
            view.x, view.y = limit(view.x - dx / k, hw), limit(view.y - dy / k, hh);
        end
        drag.x, drag.y = mx, my;
    elseif (drag.on) then
        drag.on = false;
        clicked = hovered and drag.moved <= 4;
    end
    if (hovered) then
        local wheel = imgui.GetIO().MouseWheel;
        if (wheel ~= 0) then zoom_at(view.zoom * 1.2 ^ wheel, mx - cx, my - cy, k); end
        if (imgui.IsMouseClicked(ImGuiMouseButton_Right)) then back(); end
    end

    if (m == nil) then
        local s = 'There is no map for this area.';
        local tw = imgui.CalcTextSize(s);
        theme.text(dl, cx - tw / 2, cy - 8, c.text, s, c.outline);
        dl:PopClipRect();
        return nil;
    end

    local tex, err = maps.texture(m);
    if (tex ~= nil) then
        dl:AddImage(tex, { sx(0), sy(0) }, { sx(512), sy(512) }, { 0, 0 }, { 1, 1 }, c.white);
    else
        local s = 'Could not open this map: ' .. tostring(err);
        local tw = imgui.CalcTextSize(s);
        theme.text(dl, cx - tw / 2, cy - 8, c.text, s, c.outline);
    end

    -- Letters and numbers of the grid, kept at the edge while the real ones are out of view.
    local pointed = hovered;
    local band = { };
    if (cfg.border) then
        local t = imgui.GetFontSize() + 4;
        if (sy(512) > y + h + 1) then band.y = y + h - t; end
        if (sx(512) > x + w + 1) then band.x = x + w - t; end
        if ((band.y and my >= band.y) or (band.x and mx >= band.x)) then hovered = false; end
    end

    local r = 10 * cfg.icon * clamp(0.85 + view.zoom * 0.06, 0.9, 1.25);
    local hit, hit_exit, best = nil, nil, 1e9;

    -- First find out what is under the mouse, then draw.
    local shown, loose = { }, { };
    for _, p in ipairs(travel.by_zone[view.zone] or { }) do
        local st = travel.state(p);
        if (not cfg.hidden[p.s] and not (cfg.only_open and (st == 'locked' or st == 'unknown'))) then
            if (p.x == nil) then
                loose[#loose + 1] = { p = p, st = st };
            elseif (has(p.f, view.floor)) then
                local px, py = maps.project(m, p.x, p.y);
                local q = { p = p, st = st, x = sx(px), y = sy(py) };
                shown[#shown + 1] = q;
                local d = (q.x - mx) ^ 2 + (q.y - my) ^ 2;
                if (hovered and d <= (r + 3) ^ 2 and d < best) then hit, best = q, d; end
            end
        end
    end

    -- Chosen leveling area: highlighted grid squares.
    local camp_hot = false;
    if (lvl.camp ~= nil and cfg.page == 'level' and lvl.camp.z == view.zone and lvl.camp.f == view.floor) then
        local a = 0.20 + 0.08 * math.sin(os.clock() * 3);
        for _, q in ipairs(lvl.camp.c) do
            local x1, y1, x2, y2 = sx(q[1] * 32 - 16), sy(q[2] * 32 - 16), sx(q[1] * 32 + 16), sy(q[2] * 32 + 16);
            dl:AddRectFilled({ x1, y1 }, { x2, y2 }, theme.rgba(255, 70, 40, a), 3);
            dl:AddRect({ x1, y1 }, { x2, y2 }, theme.rgba(200, 40, 20, 0.85), 3, 0, 2);
            if (hovered and mx >= x1 and mx < x2 and my >= y1 and my < y2) then camp_hot = true; end
        end
    end

    -- NPCs: small dots, below everything else.
    local npc;
    if (cfg.npcs) then
        local nr, nbest = clamp(2.2 + view.zoom * 0.55, 2.6, 5), 1e9;
        for _, n in ipairs(NPCS[view.zone] or { }) do
            if (not cfg.npc_off[n[6]] and has(n[3], view.floor)) then
                local px, py = maps.project(m, n[1], n[2]);
                local nx, ny = sx(px), sy(py);
                if (nx > x and nx < x + w and ny > y and ny < y + h) then
                    theme.dot(dl, nx, ny, n[6], nr);
                    local d = (nx - mx) ^ 2 + (ny - my) ^ 2;
                    if (hovered and hit == nil and d <= (nr + 3) ^ 2 and d < nbest) then npc, nbest = n, d; end
                end
            end
        end
        if (npc ~= nil) then
            local px, py = maps.project(m, npc[1], npc[2]);
            theme.dot(dl, sx(px), sy(py), npc[6], nr + 2);
        end
    end

    local function squares(list, col)
        for _, q in ipairs(list) do
            dl:AddRectFilled({ sx(q[1] * 32 - 16), sy(q[2] * 32 - 16) }, { sx(q[1] * 32 + 16), sy(q[2] * 32 + 16) }, col, 0);
        end
    end

    -- Chests, coffers and lost articles: every place where they may be.
    local box;
    if (cfg.boxes) then
        local r, best = clamp(3 + view.zoom * 0.6, 3.6, 6), 1e9;
        local list = { };
        for _, b in ipairs(BOXES[view.zone] or { }) do
            if (b[3] == view.floor and cfg[BOX[b[4]][2]]) then
                local px, py = maps.project(m, b[1], b[2]);
                local bx, by = sx(px), sy(py);
                if (bx > x and bx < x + w and by > y and by < y + h) then
                    list[#list + 1] = { b, bx, by };
                    local d = (bx - mx) ^ 2 + (by - my) ^ 2;
                    if (hovered and hit == nil and d <= (r + 4) ^ 2 and d < best) then box, best = b, d; end
                end
            end
        end
        if (box ~= nil and box[5] ~= nil) then squares(box[5], theme.rgba(40, 190, 215, 0.26)); end
        for _, q in ipairs(list) do theme.chest(dl, q[2], q[3], q[1][4], q[1] == box and r + 2 or r); end
        if (box ~= nil) then npc = nil; end
    end

    -- Notorious monsters: usual place, and the squares they roam when pointed at.
    local nm;
    if (cfg.nms) then
        local nr, nbest = clamp(3 + view.zoom * 0.6, 3.6, 6), 1e9;
        local list = { };
        for _, n in ipairs(NMS[view.zone] or { }) do
            if (has(n[3], view.floor) and cfg[NM_WILD[n[7]] and 'nm_wild' or 'nm_called']) then
                local px, py = maps.project(m, n[1], n[2]);
                local nx, ny = sx(px), sy(py);
                if (nx > x and nx < x + w and ny > y and ny < y + h) then
                    list[#list + 1] = { n, nx, ny };
                    local d = (nx - mx) ^ 2 + (ny - my) ^ 2;
                    if (hovered and hit == nil and d <= (nr + 4) ^ 2 and d < nbest) then nm, nbest = n, d; end
                end
            end
        end
        if (nm ~= nil and nm[8] ~= nil and nm[3][1] == view.floor) then
            squares(nm[8], theme.rgba(255, 70, 40, 0.22));
        end
        for _, q in ipairs(list) do theme.monster(dl, q[2], q[3], not NM_WILD[q[1][7]], q[1] == nm and nr + 2 or nr); end
        if (nm ~= nil) then npc, box = nil, nil; end
    end

    -- Vendor open in the panel, and the line to it when already in the zone.
    local aim = shop.sel or gps.npc;
    if (aim ~= nil and aim.z == view.zone and has(aim.npc[3], view.floor)) then
        local px, py = maps.project(m, aim.npc[1], aim.npc[2]);
        px, py = sx(px), sy(py);
        if (gps.npc == aim and here.zone == aim.z and here.x ~= nil and (here.floor == nil or here.floor == view.floor)) then
            local qx, qy = maps.project(m, here.x, here.y);
            theme.dashes(dl, sx(qx), sy(qy), px, py, os.clock() * 18);
        end
        local pulse = 0.5 + 0.5 * math.sin(os.clock() * 5);
        theme.dot(dl, px, py, aim.npc[6], 5);
        dl:AddCircle({ px, py }, 9 + pulse * 4, c.gold, 28, 2.5);
    end

    -- Route: line from the entry point to the exit, only for the part on this map.
    if (gps.on ~= nil and route_shown(gps.on)) then
        for i, st in ipairs(gps.on.steps) do
            if (st.x ~= nil and st.z == view.zone and has(st.f, view.floor)) then
                local px, py = maps.project(m, st.x, st.y);
                local ax, ay = st.sx, st.sy;
                if (i == 1 and here.zone == st.z and here.x ~= nil) then ax, ay = here.x, here.y; end
                if (ax ~= nil and (st.sf == nil or has(st.sf, view.floor))) then
                    local qx, qy = maps.project(m, ax, ay);
                    theme.dashes(dl, sx(qx), sy(qy), sx(px), sy(py), os.clock() * 18);
                end
                local pulse = 0.5 + 0.5 * math.sin(os.clock() * 5);
                dl:AddCircle({ sx(px), sy(py) }, 11 + pulse * 4, theme.rgba(255, 80, 170), 28, 2.5);
            end
        end
    end

    local labels = { };
    if (cfg.exits) then
        for _, e in ipairs(exits_by_zone[view.zone] or { }) do
            if (has(e.f, view.floor) and (not e.d or cfg.hidden.aw)) then
                local px, py = maps.project(m, e.x, e.y);
                local ex, ey = sx(px) + (e.s and 20 or 0), sy(py);
                if (e.p) then
                    -- a portal next to a teleport steps aside, so both can be seen and clicked
                    for _, q in ipairs(shown) do
                        local dx, dy = ex - q.x, ey - q.y;
                        local d, need = math.sqrt(dx * dx + dy * dy), r + 11;
                        if (d < need) then
                            if (d < 1) then dx, dy, d = 1, 0, 1; end
                            ex, ey = q.x + dx / d * need, q.y + dy / d * need;
                        end
                    end
                end
                local hot = hovered and hit == nil and (ex - mx) ^ 2 + (ey - my) ^ 2 <= 100;
                if (hot) then hit_exit = e; end
                if (e.p) then theme.portal(dl, ex, ey, 7, hot); else theme.exit(dl, ex, ey, px - 256, py - 256, 6.5, hot); end
                if (cfg.labels) then
                    local s  = e.l or ui.zone_name(e.t);
                    local tw = imgui.CalcTextSize(s);
                    local lx, ly = clamp(ex - tw / 2, x + 4, x + w - tw - 4), ey + 9;
                    if (ly > y + h - 20) then ly = ey - 26; end
                    local busy = false;
                    for _, l in ipairs(labels) do
                        if (math.abs(l[2] - ly) < 15 and lx < l[1] + l[3] + 4 and l[1] < lx + tw + 4) then busy = true; end
                    end
                    if (not busy) then labels[#labels + 1] = { lx, ly, tw, s, e }; end
                end
            end
        end
    end
    for _, l in ipairs(labels) do
        -- the name of the exit can be clicked too
        local over = hovered and hit == nil and (hit_exit == nil or hit_exit == l[5])
            and mx >= l[1] - 3 and mx <= l[1] + l[3] + 3 and my >= l[2] - 1 and my <= l[2] + imgui.GetFontSize() + 2;
        if (over) then hit_exit = l[5]; end
        theme.text(dl, l[1], l[2], hit_exit == l[5] and c.white or c.cyan, l[4], c.outline);
    end

    -- Passages to another map of the same area, with their letter.
    local hit_link, hit_link_i;
    if (cfg.links) then
        local fs = imgui.GetFontSize();
        local near = 1e9;
        local vis = { };
        for i, e in ipairs(LINKS[view.zone] or { }) do
            if (e[1] == view.floor) then
                local lx, ly = sx(e[2]), sy(e[3]);
                if (lx > x and lx < x + w and ly > y and ly < y + h) then
                    local tw = imgui.CalcTextSize(e[4]);
                    local hw, hh = math.max(8, tw / 2 + 4), fs / 2 + 1;
                    vis[#vis + 1] = { e, lx, ly, tw, hw, hh };
                    local d = (lx - mx) ^ 2 + (ly - my) ^ 2;
                    if (hovered and hit == nil and math.abs(mx - lx) <= hw + 2 and math.abs(my - ly) <= hh + 2 and d < near) then
                        hit_link, hit_link_i, near = e, i, d;
                    end
                end
            end
        end
        for _, v in ipairs(vis) do
            local e = v[1];
            theme.link(dl, v[2], v[3], v[5], v[6], e[5], hit_link == e);
            dl:AddText({ v[2] - v[4] / 2, v[3] - fs / 2 }, c.white, e[4]);
            if (link_on == e and os.clock() - link_at < 6) then
                local pulse = 0.5 + 0.5 * math.sin((os.clock() - link_at) * 5);
                dl:AddCircle({ v[2], v[3] }, v[5] + 7 + pulse * 5, theme.fade(c.gold, 1 - pulse * 0.6), 28, 2.5);
            end
        end
    end

    for _, q in ipairs(shown) do
        if (picked == q.p) then
            local t = os.clock() - picked_at;
            local pulse = 0.5 + 0.5 * math.sin(t * 5);
            dl:AddCircle({ q.x, q.y }, r + 5 + pulse * 5, theme.fade(c.gold, 1 - pulse * 0.6), 28, 2.5);
        end
        theme.icon(dl, q.p.s, q.x, q.y, hit == q and r * 1.2 or r, q.st);
    end

    if (view.zone == here.zone and here.x ~= nil and (here.floor == nil or here.floor == view.floor)) then
        local px, py = maps.project(m, here.x, here.y);
        theme.arrow(dl, sx(px), sy(py), here.yaw or 0, 9);
    end

    if (band.x or band.y) then
        local fs, right, low = imgui.GetFontSize(), band.x or x + w, band.y or y + h;
        local paper, ink = theme.rgba(236, 214, 164, 0.94), theme.rgba(84, 52, 22);
        if (band.y) then
            dl:AddRectFilled({ x, band.y }, { x + w, y + h }, paper);
            dl:AddLine({ x, band.y }, { right, band.y }, ink, 1.5);
        end
        if (band.x) then
            dl:AddRectFilled({ band.x, y }, { x + w, low }, paper);
            dl:AddLine({ band.x, y }, { band.x, low }, ink, 1.5);
        end
        for i = 1, 15 do
            -- the letter stays inside the part of its square that is in view
            if (band.y) then
                local a, b = math.max(x, sx(i * 32 - 16)), math.min(right, sx(i * 32 + 16));
                local s = string.char(64 + i);
                local tw = imgui.CalcTextSize(s);
                if (b - a >= tw + 4) then dl:AddText({ (a + b - tw) / 2, band.y + 2 }, ink, s); end
                if (b > x and b < right) then dl:AddLine({ b, band.y }, { b, y + h }, ink, 1.5); end
            end
            if (band.x) then
                local a, b = math.max(y, sy(i * 32 - 16)), math.min(low, sy(i * 32 + 16));
                local s = tostring(i);
                local tw = imgui.CalcTextSize(s);
                if (b - a >= fs + 2) then dl:AddText({ (band.x + x + w - tw) / 2 + 1, (a + b - fs) / 2 }, ink, s); end
                if (b > y and b < low) then dl:AddLine({ band.x, b }, { x + w, b }, ink, 1.5); end
            end
        end
    end

    dl:PopClipRect();

    if (hit ~= nil) then
        if (travel.on) then imgui.SetMouseCursor(ImGuiMouseCursor_Hand); end
        point_tip(hit.p);
        if (clicked) then picked, picked_at = hit.p, os.clock(); teleport(hit.p); end
    elseif (hit_link ~= nil) then
        imgui.SetMouseCursor(ImGuiMouseCursor_Hand);
        local list = link_targets(view.zone, hit_link);
        local lines = { { 'Passage ' .. hit_link[4], WHITE } };
        local lead = hit_link[5] == 3 and 'Arrival only, from ' or (hit_link[5] == 2 and 'One way, to ' or 'To ');
        for _, t in ipairs(list) do lines[#lines + 1] = { lead .. t.text, DIM }; end
        lines[#lines + 1] = { #list > 1 and 'Click to view the next one' or 'Click to view the other side', GOOD };
        tip(lines);
        if (clicked) then goto_link(view.zone, hit_link, hit_link_i); end
    elseif (hit_exit ~= nil) then
        imgui.SetMouseCursor(ImGuiMouseCursor_Hand);
        local lines = { { (hit_exit.p and hit_exit.p .. ' to ' or 'Exit to ') .. (hit_exit.l or ui.zone_name(hit_exit.t)), WHITE } };
        if (hit_exit.n) then lines[#lines + 1] = { 'Needs: ' .. hit_exit.n, WARN }; end
        if (hit_exit.o) then lines[#lines + 1] = { 'Way out only: use the other entrance to go in', WARN }; end
        lines[#lines + 1] = { 'Click to view that map', DIM };
        tip(lines);
        if (clicked) then ui.goto_zone(hit_exit.t, hit_exit.tf); end
    elseif (nm ~= nil) then
        local at = { };
        for _, q in ipairs(nm[8] or { }) do at[#at + 1] = ('%s-%d'):format(string.char(64 + q[1]), q[2]); end
        if (#at == 0) then at[1] = maps.grid(maps.project(m, nm[1], nm[2])); end
        while (#at > 8) do table.remove(at); at.more = true; end
        local lines = { { nm[4], WHITE } };
        if (nm[6] > 0) then lines[2] = { nm[5] == nm[6] and ('NM, Lv. %d'):format(nm[5]) or ('NM, Lv. %d to %d'):format(nm[5], nm[6]), DIM }; end
        lines[#lines + 1] = { nm[9] or NM_HOW[nm[7]], NM_WILD[nm[7]] and GOOD or WARN };
        if (#at > 0) then lines[#lines + 1] = { 'Usual place: ' .. table.concat(at, ', ') .. (at.more and '...' or ''), DIM }; end
        tip(lines);
    elseif (box ~= nil) then
        local need, where = box_lines(box);
        tip({ { BOX[box[4]][1], WHITE }, { need, DIM }, { BOX[box[4]][3], WARN }, { where, DIM } });
    elseif (npc ~= nil) then
        local s = shops.get(view.zone, npc[4]);
        local lines = { { npc[4], WHITE }, { npc[5] ~= '' and npc[5] or (s and s.kind) or 'Role unknown', DIM } };
        if (s ~= nil) then
            lines[3] = { 'Click to see what they sell', GOOD };
            imgui.SetMouseCursor(ImGuiMouseCursor_Hand);
            if (clicked) then open_shop(s, nil, false); end
        end
        tip(lines);
    elseif (camp_hot) then
        tip({ { 'Enemies in this area', WHITE }, { foes(lvl.camp), DIM } });
    end

    -- Destinations without a fixed point on the map (Unity Warp).
    if (#loose > 0) then
        local bx, by = x + 8, (band.y or y + h) - 34;
        for _, q in ipairs(loose) do
            local s  = q.p.n;
            local bw = imgui.CalcTextSize(s) + 40;
            imgui.SetCursorScreenPos({ bx, by });
            if (imgui.InvisibleButton('##loose' .. q.p.id, { bw, 26 })) then teleport(q.p); end
            local hot = imgui.IsItemHovered();
            dl:AddRectFilled({ bx, by }, { bx + bw, by + 26 }, hot and c.panel_hot or c.panel, 7);
            dl:AddRect({ bx, by }, { bx + bw, by + 26 }, picked == q.p and c.gold or theme.fade(c.frame_light, 0.6), 7, 0, 1);
            theme.icon(dl, q.p.s, bx + 15, by + 13, 8.5, q.st);
            dl:AddText({ bx + 30, by + 13 - imgui.GetFontSize() / 2 }, c.text, s);
            if (hot) then point_tip(q.p); end
            bx = bx + bw + 6;
        end
    end

    if (pointed) then return maps.grid((mx - cx) / k + view.x, (my - cy) / k + view.y); end
    return nil;
end

---------------------------------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------------------------------

local function draw_footer(x, y)
    local dl, tx = imgui.GetWindowDrawList(), x + 4;
    local ty = y + FOOT_H / 2 - imgui.GetFontSize() / 2;
    if (msg.text ~= nil and os.clock() < msg.till) then
        dl:AddText({ tx, ty }, msg.good and c.good or c.warn, msg.text);
    elseif (not travel.on) then
        -- display only: how many destinations of this map are unlocked
        local open, total, known = 0, 0, true;
        for _, p in ipairs(travel.by_zone[view.zone] or { }) do
            local st = travel.state(p);
            if (st ~= 'info') then total = total + 1; end
            if (st == 'open') then open = open + 1; elseif (st == 'unknown') then known = false; end
        end
        local text = 'No teleports in this area.';
        if (total > 0) then
            text = ('Teleports unlocked in this area: %d of %d'):format(open, total);
            if (not known) then text = text .. '. Open the menus marked with ? once to check them.'; end
        end
        dl:AddText({ tx, ty }, c.dim, text);
    elseif (not travel.uberwarp()) then
        dl:AddText({ tx, ty }, c.warn, 'The Uberwarp plugin is needed to teleport: /load uberwarp');
    else
        local n = { };
        for _, s in ipairs(travel.order) do
            if (travel.near[s]) then n[#n + 1] = travel.systems[s].name; end
        end
        if (#n > 0) then
            dl:AddText({ tx, ty }, c.good, 'You can teleport with: ' .. table.concat(n, ', '));
        else
            dl:AddText({ tx, ty }, c.dim, 'To teleport, stand next to a travel point.');
        end
    end
end

function ui.draw()
    if (not ui.open[1]) then return; end
    travel.on = ui.cfg.uberwarp == true;
    ui.update();
    shops.frame();
    local cfg = ui.cfg;
    -- Changing the scale also changes the window size, in the same proportion.
    local resize = cfg.scale ~= cfg.scaled and ui.size or nil;
    if (resize) then cfg.scaled = cfg.scale; ui.dirty = true; end
    imgui.k = clamp(cfg.scaled, imgui.MIN, imgui.MAX);
    imgui.push_text(fonts.get(cfg.font));
    theme.use(cfg.style);
    local ncol, nvar = theme.push();

    if (ui.reset) then cfg.compact = false; end
    if (ui.grow and not cfg.compact and not ui.reset) then
        -- opened again: back to its previous height
        resize = { (resize or ui.size or { cfg.full_w })[1], cfg.full_h };
    end
    ui.grow = false;
    imgui.SetNextWindowSize(resize or { 760, 760 }, (ui.reset or resize) and ImGuiCond_Always or ImGuiCond_FirstUseEver);
    imgui.SetNextWindowPos({ 80, 60 }, ui.reset and ImGuiCond_Always or ImGuiCond_FirstUseEver);
    if (cfg.compact) then
        imgui.SetNextWindowSizeConstraints({ 700, COMPACT_H }, { 4000, COMPACT_H });
    else
        imgui.SetNextWindowSizeConstraints({ 700, 600 }, { 4000, 4000 });
    end
    ui.reset = false;

    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoScrollbar, ImGuiWindowFlags_NoScrollWithMouse,
        ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoDocking);
    if (cfg.lock) then flags = bit.bor(flags, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoResize); end
    if (cfg.compact) then flags = bit.bor(flags, ImGuiWindowFlags_NoResize); end

    if (imgui.Begin('xtalmaps##xtalmaps', ui.open, flags)) then
        local dl   = imgui.GetWindowDrawList();
        local x, y = imgui.GetWindowPos();
        local w, h = imgui.GetWindowSize();
        ui.size    = { w, h };

        theme.frame(dl, x, y, w, h, clamp(cfg.opacity, 0.3, 1));

        if (cfg.page == 'level' and not has_guide) then cfg.page = 'tele'; end

        -- Title
        local ty = y + 5 + TITLE_H / 2;
        dl:AddQuadFilled({ x + 18, ty - 7 }, { x + 23, ty }, { x + 18, ty + 7 }, { x + 13, ty }, c.gold);
        dl:AddText({ x + 30, ty - imgui.GetFontSize() / 2 }, c.title, 'xtalmaps');
        local px = x + 44 + imgui.CalcTextSize('xtalmaps');
        for _, pg in ipairs(PAGES) do
            local pw = imgui.CalcTextSize(pg[2]) + 22;
            imgui.SetCursorScreenPos({ px, y + 7 });
            if (imgui.InvisibleButton('##page' .. pg[1], { pw, 25 })) then
                -- clicking the open tab hides the list; clicking again shows it. When collapsed, opens the window on it.
                cfg.list = cfg.compact or not (cfg.list and cfg.page == pg[1]);
                ui.compact(false);
                cfg.page, ui.dirty = pg[1], true;
            end
            local on = cfg.page == pg[1];
            local hot = imgui.IsItemHovered();
            -- like the game's windows: only the text, with a golden line on the open tab
            if (hot) then dl:AddRectFilled({ px, y + 7 }, { px + pw, y + 32 }, c.row_hot, 6); end
            if (on and (cfg.list or cfg.compact)) then dl:AddRectFilled({ px + 9, y + 29 }, { px + pw - 9, y + 31 }, c.gold, 0); end
            dl:AddText({ px + 11, y + 19.5 - imgui.GetFontSize() / 2 }, on and c.gold or c.dim, pg[2]);
            px = px + pw + 5;
        end
        if (icon_button('##close', x + w - 34, y + 8, 24, 22, ICON_FA_XMARK, 'Close')) then ui.open[1] = false; end
        local small = cfg.compact;
        if (icon_button('##collapse', x + w - 63, y + 8, 24, 22, small and '+' or '-', small and 'Expand the window' or 'Collapse the window')) then
            ui.compact(not small);
        end
        if (not small and icon_button('##list_on', x + w - 92, y + 8, 24, 22, ICON_FA_LIST, cfg.list and 'Hide the list' or 'Show the list', cfg.list)) then
            cfg.list = not cfg.list; ui.dirty = true;
        end
        if (icon_button('##options', x + w - (small and 92 or 121), y + 8, 24, 22, ICON_FA_GEAR, 'Options')) then imgui.OpenPopup('##options_menu'); end
        if (begin_popup('##options_menu', x + w - 270, y + 36)) then draw_options(); imgui.EndPopup(); end
        if (small or cfg.compact) then
            pending = nil;
            imgui.End();
            imgui.PopStyleVar(nvar);
            imgui.PopStyleColor(ncol);
            imgui.PopFont();
            return;
        end

        local top = y + TITLE_H + 6;
        local ix, iw = x + PAD, w - PAD * 2;
        if (cfg.list) then
            local hk = cfg.page == 'tele' and 'list_h' or 'level_h';
            if (cfg.page == 'level') then draw_bands(ix, top, iw); elseif (cfg.page == 'shop') then draw_shop_tabs(ix, top, iw); else draw_tabs(ix, top, iw); end
            local lh = clamp(cfg[hk], 60, math.max(60, math.min(h * 0.45, h - 490)));
            if (cfg.page == 'level') then draw_camps(ix, top + 29, iw, lh); elseif (cfg.page == 'shop') then draw_shop_list(ix, top + 29, iw, lh); else draw_list(ix, top + 29, iw, lh); end
            -- bar that changes the height of the list
            local by = top + 29 + lh;
            imgui.SetCursorScreenPos({ ix, by });
            imgui.InvisibleButton('##height', { iw, 8 });
            if (imgui.IsItemHovered() or imgui.IsItemActive()) then
                imgui.SetMouseCursor(ImGuiMouseCursor_ResizeNS);
                dl:AddRectFilled({ x + w / 2 - 30, by + 3 }, { x + w / 2 + 30, by + 5 }, c.gold, 1);
            else
                dl:AddRectFilled({ x + w / 2 - 20, by + 3 }, { x + w / 2 + 20, by + 5 }, theme.fade(c.frame_light, 0.6), 1);
            end
            if (imgui.IsItemActive()) then
                local _, my = imgui.GetMousePos();
                cfg[hk] = clamp(my - 4 - top - 29, 60, h * 0.45);
                ui.dirty = true;
            end
            top = by + 8;
        end

        local mh   = y + h - FOOT_H - 6 - top;
        local mx   = ix + STRIP_W - 4;
        local mw   = x + w - PAD - mx;
        local grid = draw_map(mx, top, mw, mh);
        dl:AddRect({ mx - 1, top - 1 }, { mx + mw + 1, top + mh + 1 }, c.frame_light, 8, 0, 2);
        if (grid ~= nil) then
            -- mouse coordinate, at the top of the map
            local gw = imgui.CalcTextSize(grid);
            local gx = mx + mw / 2 - gw / 2;
            dl:AddRectFilled({ gx - 14, top + 7 }, { gx + gw + 14, top + 31 }, c.pill, 12);
            dl:AddRect({ gx - 14, top + 7 }, { gx + gw + 14, top + 31 }, theme.fade(c.gold, 0.8), 12, 0, 1);
            dl:AddText({ gx, top + 19 - imgui.GetFontSize() / 2 }, c.gold, grid);
        end
        -- A wide window shows both panels side by side. In a narrow one they share a column, with the
        -- minimized one on top and the other right below.
        shop.wide = mw >= 760;
        local both = gps.open and shop.open and shop.sel ~= nil;
        if (both and not shop.wide and not gps.min and not shop.min) then shop.min = true; end
        local px2, py2, ph = mx + mw - PANEL_W - 8, top + 8, math.max(160, mh - 52);
        local order = { gps, shop };
        if (both and not shop.wide and shop.min and not gps.min) then order = { shop, gps }; end
        for _, p in ipairs(order) do
            if (p.open and (p == gps or shop.sel ~= nil)) then
                local hh = p.min and PANEL_MIN or ph;
                if (p == gps) then draw_gps(px2, py2, PANEL_W, hh); else draw_shop(px2, py2, PANEL_W, hh); end
                if (shop.wide) then px2 = px2 - PANEL_W - 8; else py2, ph = py2 + hh + 6, ph - hh - 6; end
            end
        end
        draw_header(mx + 8, top + 8);
        draw_strip(ix - 1, top, mh);
        draw_footer(ix, y + h - FOOT_H - 3);

        if (ask) then imgui.OpenPopup('##confirm'); ask = false; end
        if (begin_popup('##confirm', mx + mw / 2 - 130, top + mh / 2 - 40)) then
            if (pending ~= nil) then
                imgui.TextUnformatted('Teleport to:');
                imgui.TextUnformatted(('%s, %s'):format(ui.zone_name(pending.z), pending.n));
                if (imgui.Button('Teleport', { 120, 0 })) then do_teleport(pending); pending = nil; imgui.CloseCurrentPopup(); end
                imgui.SameLine();
                if (imgui.Button('Cancel', { 120, 0 })) then pending = nil; imgui.CloseCurrentPopup(); end
            end
            imgui.EndPopup();
        elseif (pending ~= nil) then
            pending = nil;
        end
    end
    imgui.End();
    imgui.PopStyleVar(nvar);
    imgui.PopStyleColor(ncol);
    imgui.PopFont();
end

-- For the tests outside the game.
ui._view, ui._history, ui._gps, ui._lvl, ui._shop = view, history, gps, lvl, shop;

return ui;
