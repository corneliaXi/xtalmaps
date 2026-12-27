--[[
* xtalmaps - colors and drawings of the window, made to sit on top of the game's own window textures.
--]]

local bit   = require 'bit';
local imgui = require 'lib.scale';
local skin  = require 'lib.skin';

local t = { };

-- r, g, b from 0 to 255 and alpha from 0 to 1
local function rgba(r, g, b, a)
    a = math.floor((a or 1) * 255 + 0.5);
    return a * 0x1000000 + b * 0x10000 + g * 0x100 + r;
end
t.rgba = rgba;

-- Mostly transparent black and white, so that the background of the game's window shows.
t.c = {
    frame_light = rgba(214, 218, 232, 0.45),
    title       = rgba(255, 255, 255),
    backing     = rgba(0, 0, 0, 0.45),
    panel       = rgba(10, 12, 28, 0.82),
    panel_hot   = rgba(66, 72, 108, 0.92),
    text        = rgba(238, 240, 247),
    dim         = rgba(176, 184, 204),
    cyan        = rgba(140, 238, 255),
    outline     = rgba(12, 30, 40, 0.95),
    shadow      = rgba(0, 0, 0, 0.45),
    white       = rgba(255, 255, 255),
    good        = rgba(140, 230, 130),
    warn        = rgba(255, 205, 110),
    exit        = rgba(98, 214, 74),
    exit_dark   = rgba(20, 70, 16),
    gold        = rgba(244, 212, 124),
    btn         = rgba(0, 0, 0, 0.38),
    btn_hot     = rgba(255, 255, 255, 0.24),
    btn_on      = rgba(0, 0, 0, 0.62),
    chip        = rgba(0, 0, 0, 0.34),
    list        = rgba(0, 0, 0, 0.40),
    row_hot     = rgba(255, 255, 255, 0.17),
    row_on      = rgba(255, 255, 255, 0.09),
    slot        = rgba(0, 0, 0, 0.55),
    pill        = rgba(10, 12, 28, 0.88),
};

-- Colors of wrapped texts.
t.tone = { white = { 0.95, 0.96, 0.99, 1 }, dim = { 0.69, 0.72, 0.80, 1 } };

imgui.round  = 0.3;
imgui.shadow = rgba(0, 0, 0, 0.7);

-- Color and symbol of each system.
t.sys = {
    hp = { rgba(70, 150, 245) },
    sg = { rgba(60, 150, 84),   ICON_FA_BOOK_OPEN },
    wp = { rgba(24, 170, 190) },
    pw = { rgba(104, 98, 208),  ICON_FA_ATOM },
    uc = { rgba(196, 150, 32),  ICON_FA_USERS },
    rp = { rgba(206, 108, 36),  ICON_FA_DUNGEON },
    aw = { rgba(140, 70, 190),  ICON_FA_CIRCLE_NOTCH },
    ab = { rgba(160, 52, 140),  ICON_FA_BOLT },
    ep = { rgba(30, 126, 170),  ICON_FA_DOOR_OPEN },
    tp = { rgba(214, 92, 140),  ICON_FA_GEM },
    op = { rgba(172, 58, 46),   ICON_FA_FLAG },
    ch = { rgba(214, 170, 30),  ICON_FA_FEATHER },
    sh = { rgba(58, 92, 150),   ICON_FA_SHIP },
};

-- NPC markers: color and name of each kind.
t.npc = {
    l = { rgba(240, 190, 60),  'Shop' },
    g = { rgba(240, 130, 50),  'Guild and crafting' },
    s = { rgba(90, 175, 255),  'Service' },
    q = { rgba(120, 220, 110), 'Quest' },
    m = { rgba(235, 95, 95),   'Mission' },
    o = { rgba(225, 218, 200), 'Other' },
};
t.npc_order = { 's', 'l', 'g', 'q', 'm', 'o' };

function t.fade(c, k)
    local a = math.floor(c / 0x1000000);
    return math.floor(a * k + 0.5) * 0x1000000 + c % 0x1000000;
end

local GREY = rgba(122, 116, 106);

function t.text(dl, x, y, c, s, outline)
    if (outline) then
        for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 1, 1 } }) do
            dl:AddText({ x + o[1], y + o[2] }, outline, s);
        end
    end
    dl:AddText({ x, y }, c, s);
end

