--[[
* xtalmaps - one ImGui for every Ashita.
*
* The addon is written for ImGui 1.92 (Ashita interface 4.30). Older builds, such as interface 4.16 with ImGui 1.81,
* have different fonts, flags and calls. On a new build this module only hands over Ashita's ImGui, untouched.
--]]

local real = require 'imgui';

local VERSION = tonumber(IMGUI_VERSION_NUM) or 0;

---------------------------------------------------------------------------------------------------
-- Constants that older builds do not name
---------------------------------------------------------------------------------------------------

-- The icons are in Ashita's font in both; only the names are missing.
local ICONS = {
    ICON_FA_ATOM           = '\xef\x97\x92', ICON_FA_BOLT            = '\xef\x83\xa7', ICON_FA_BOOK_OPEN = '\xef\x94\x98',
    ICON_FA_CIRCLE_NOTCH   = '\xef\x87\x8e', ICON_FA_DOOR_OPEN       = '\xef\x94\xab', ICON_FA_DUNGEON   = '\xef\x9b\x99',
    ICON_FA_FEATHER        = '\xef\x94\xad', ICON_FA_FLAG            = '\xef\x80\xa4', ICON_FA_FONT      = '\xef\x80\xb1',
    ICON_FA_GEAR           = '\xef\x80\x93', ICON_FA_GEM             = '\xef\x8e\xa5', ICON_FA_LAYER_GROUP = '\xef\x97\xbd',
    ICON_FA_LIST           = '\xef\x80\xba', ICON_FA_LOCK            = '\xef\x80\xa3', ICON_FA_LOCK_OPEN = '\xef\x8f\x81',
    ICON_FA_PAPER_PLANE    = '\xef\x87\x98', ICON_FA_PERSON_WALKING  = '\xef\x95\x94', ICON_FA_ROTATE_LEFT = '\xef\x8b\xaa',
    ICON_FA_ROUTE          = '\xef\x93\x97', ICON_FA_SHIP            = '\xef\x88\x9a', ICON_FA_USERS     = '\xef\x83\x80',
    ICON_FA_SKULL          = '\xef\x95\x8c',
    ICON_FA_BOX            = '\xef\x91\xa6',
    ICON_FA_XMARK          = '\xef\x80\x8d',
    ICON_FA_LOCATION_CROSSHAIRS = '\xef\x81\x9b',       -- the plain crosshairs: the original is newer than that font
};
for name, text in pairs(ICONS) do
    if (_G[name] == nil) then _G[name] = text; end
end
if (ImGuiChildFlags_None == nil)       then ImGuiChildFlags_None = 0; end
if (ImGuiWindowFlags_NoDocking == nil) then ImGuiWindowFlags_NoDocking = 0; end

-- Drawing of a character in the current font: its box, and the font size the box is measured in.
local function glyph(code)
    local font = real.GetFontBaked();
    return font:FindGlyph(code), font.Size;
end

local function push_clip(list, a, b, inside) list:PushClipRect(a, b, inside); end

if (VERSION >= 19200) then return { imgui = real, old = false, corners = 0, glyph = glyph, push_clip = push_clip }; end

---------------------------------------------------------------------------------------------------
-- Older builds
---------------------------------------------------------------------------------------------------

local old = { };

-- A font has a single size there. The size asked for becomes a scale, which ImGui reads only when the font changes,
-- so it is put back right away and nobody else sees it.
local stack = { };

local function with_size(font, size, change)
    local was = font.Scale;
    local global = real.GetIO().FontGlobalScale;
    font.Scale = size / (font.FontSize * ((global or 0) > 0 and global or 1));
    change();
    font.Scale = was;
end

