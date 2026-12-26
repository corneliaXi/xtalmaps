--[[
* xtalmaps - text fonts.
--]]

local compat   = require 'lib.compat';
local gamefont = require 'lib.gamefont';

local fonts = { };

fonts.DEFAULT = 'Ashita';

-- name, Windows file and adjustment so that all of them look the same size
local LIST = {
    { 'FFXI' }, { 'Ashita' }, { 'Segoe UI', 'segoeui.ttf', 1 }, { 'Tahoma', 'tahoma.ttf', 0.95 }, { 'Verdana', 'verdana.ttf', 0.90 },
    { 'Trebuchet MS', 'trebuc.ttf', 0.93 }, { 'Georgia', 'georgia.ttf', 0.92 }, { 'Calibri', 'calibri.ttf', 1.05 }, { 'Arial', 'arial.ttf', 0.93 },
};

fonts.names = { };
local ready = { };

-- Older builds draw a font at the size it was loaded with, so there it is loaded at the size of the window's text.
-- After changing the window scale the text is stretched, and becomes sharp again when the addon is reloaded.
local text = 16;

local function add(name, path, size)
    local f = io.open(path, 'rb');
    if (f == nil) then return; end
    f:close();
    local ok, font = pcall(compat.imgui.AddFontFromFileTTF, path, compat.old and text * size or 16);
    if (ok and font ~= nil) then ready[name] = { font, size }; end
end

-- Only while the addon loads: creating fonts in the middle of a frame can crash the game.
function fonts.load(folder, scale)
    if (compat.old) then
        local base = compat.imgui.GetFontSize();
        text = (base >= 8 and base <= 40 and base or 16) * (scale or 1);
    end
    local ok, data = pcall(function () return gamefont.build(gamefont.path()); end);
    if (ok and data ~= nil) then
        ashita.fs.create_dir(folder);
        local path = folder .. '\\ffxi_font.ttf';
        local f = io.open(path, 'wb');
        if (f ~= nil) then
            f:write(data);
            f:close();
            add('FFXI', path, 1);
            os.remove(path);        -- ImGui already keeps a copy in memory
        end
    end
    local windows = (os.getenv('WINDIR') or 'C:\\Windows') .. '\\Fonts\\';
    fonts.names = { };
    for _, e in ipairs(LIST) do
        if (e[2] ~= nil) then add(e[1], windows .. e[2], e[3]); end
        if (ready[e[1]] ~= nil or e[1] == fonts.DEFAULT) then fonts.names[#fonts.names + 1] = e[1]; end
    end
end

-- Font and size adjustment, or nil for Ashita's default font.
function fonts.get(name)
    local e = ready[name];
    if (e == nil) then return nil, 1; end
    return e[1], e[2];
end

return fonts;