local function shard(dl, x, y, r, base, light, edge)
    local w = r * 0.62;
    dl:AddQuadFilled({ x, y - r - 1.5 }, { x + w + 1.5, y - r * 0.2 }, { x, y + r + 1.5 }, { x - w - 1.5, y - r * 0.2 }, edge);
    dl:AddQuadFilled({ x, y - r }, { x + w, y - r * 0.2 }, { x, y + r }, { x - w, y - r * 0.2 }, base);
    dl:AddTriangleFilled({ x, y - r }, { x, y + r }, { x - w, y - r * 0.2 }, light);
    dl:AddTriangleFilled({ x, y - r }, { x + w * 0.45, y - r * 0.2 }, { x, y + r * 0.35 }, t.fade(t.c.white, 0.55));
end

-- mode: 'open' (colored), 'locked'/'unknown' (gray) or 'info'
function t.icon(dl, sys, x, y, r, mode)
    local s     = t.sys[sys];
    local off   = mode == 'locked' or mode == 'unknown' or mode == 'off'; -- 'off': faded, without the badge
    local color = off and GREY or s[1];
    local edge  = off and rgba(52, 48, 42) or rgba(20, 24, 34);

    if (sys == 'hp') then
        dl:AddCircleFilled({ x, y + 1 }, r * 1.02, t.fade(t.c.shadow, 0.6), 20);
        shard(dl, x, y, r * 1.12, color, off and rgba(168, 162, 150) or rgba(150, 214, 255), edge);
    elseif (sys == 'wp') then
        dl:AddCircleFilled({ x, y }, r, edge, 20);
        dl:AddCircle({ x, y }, r - 1.5, off and rgba(168, 162, 150) or rgba(120, 236, 240), 20, 1.6);
        shard(dl, x, y, r * 0.72, color, off and rgba(168, 162, 150) or rgba(170, 250, 250), edge);
    else
        dl:AddCircleFilled({ x, y + 1 }, r + 1.5, t.c.shadow, 20);
        dl:AddCircleFilled({ x, y }, r, off and rgba(200, 194, 180) or rgba(250, 240, 214), 20);
        dl:AddCircleFilled({ x, y }, r - 1.5, color, 20);
        if (s[2]) then
            imgui.push_icon(r * 1.15);
            dl:AddIcon(x, y, t.c.white, s[2]);
            imgui.pop_icon();
        end
    end
    if (off and mode ~= 'off') then
        local bx, by = x + r * 0.72, y + r * 0.62;
        dl:AddCircleFilled({ bx, by }, r * 0.52, rgba(40, 32, 26), 12);
        local mark = mode == 'locked' and ICON_FA_LOCK or '?';
        imgui.push_icon(r * 0.75);
        dl:AddIcon(bx, by, t.c.warn, mark);
        imgui.pop_icon();
    end
end

-- Green exit triangle, pointing out of the map.
-- Passage badge: 1 = two-way, 2 = way out only (tip below), 3 = arrival only (faded).
function t.link(dl, x, y, hw, hh, kind, hot)
    local fill = hot and t.rgba(176, 112, 36) or (kind == 3 and t.rgba(128, 98, 66) or t.rgba(92, 50, 16));
    if (kind == 2) then
        dl:AddTriangleFilled({ x - 6, y + hh }, { x + 6, y + hh }, { x, y + hh + 7 }, t.rgba(255, 236, 190));
        dl:AddTriangleFilled({ x - 4, y + hh }, { x + 4, y + hh }, { x, y + hh + 4.5 }, fill);
    end
    dl:AddRectFilled({ x - hw - 1.5, y - hh - 1.5 }, { x + hw + 1.5, y + hh + 1.5 }, t.rgba(255, 236, 190), 5);
    dl:AddRectFilled({ x - hw, y - hh }, { x + hw, y + hh }, fill, 4);
end

function t.exit(dl, x, y, dx, dy, r, hot)
    local n = math.sqrt(dx * dx + dy * dy);
    if (n < 0.01) then dx, dy, n = 0, -1, 1; end
    dx, dy = dx / n, dy / n;
    local function tri(k, c)
        dl:AddTriangleFilled({ x + dx * k, y + dy * k }, { x - dx * k * 0.6 - dy * k * 0.85, y - dy * k * 0.6 + dx * k * 0.85 },
            { x - dx * k * 0.6 + dy * k * 0.85, y - dy * k * 0.6 - dx * k * 0.85 }, c);
    end
    tri(r + 3, t.c.exit_dark);
    tri(r, hot and t.c.white or t.c.exit);
end

-- Small NPC dot.
function t.dot(dl, x, y, kind, r)
    dl:AddCircleFilled({ x, y }, r + 1.3, rgba(30, 22, 14, 0.9), 10);
    dl:AddCircleFilled({ x, y }, r, t.npc[kind][1], 10);
