--[[
* xtalmaps - XIV-style map with the XI teleport systems, for Ashita v4.
* License: GPL-3.0, except data/leveling.lua (CC BY-NC-SA 3.0). See LICENSE and CREDITS.md.
*
* Teleporting is optional, off by default, and done by the Uberwarp plugin. Only destinations the server
* reported as unlocked for the character are offered.
--]]

addon.name    = 'xtalmaps';
addon.author  = 'corneliaXi';
addon.version = '1.1';
addon.desc    = 'XIV-style map with the teleports your character has unlocked.';
addon.link    = 'https://github.com/corneliaXi/xtalmaps';

require 'common';

local chat     = require 'chat';
local settings = require 'settings';
local maps     = require 'lib.maps';
local travel   = require 'lib.travel';
local ui       = require 'lib.ui';
local shops    = require 'lib.shops';
local skin     = require 'lib.skin';
local fonts    = require 'lib.fonts';

local DEFAULTS = T{
    list = true, list_h = 104, labels = false, exits = true, links = true, only_open = false, route_show = 'all',
    uberwarp = false, confirm = false, lock = false, icon = 1.0, hidden = T{ }, npcs = true, npc_off = T{ },
    nms = false, nm_wild = true, nm_called = true,
    boxes = false, box_chest = true, box_coffer = true, box_lost = true, border = true, page = 'tele', level_h = 240,
    style = 0, opacity = 0.96, font = 'FFXI',      -- style 0: same as the game
    compact = false, full_w = 760, full_h = 760,   -- collapsed window, and the size to go back to
    scale = 0.85, scaled = 1.0,      -- chosen scale, and the scale the window is at now
};
local UNLOCKS = T{ seen = T{ }, open = T{ }, layout = T{ } };

local save_at;

-- The game's chat does not show accents.
local function say(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

ashita.events.register('load', 'xtalmaps_load', function ()
    ui.cfg     = settings.load(DEFAULTS, 'settings');
    travel.db  = settings.load(UNLOCKS, 'unlocks');
    settings.register('settings', 'xtalmaps_cfg', function (s) if (s ~= nil) then ui.cfg = s; end end);
    settings.register('unlocks', 'xtalmaps_db', function (s)
        if (s ~= nil) then travel.db = s; travel.rev = travel.rev + 1; end
    end);
    maps.init();
    fonts.load(('%s\\config\\addons\\%s'):format(AshitaCore:GetInstallPath(), addon.name), ui.cfg.scale);
    say('Loaded. Type /xmaps to open the map.');
end);

ashita.events.register('unload', 'xtalmaps_unload', function ()
    maps.release();
    shops.release();
    skin.release();
    if (ui.cfg ~= nil) then settings.save('settings'); end
end);

ashita.events.register('command', 'xtalmaps_command', function (e)
    local args = e.command:args();
    if (#args == 0 or not (args[1]:lower() == '/xmaps' or args[1]:lower() == '/xtalmaps')) then return; end
    e.blocked = true;

    local sub = args[2] and args[2]:lower() or '';
    if (sub == '') then
        ui.open[1] = not ui.open[1];
    elseif (sub == 'reset') then
        ui.open[1], ui.reset = true, true;
    elseif (sub == 'help') then
        say('/xmaps - open or close the map');
        say('/xmaps <area name> - open the map of that area');
        say('/xmaps route <area name> - show how to get there');
        say('/xmaps shop <item or NPC> - show who sells it');
        say('/xmaps scale <60 to 160> - change the window size, in percent');
        say('/xmaps reset - restore the window size and position');
    elseif (sub == 'route' and #args > 2) then
        local text = table.concat(args, ' ', 3);
        local zone = ui.lookup(text);
        if (zone == nil) then say(('No map found for: %s'):format(text)); return; end
        ui.open[1] = true;
        ui.compact(false);
        ui.update();
        ui.plan(zone);
    elseif (sub == 'shop' and #args > 2) then
        ui.find_item(table.concat(args, ' ', 3));
    elseif (sub == 'scale') then
        local k = tonumber(args[3]);
        if (k == nil) then say('Usage: /xmaps scale 85'); return; end
        say(('Window scale: %d%%'):format(math.floor(ui.set_scale(k / 100) * 100 + 0.5)));
    else
        local text = table.concat(args, ' ', 2);
        if (ui.search(text) ~= nil) then ui.compact(false); else say(('No map found for: %s'):format(text)); end
    end
end);

ashita.events.register('packet_in', 'xtalmaps_packet_in', function (e)
    if (e.id ~= 0x034) then return; end
    local id, open, total, changed = travel.learn(e.data);
    if (id ~= nil and changed) then
        settings.save('unlocks');
        say(('%s: %d of %d destinations unlocked.'):format(travel.systems[id].name, open, total));
    end
end);

ashita.events.register('d3d_present', 'xtalmaps_present', function ()
    if (ui.dirty) then
        ui.dirty, save_at = false, os.clock() + 1;
    elseif (save_at ~= nil and os.clock() > save_at) then
        save_at = nil;
        settings.save('settings');
    end
    if (travel.db == nil or not travel.logged_in()) then return; end
    ui.draw();
end);