function old.PushFont(font, size)
    stack[#stack + 1] = { font, size };
    with_size(font, size, function () real.PushFont(font); end);
end

function old.PopFont()
    stack[#stack] = nil;
    local e = stack[#stack];
    if (e ~= nil) then with_size(e[1], e[2], real.PopFont); else real.PopFont(); end
end

-- Size of the font in use before the addon draws anything.
local function base_size()
    stack = { };
    return real.GetFontSize();
end

-- There a font only offers the whole list of its drawings. The icons are looked up once and kept.
local icons;
local function old_glyph(code)
    if (code < 0xE000) then return nil; end
    local font = real.GetFont();
    if (icons == nil) then
        icons = { };
        local list = font.Glyphs;
        for i = 1, #list do
            local g = list[i];
            local n = g and g.Codepoint or 0;
            if (n >= 0xE000) then icons[n] = { X0 = g.X0, Y0 = g.Y0, X1 = g.X1, Y1 = g.Y1 }; end
        end
    end
    return icons[code], font.FontSize;
end

-- Ashita 4.16 has no real clipping: for each area it changes the view of the screen, starting from the previous one and
-- cutting the area to whole pixels. An area with a fraction, empty or out of the screen moves and shrinks everything
-- drawn after it, other addons included. So only whole areas, inside the screen and never empty, are sent to it.
local function pair(x, y)
    if (type(x) == 'number') then return x, y; end
    return x.x, x.y;
end

local function limits(list, inside)
    if (inside) then
        local ok, x1, y1, x2, y2 = pcall(function ()
            local l, t = pair(list:GetClipRectMin());
            local r, d = pair(list:GetClipRectMax());
            return l, t, r, d;
        end);
        if (ok and y2 ~= nil) then return x1, y1, x2, y2; end
    end
    local w, h = pair(real.GetIO().DisplaySize);
    if (not inside) then return 0, 0, w, h; end
    local x, y   = real.GetWindowPos();
    local ww, wh = real.GetWindowSize();
    return math.min(math.max(0, x), w - 1), math.min(math.max(0, y), h - 1), math.min(w, x + ww), math.min(h, y + wh);
end

local function old_push_clip(list, a, b, inside)
    local l, t, r, d = limits(list, inside);
    l, t, r, d = math.ceil(l), math.ceil(t), math.floor(r), math.floor(d);
    local x1, y1 = math.max(l, math.floor(a[1] + 0.5)), math.max(t, math.floor(a[2] + 0.5));
    local x2, y2 = math.min(r, math.floor(b[1] + 0.5)), math.min(d, math.floor(b[2] + 0.5));
    if (x2 <= x1 or y2 <= y1) then x1, y1, x2, y2 = l, t, l + 1, t + 1; end      -- nothing to show: a single point
    list:PushClipRect({ x1, y1 }, { x2, y2 }, false);
end

-- The third argument was "has a border".
if (VERSION < 19000) then
    function old.BeginChild(id, size, _, flags) return real.BeginChild(id, size, false, flags or 0); end
end

-- Overlap used to be asked for after the item, and the item below still counted as under the mouse.
-- "covered": a button drawn over it had the mouse in the last frame.
local has, item = pcall(function () return real.SetNextItemAllowOverlap; end);
if (not has or item == nil) then
    local ask, below, covered, seen = false, false, false, false;

    function old.SetNextItemAllowOverlap() ask = true; end

    function old.InvisibleButton(...)
        local hit = real.InvisibleButton(...);
        below = ask;
        if (ask) then
            real.SetItemAllowOverlap();
            ask, covered, seen = false, seen, false;
        elseif (real.IsItemHovered()) then
            seen = true;
        end
        return hit;
    end

    function old.IsItemHovered(...)
        local hot = real.IsItemHovered(...);
        if (below) then below = false; return hot and not covered; end
        return hot;
    end
end

return {
    imgui     = setmetatable(old, { __index = real }),
    old       = true,
    corners   = VERSION < 18200 and 15 or 0,        -- up to 1.81, no corner flags in AddRect means square corners
    base_size = base_size,
    glyph     = old_glyph,
    push_clip = old_push_clip,
};