end

-- Notorious monster: a diamond. Red ones appear by themselves, purple ones have to be called.
t.nm = { wild = rgba(232, 52, 44), called = rgba(172, 92, 240) };
function t.monster(dl, x, y, called, r)
    local function diamond(k, col) dl:AddQuadFilled({ x, y - k }, { x + k, y }, { x, y + k }, { x - k, y }, col); end
    diamond(r + 3, rgba(30, 14, 14, 0.95));
    diamond(r + 1.4, rgba(255, 244, 220));
    diamond(r, called and t.nm.called or t.nm.wild);
end

-- Chest (brown), coffer (gold) or lost article (blue ring).
function t.chest(dl, x, y, kind, r)
    local dark = rgba(24, 16, 10, 0.95);
    if (kind == 'l') then
        dl:AddCircleFilled({ x, y }, r + 2.6, dark, 20);
        dl:AddCircleFilled({ x, y }, r + 1, rgba(74, 214, 226), 20);
        dl:AddCircleFilled({ x, y }, r * 0.45, dark, 12);
        return;
    end
    local w, h = r + 1.5, r * 0.8 + 1;
    dl:AddRectFilled({ x - w - 1.5, y - h - 1.5 }, { x + w + 1.5, y + h + 1.5 }, dark, 2.5);
    dl:AddRectFilled({ x - w, y - h }, { x + w, y - 0.6 }, kind == 'c' and rgba(190, 114, 56) or rgba(255, 218, 92), 1.5);
    dl:AddRectFilled({ x - w, y + 0.6 }, { x + w, y + h }, kind == 'c' and rgba(142, 80, 36) or rgba(222, 166, 44), 1);
    dl:AddRectFilled({ x - 1.4, y - 1.8 }, { x + 1.4, y + 1.8 }, rgba(250, 245, 230), 0);
end

-- Portal to another area.
function t.portal(dl, x, y, r, hot)
    dl:AddCircleFilled({ x, y }, r + 3, t.c.exit_dark, 24);
    dl:AddCircleFilled({ x, y }, r + 1, hot and t.c.white or t.c.exit, 24);
    dl:AddCircleFilled({ x, y }, r - 1.6, t.c.exit_dark, 24);
    dl:AddCircleFilled({ x, y }, r - 4, hot and t.c.white or t.c.exit, 16);
end

-- Dashed route line.
function t.dashes(dl, x1, y1, x2, y2, shift)
    local dx, dy = x2 - x1, y2 - y1;
    local n = math.sqrt(dx * dx + dy * dy);
    if (n < 2) then return; end
    dx, dy = dx / n, dy / n;
    local at = (shift % 14) - 14;
    while (at < n) do
        local a, e = math.max(at, 0), math.min(at + 8, n);
        if (e > a) then
            dl:AddLine({ x1 + dx * a, y1 + dy * a }, { x1 + dx * e, y1 + dy * e }, rgba(60, 10, 40, 0.9), 5.5);
            dl:AddLine({ x1 + dx * a, y1 + dy * a }, { x1 + dx * e, y1 + dy * e }, rgba(255, 80, 170), 3);
        end
        at = at + 14;
    end
end

-- Character arrow. yaw 0 points east and grows clockwise.
function t.arrow(dl, x, y, yaw, r)
    local c, s = math.cos(yaw), math.sin(yaw);
    local function p(a, b) return { x + a * c - b * s, y + a * s + b * c }; end
    dl:AddCircleFilled({ x, y }, r * 1.5, rgba(255, 90, 60, 0.22), 24);
    dl:AddTriangleFilled(p(r + 3, 0), p(-r, r * 0.95), p(-r * 0.3, 0), t.c.white);
    dl:AddTriangleFilled(p(r + 3, 0), p(-r, -r * 0.95), p(-r * 0.3, 0), t.c.white);
    dl:AddTriangleFilled(p(r, 0), p(-r + 2, r * 0.62), p(-r * 0.35, 0), rgba(236, 62, 40));
    dl:AddTriangleFilled(p(r, 0), p(-r + 2, -r * 0.62), p(-r * 0.35, 0), rgba(186, 34, 22));
end

---------------------------------------------------------------------------------------------------
-- Window style
---------------------------------------------------------------------------------------------------

t.type = nil;                       -- 1 to 8: the game window in use; nil: none of them could be read

