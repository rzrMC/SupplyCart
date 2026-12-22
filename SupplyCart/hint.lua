-- Adapted from hint.lua in Floor Tiles by EvilGnome93 (MIT): https://github.com/EvilGnome93/DCT-FloorTiles
-- Changes: widget names, and the Supply Cart key hint uses it.
-- A small hint in the look of the game's own, a little below the middle of the screen, while the player looks at a
-- supply cart: which key grabs or parks it.
-- A title, and under it the keys, each in a box like the game's key caps, with a word for what it does.
-- It takes no mouse and hides while a menu is open or the game's HUD is hidden. Built like Office Cat's corner panel.
local M = { last = nil }        -- last: what it shows now, also for the tests

local BELOW = 110               -- px from the middle of the screen to the top of the hint
local NO_MOUSE, HIDDEN = 3, 2   -- ESlateVisibility: HitTestInvisible, Hidden

local widget, shown, count = nil, nil, 0
local hud                       -- the game's HUD widget, looked up again when it is gone

local function rgba(r, g, b, a) return { R = r, G = g, B = b, A = a or 1 } end
local function pad(l, t, r, b) return { Left = l, Top = t or l, Right = r or l, Bottom = b or t or l } end

local function new(class, outer)
  local path = outer:GetFullName():match("^%S+%s+(.+)$")
  local name
  repeat
    count = count + 1
    name = "SupplyCart_Hint_" .. class .. count
  until not path or not StaticFindObject(path .. "." .. name):IsValid()
  local o = StaticConstructObject(StaticFindObject("/Script/UMG." .. class), outer, FName(name))
  if not DCT.valid(o) then error("could not create " .. class, 0) end
  return o
end

local function remove()
  if widget and DCT.valid(widget) then pcall(function() widget:RemoveFromParent() end) end
  widget, shown = nil, nil
end

local function key_of(h)
  local s = h.title
  for _, k in ipairs(h.keys) do s = s .. "|" .. k[1] .. "=" .. k[2] end
  return s
end

local function build(pc, h)
  local s = DCT.ui.style()
  local panel = s.panels[8] or { fill = rgba(0.0018, 0.0056, 0.0137, 0.96), outline = s.InputOutline }   -- the "Hud" panel
  local w = new("UserWidget", pc)
  local tree = new("WidgetTree", w)
  w.WidgetTree = tree
  local canvas = new("CanvasPanel", tree)
  tree.RootWidget = canvas

  local column = new("VerticalBox", tree)
  local title = DCT.ui.text(tree, h.title, s.BodySize, s.Text, "Bold")
  column:AddChildToVerticalBox(title):SetHorizontalAlignment(2)

  local row = new("HorizontalBox", tree)
  for i, k in ipairs(h.keys) do
    local cap = DCT.ui.box(tree, s.InputFill, s.TextSubtle, s.ChipRadius, 1.5, pad(7, 1))
    cap:SetContent(DCT.ui.text(tree, k[1], s.SmallSize, s.Text, "Bold"))
    local a = row:AddChildToHorizontalBox(cap)
    a:SetVerticalAlignment(2)
    if i > 1 then a:SetPadding(pad(s.SpaceL, 0, 0, 0)) end
    local b = row:AddChildToHorizontalBox(DCT.ui.text(tree, k[2], s.SmallSize, s.TextSubtle, "Regular"))
    b:SetVerticalAlignment(2)
    b:SetPadding(pad(6, 0, 0, 0))
  end
  local r = column:AddChildToVerticalBox(row)
  r:SetHorizontalAlignment(2)
  r:SetPadding(pad(0, 8, 0, 0))

  local box = DCT.ui.box(tree, panel.fill, panel.outline or s.InputOutline, s.CornerRadius, 1, pad(s.SpaceL, s.SpaceM))
  box:SetContent(column)
  local slot = canvas:AddChildToCanvas(box)
  slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
  slot:SetAlignment({ X = 0.5, Y = 0 })
  slot:SetPosition({ X = 0, Y = BELOW })
  slot:SetAutoSize(true)
  w:SetVisibility(NO_MOUSE)
  w:AddToViewport(4)
  widget, shown = w, key_of(h)
end

local search_at = 0              -- looking through all widgets is slow: without a HUD, again after 5 s
local function hud_hidden()
  if not (hud and DCT.valid(hud)) and os.clock() >= search_at then
    hud, search_at = nil, os.clock() + 5
    for _, x in ipairs(FindAllOf("DCTHUDWidget") or {}) do
      if DCT.valid(x) and x:IsInViewport() then hud = x; break end
    end
  end
  return hud ~= nil and DCT.valid(hud) and not hud:IsVisible()
end

-- h: { title = "...", keys = { { "T", "Lift" }, ... } }, or nil for no hint.
function M.show(pc, h)
  M.last = h
  if not DCT.ui then return end                         -- outside the game, in the tests
  if h and hud_hidden() then h = nil end
  if not h then
    if widget and DCT.valid(widget) then widget:SetVisibility(HIDDEN) end
    return
  end
  if not (widget and DCT.valid(widget)) or key_of(h) ~= shown then
    remove()
    build(pc, h)
  end
  widget:SetVisibility(NO_MOUSE)
end

-- A new world destroyed the widget.
function M.forget()
  widget, shown, hud, M.last, search_at = nil, nil, nil, nil, 0
end

-- The mod stops showing hints: away with it.
function M.hide()
  remove()
  M.last = nil
end

return M
