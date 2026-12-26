--[[
* xtalmaps - window scale.
*
* The whole window is written in "100%" measures. This module sits between it and ImGui: it multiplies
* sizes and positions on the way in and divides them on the way back, so texts, buttons, lists and panels change together.
--]]

local compat = require 'lib.compat';
local real   = compat.imgui;

-- round: how much of the rounded corners to use. shadow: text shadow color. Use false, not nil: a nil key would be looked up in ImGui.
local s = { k = 1, round = 1, shadow = false, font = false, base = false, size = 0, text = 0 };
s.MIN, s.MAX = 0.6, 1.6;

local function v(p) return { p[1] * s.k, p[2] * s.k }; end

---------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------

local draw = { };
draw.__index = draw;

local function line(t) return math.max(1, (t or 1) * s.k); end

-- The icons only exist in Ashita's font.
local function icon_font(text)
    if (not s.font or (text:byte(1) or 0) < 0xEE) then return false; end
    real.PushFont(s.base, s.size);
    return true;
end

-- Text always on whole pixels, so that it is not blurred.
function draw:AddText(p, color, text)
    local x, y = math.floor(p[1] * s.k + 0.5), math.floor(p[2] * s.k + 0.5);
    local icon = icon_font(text);
    if (s.shadow and not icon) then self.o:AddText({ x + 1, y + 1 }, s.shadow, text); end
    self.o:AddText({ x, y }, color, text);
    if (icon) then real.PopFont(); end
end

-- Box of a symbol's drawing, in screen points. Ashita's icon font reserves more space
-- than the drawing takes, so centering by text size is not enough.
local boxes = { };
local function symbol_box(text)
    local key = text .. real.GetFontSize();
    local e = boxes[key];
    if (e ~= nil) then return e; end
    local a, b, c = text:byte(1, 3);
    local code = a < 0x80 and a or (a - 0xE0) * 4096 + (b - 0x80) * 64 + (c - 0x80);
    local ok, r = pcall(function ()
        local g, size = compat.glyph(code);
        local k = real.GetFontSize() / size;
        return { (g.X0 + g.X1) / 2 * k, (g.Y0 + g.Y1) / 2 * k, g.X1 > g.X0 and g.Y1 > g.Y0 };
    end);
    if (ok and r[3]) then
        e = r;
    else
        local w, h = real.CalcTextSize(text);
        e = { w / 2, h / 2 };
    end
    boxes[key] = e;
    return e;
end

-- Symbol with the center of its drawing at x, y.
function draw:AddIcon(x, y, color, text)
    local icon = icon_font(text);
    local e = symbol_box(text);
    self.o:AddText({ math.floor(x * s.k - e[1] + 0.5), math.floor(y * s.k - e[2] + 0.5) }, color, text);
    if (icon) then real.PopFont(); end
end

function draw:AddRectFilled(a, b, color, round) self.o:AddRectFilled(v(a), v(b), color, (round or 0) * s.k * s.round); end
function draw:AddRect(a, b, color, round, flags, w) self.o:AddRect(v(a), v(b), color, (round or 0) * s.k * s.round, (flags or 0) ~= 0 and flags or compat.corners, line(w)); end
function draw:AddCircle(p, r, color, n, w) self.o:AddCircle(v(p), r * s.k, color, n or 0, line(w)); end
function draw:AddCircleFilled(p, r, color, n) self.o:AddCircleFilled(v(p), r * s.k, color, n or 0); end
function draw:AddLine(a, b, color, w) self.o:AddLine(v(a), v(b), color, line(w)); end
function draw:AddTriangleFilled(a, b, c, color) self.o:AddTriangleFilled(v(a), v(b), v(c), color); end
function draw:AddQuadFilled(a, b, c, d, color) self.o:AddQuadFilled(v(a), v(b), v(c), v(d), color); end
function draw:AddImage(tex, a, b, uv1, uv2, color) self.o:AddImage(tex, v(a), v(b), uv1, uv2, color); end
function draw:PushClipRect(a, b, on) compat.push_clip(self.o, v(a), v(b), on); end
function draw:PopClipRect() self.o:PopClipRect(); end

function s.GetWindowDrawList() return setmetatable({ o = real.GetWindowDrawList() }, draw); end

---------------------------------------------------------------------------------------------------
-- Measures coming back from ImGui
---------------------------------------------------------------------------------------------------

function s.GetMousePos()        local x, y = real.GetMousePos();        return x / s.k, y / s.k; end
function s.GetWindowPos()       local x, y = real.GetWindowPos();       return x / s.k, y / s.k; end
function s.GetWindowSize()      local x, y = real.GetWindowSize();      return x / s.k, y / s.k; end
function s.GetCursorScreenPos() local x, y = real.GetCursorScreenPos(); return x / s.k, y / s.k; end
function s.CalcTextSize(text)
    local icon = icon_font(text);
    local x, y = real.CalcTextSize(text);
    if (icon) then real.PopFont(); end
    return x / s.k, y / s.k;
end
function s.GetFontSize()        return real.GetFontSize() / s.k; end
function s.GetScrollY()         return real.GetScrollY() / s.k; end

---------------------------------------------------------------------------------------------------
-- Measures going to ImGui
---------------------------------------------------------------------------------------------------

function s.SetScrollY(y)                    real.SetScrollY(y * s.k); end
function s.SetCursorScreenPos(p)            real.SetCursorScreenPos(v(p)); end
function s.SetCursorPos(p)                  real.SetCursorPos(v(p)); end
function s.SetNextItemWidth(w)              real.SetNextItemWidth(w * s.k); end
function s.PushTextWrapPos(x)               real.PushTextWrapPos(x * s.k); end
function s.Dummy(p)                         real.Dummy(v(p)); end
function s.Button(label, p)                 if (p) then return real.Button(label, v(p)); end return real.Button(label); end
function s.InvisibleButton(id, p, flags)    if (flags) then return real.InvisibleButton(id, v(p), flags); end return real.InvisibleButton(id, v(p)); end
function s.VSliderFloat(id, p, ...)         return real.VSliderFloat(id, v(p), ...); end
function s.BeginChild(id, p, ...)           return real.BeginChild(id, v(p), ...); end
function s.SetNextWindowSize(p, cond)       real.SetNextWindowSize(v(p), cond); end
function s.SetNextWindowPos(p, cond)        real.SetNextWindowPos(v(p), cond); end
function s.SetNextWindowSizeConstraints(a, b) real.SetNextWindowSizeConstraints(v(a), v(b)); end
function s.PushStyleVar(id, x)              real.PushStyleVar(id, type(x) == 'table' and v(x) or x * s.k); end

-- Text font already at the scaled size. Used by the window, the menus and the tooltips.
function s.push_text(font, adjust)
    s.base, s.font = real.GetFont(), font or false;
    s.text = (compat.old and compat.base_size() or real.GetStyle().FontSizeBase or real.GetFontSize()) * s.k;
    s.size = s.text;
    real.PushFont(font or s.base, s.text * adjust);
end

-- Own size for the symbols inside the icons.
function s.push_icon(size)
    s.size = size * s.k;
    real.PushFont(s.base, s.size);
end
function s.pop_icon()
    s.size = s.text;
    real.PopFont();
end

-- Everything else goes straight through.
return setmetatable(s, { __index = function (t, name)
    local f = real[name];
    rawset(t, name, f);
    return f;
end });