-- style: 1 to 8 fixes a style, anything else follows the game's Config.
function t.use(style)
    local n = style;
    if (n < 1 or n > 8) then n = skin.game_type(); end
    if (skin.get(n) == nil) then
        -- that file is no good: any other window of the game will do
        n = nil;
        for i = 1, 8 do if (skin.get(i) ~= nil) then n = i; break; end end
    end
    t.type = n;
end

-- Plain window, only for when the game's textures cannot be read.
local function plain(dl, x, y, w, h, alpha)
    dl:AddRectFilled({ x, y }, { x + w, y + h }, rgba(14, 16, 34, alpha), 6);
    dl:AddRect({ x, y }, { x + w, y + h }, t.c.frame_light, 6, 0, 1.5);
end

-- Background and frame of the main window.
function t.frame(dl, x, y, w, h, alpha)
    if (t.type and skin.window(dl, t.type, x, y, w, h, alpha)) then return; end
    plain(dl, x, y, w, h, alpha);
end

-- Panel on top of the map.
function t.box(dl, x, y, w, h)
    if (t.type and skin.window(dl, t.type, x, y, w, h, 0.96, 0.8)) then return; end
    plain(dl, x, y, w, h, 0.96);
end

-- Background of menus and tooltips, inside their own window.
function t.popup()
    if (not t.type) then return; end
    local x, y = imgui.GetWindowPos();
    local w, h = imgui.GetWindowSize();
    skin.window(imgui.GetWindowDrawList(), t.type, x, y, w, h, 1, 0.75);
end

local function v(r, g, b, a) return { r / 255, g / 255, b / 255, a or 1 }; end

local STYLE = {
    { ImGuiCol_WindowBg,            v(0, 0, 0, 0) },
    { ImGuiCol_ChildBg,             v(0, 0, 0, 0) },
    { ImGuiCol_PopupBg,             v(12, 14, 30) },
    { ImGuiCol_Border,              v(214, 218, 232, 0.4) },
    { ImGuiCol_Text,                v(238, 240, 247) },
    { ImGuiCol_FrameBg,             v(0, 0, 0, 0.5) },
    { ImGuiCol_FrameBgHovered,      v(255, 255, 255, 0.16) },
    { ImGuiCol_FrameBgActive,       v(255, 255, 255, 0.22) },
    { ImGuiCol_Header,              v(255, 255, 255, 0.16) },
    { ImGuiCol_HeaderHovered,       v(255, 255, 255, 0.22) },
    { ImGuiCol_HeaderActive,        v(255, 255, 255, 0.30) },
    { ImGuiCol_Button,              v(0, 0, 0, 0.45) },
    { ImGuiCol_ButtonHovered,       v(255, 255, 255, 0.22) },
    { ImGuiCol_ButtonActive,        v(255, 255, 255, 0.32) },
    { ImGuiCol_CheckMark,           v(244, 212, 124) },
    { ImGuiCol_SliderGrab,          v(227, 195, 111) },
    { ImGuiCol_SliderGrabActive,    v(255, 226, 150) },
    { ImGuiCol_ScrollbarBg,         v(0, 0, 0, 0.35) },
    { ImGuiCol_ScrollbarGrab,       v(227, 195, 111, 0.85) },
    { ImGuiCol_ScrollbarGrabHovered,v(244, 212, 124) },
    { ImGuiCol_ScrollbarGrabActive, v(255, 226, 150) },
    { ImGuiCol_ResizeGrip,          v(227, 195, 111, 0.6) },
    { ImGuiCol_ResizeGripHovered,   v(244, 212, 124) },
    { ImGuiCol_ResizeGripActive,    v(255, 226, 150) },
    { ImGuiCol_Separator,           v(214, 218, 232, 0.3) },
};

function t.push()
    for _, e in ipairs(STYLE) do imgui.PushStyleColor(e[1], e[2]); end
    local vars = {
        { ImGuiStyleVar_WindowPadding, { 0, 0 } }, { ImGuiStyleVar_WindowRounding, 3.6 }, { ImGuiStyleVar_WindowBorderSize, 0 },
        { ImGuiStyleVar_ChildRounding, 1.8 }, { ImGuiStyleVar_FrameRounding, 1.5 }, { ImGuiStyleVar_PopupRounding, 1.8 },
        { ImGuiStyleVar_ScrollbarSize, 9 }, { ImGuiStyleVar_ItemSpacing, { 6, 4 } }, { ImGuiStyleVar_FramePadding, { 6, 3 } },
        { ImGuiStyleVar_FrameBorderSize, 1 },
    };
    for _, s in ipairs(vars) do imgui.PushStyleVar(s[1], s[2]); end
    return #STYLE, #vars;
end

return t;
