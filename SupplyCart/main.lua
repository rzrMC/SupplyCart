-- Supply Cart: a supply shelf on wheels that you push around the hall.
-- The cart is the game's own supply shelf (buildables/cart.json), so it keeps parts like any shelf and the game saves
-- them. This file adds the pushing: look at a cart, press the key, it rolls in front of you; press it again to park.
-- While it rolls, it rides along with the player (smooth, every frame) and is let off and moved step by step when
-- something is in the way (the game's own move only takes grid spots). When you park it, the game moves it onto the
-- grid, so the game knows where it stands. Only the host pushes carts for now.
local Hint = require("hint")
local Leaving = require("leaving")

local cfg = DCT.config({ key = "H", slow = true, grid = true, hints = true, crash_recorder = true, verbose = false })
local KEY = tostring(cfg.key or "H")
local ID = "SupplyCart"
local VERSION = tostring(DCT.mod and DCT.mod.version or "?")

-- logs: rzrlog.lua, the same file in all of rzr's mods. It writes into this mod's out folder, and Ctrl+Shift+F5 makes
-- one bug report for all of them.
local RL = require("rzrlog")
local report_now                          -- what the mod knows right now (further down), for the bug report
local push                                -- the cart being pushed (further down), for the crash recorder's state line
local L = RL.new({ id = ID, title = "Supply Cart", version = VERSION, dir = DCT.mod and DCT.mod.dir, repo = "rzrMC/SupplyCart",
  after = function(ms, fn) DCT.after(ms, fn) end, toast = function(text) DCT.toast(text, "info") end,
  now = function() return report_now() end, recorder = cfg.crash_recorder ~= false,
  print = function(lv, text) if lv >= 3 then DCT.warn("%s", text) else DCT.log("%s", text) end end,
  state = function() return string.format("pushing=%s riding=%s", tostring(push ~= nil), tostring(push and push.attached or false)) end })
L.verbose(cfg.verbose == true)
DCT.every(250, function() L.flush() end)

local AHEAD = 100        -- cm from the player's middle to the cart's middle
local HALF_X, HALF_Y = 26, 47   -- half the cart's depth and length (the model's frame)
local REACH = 300        -- how far away a cart can be grabbed
local LET_GO = 420       -- further than this from the player (stuck behind something): let go
local SLOWER = 0.75      -- walking speed while pushing
local KSL = "/Script/Engine.Default__KismetSystemLibrary"
local NONE = { R = 0, G = 0, B = 0, A = 0 }

local function log(fmt, ...) L.info(fmt, ...) end
local function warn(fmt, ...) L.warn(fmt, ...) end
local function addr(o) local ok, a = pcall(function() return o:GetAddress() end); return ok and a or nil end

-- carts -----------------------------------------------------------------------------------------------------------
-- A cart is a real supply shelf of the game (DA_Build_SupplyShelf): the game only lets parts onto shelves of that
-- definition, a copy of it gets no "put here". The build menu's "Supply cart" is a copy, and as soon as one is placed
-- it is swapped for a real shelf on the same spot (the copy's full price back, the shelf's price paid). Which shelves
-- are carts is kept in this save's own data (DCT.save_data), by where they stand, and updated as they're pushed.
local SHELF = "DA_Build_SupplyShelf"
DCT.save_data()                         -- starts the ModKit's watch on saves
local carts = {}                        -- address -> actor, the carts of the world in play
local function cart_of(actor)
  if not actor then return nil end
  local k = addr(actor)
  local c = k and carts[k]
  return (c and DCT.valid(c)) and c or nil
end
local function mark(actor)
  local k = addr(actor)
  if k then carts[k] = actor end
end

-- the list in the save: where every cart stands. Only once the save's carts were found again (or after a while),
-- else a load that isn't done yet would write an empty list over the save's carts
local found, ready_at = false, 0
local lost = {}                         -- carts of the save that weren't found where they stood: kept, never dropped
local function remember()
  local data = DCT.save_data()
  if not data or not found then return end
  local list = {}
  for k, a in pairs(carts) do
    if DCT.valid(a) then
      local l = a:K2_GetActorLocation()
      list[#list + 1] = { x = math.floor(l.X + 0.5), y = math.floor(l.Y + 0.5) }
    else carts[k] = nil end
  end
  for _, w in ipairs(lost) do list[#list + 1] = { x = w.x, y = w.y, lost = true } end
  data.carts = DCT.json.array(list)
end

-- after a load: the shelves standing where the save's carts stood (within 60 cm: parking lines a cart up on the grid)
local NEAR = 60
local function find_carts(final)
  local data = DCT.save_data()
  local want = data and data.carts
  if type(want) ~= "table" or #want == 0 then return 0, true end
  local shelves = DCT.find_all("DCTSupplyShelf") or {}
  local n, missing = 0, {}
  for _, w in ipairs(want) do
    local best, bd
    for _, sh in ipairs(shelves) do
      if DCT.valid(sh) then
        local l = sh:K2_GetActorLocation()
        local d = (l.X - (w.x or 0)) ^ 2 + (l.Y - (w.y or 0)) ^ 2
        if d < NEAR * NEAR and (not bd or d < bd) then best, bd = sh, d end
      end
    end
    if best then
      if not cart_of(best) then mark(best); n = n + 1 end
    else missing[#missing + 1] = { x = w.x, y = w.y } end
  end
  if final and #missing > 0 then
    lost = missing
    for _, w in ipairs(missing) do warn("a cart of this save wasn't found where it stood (%s, %s); it's kept in the save", tostring(w.x), tostring(w.y)) end
    for _, sh in ipairs(shelves) do
      if DCT.valid(sh) then
        local l = sh:K2_GetActorLocation()
        log("  supply shelf at %.0f,%.0f%s", l.X, l.Y, cart_of(sh) and " (a cart)" or "")
      end
    end
    DCT.toast(#missing == 1 and "Supply Cart: a cart wasn't found where it was saved. If it's a plain shelf now, look at it and press Ctrl+Shift+H."
      or (#missing .. " carts weren't found where they were saved. If they're plain shelves now, look at each and press Ctrl+Shift+H."), "warning")
  end
  return n, #missing == 0
end

-- the build menu's copy becomes a real shelf
local swapping = {}
local function swap(copy)
  local k = addr(copy)
  if not k or swapping[k] or not DCT.has_authority() then return end
  swapping[k] = true
  local l, r = copy:K2_GetActorLocation(), copy:K2_GetActorRotation()
  local at = { x = l.X, y = l.Y, z = l.Z, yaw = math.floor((r.Yaw % 360) / 90 + 0.5) * 90 }
  L.crumb(string.format("swapping a new cart for a shelf at %.0f,%.0f", at.x, at.y))
  local ok, why = DCT.remove(copy, { contents = true, done = function(gone, reason)
    if not gone then log("couldn't swap the cart for a shelf: %s", tostring(reason)); return end
    L.crumb("building the shelf of a new cart")
    local placed, e = DCT.place(SHELF, at, { done = function(shelf, reason2)
      if shelf then mark(shelf); remember(); log("a new cart at %.0f,%.0f", at.x, at.y)
      else
        log("the shelf for a cart couldn't be built: %s", tostring(reason2))
        DCT.toast("The supply cart couldn't be set up here: " .. tostring(reason2), "warning")
      end
    end })
    if not placed then log("the shelf for a cart couldn't be built: %s", tostring(e)) end
  end })
  if not ok then log("couldn't swap the cart for a shelf: %s", tostring(why)) end
end
local function swap_new()
  for _, c in ipairs(DCT.placed(ID) or {}) do if DCT.valid(c) then swap(c) end end
end
local function refresh() end            -- kept for the report key: the list is kept up to date as things happen

-- the look: the model goes on, the shelf's own frame goes away. The parts on it are drawn by the shelf's own
-- instanced meshes, so those (and its labels) stay: their names are only known in the game, so they're read there.
local model
do
  local ok, m = pcall(DCT.mesh.load, "models/cart.obj", { up = "z", scale = 1 })
  if ok then model = m else warn("no model, the cart looks like a shelf: %s", tostring(m)) end
end
local told_parts = false
local function list_of(arr)
  local out = {}
  if arr == nil then return out end
  local ok = pcall(function() for i = 1, #arr do local c = arr[i]; if type(c) == "userdata" and c.get then c = c:get() end; out[#out + 1] = c end end)
  if not ok or #out == 0 then pcall(function() arr:ForEach(function(_, e) out[#out + 1] = e:get() end) end) end
  return out
end
-- The shelf's own frame (plain static meshes) isn't drawn, the model is. It can't be hidden: the game only lets
-- the player use the parts of a shelf it can see, so the trays would stop taking parts. So it's kept and made
-- "invisible" (the ModKit's word for: not drawn, still there to aim at). The parts on it (instanced meshes), the
-- green "put here" ghost and the labels stay exactly as the game made them.
local function parts_of(actor)
  local keep, frame = {}, {}
  local cls = StaticFindObject("/Script/Engine.SceneComponent")
  local ok, arr = pcall(function() return actor:K2_GetComponentsByClass(cls) end)
  for _, c in ipairs(ok and list_of(arr) or {}) do
    local okn, n = pcall(function() return c:GetFName():ToString() end)
    local okc, k = pcall(function() return c:GetClass():GetFName():ToString() end)
    if okn and okc and n then
      keep[#keep + 1] = n
      if k == "StaticMeshComponent" then frame[#frame + 1] = n end
    end
  end
  if not told_parts then
    told_parts = true
    log("cart look: draws the model instead of %s; keeps %d parts", table.concat(frame, ", "), #keep - #frame)
  end
  if #frame == 0 then return nil end   -- can't tell the parts apart: no model rather than a broken shelf
  return keep, frame
end

-- Room for the wheels: everything of the shelf goes up by LIFT cm (slots, the parts on it, the ghost). And the parts
-- in each compartment are drawn in the middle of their bay: the game puts the first kind of part at the front of a
-- compartment and the next ones behind it, which on a cart looks off to one side. Only the drawing moves, the game's
-- slots stay where they are, so putting and taking work as before. The game can put its parts back where it wants
-- them, so this is checked again often; whatever the game moved is taken as its new place.
local LIFT = 14
local lifted = {}       -- component address -> { x, y, z = the game's own place, dx, dy, dz = what the mod added }
local kids = {}         -- cart address -> { the shelf's own parts on its root }
local function children(actor)
  local k = addr(actor)
  if kids[k] then return kids[k] end
  local root = actor.RootComponent
  if not DCT.valid(root) then return {} end
  local look = DCT.mesh.look_of(actor)
  local skip = look and DCT.valid(look.component) and addr(look.component)
  local list = {}
  local cls = StaticFindObject("/Script/Engine.SceneComponent")
  local ok, arr = pcall(function() return actor:K2_GetComponentsByClass(cls) end)
  for _, c in ipairs(ok and list_of(arr) or {}) do
    local okp, parent = pcall(function() return c:GetAttachParent() end)
    local n = c:GetFName():ToString()
    if okp and parent and DCT.valid(parent) and addr(parent) == addr(root) and addr(c) ~= skip and n ~= "PutGhost" then
      list[#list + 1] = { c = c, key = addr(c), slot = tonumber(n:match("^Items(%d+)_%d+$")), name = n }
    end
  end
  if skip then kids[k] = list end      -- only kept once the model is on, so its part is never in the list
  return list
end

-- Where the parts of one compartment are drawn now, in the cart's own space, without what the mod added: the middle
-- and half size of the box around them. Two ways: the engine's own box around the drawing (size, turn and scale
-- included), or, if that can't be read, where the game anchored each part plus the size of its mesh.
local atan2 = math.atan2 or math.atan     -- Lua 5.1 has atan2; in 5.3+ atan takes both
local KSL_BOUNDS = "/Script/Engine.Default__KismetSystemLibrary"
local bounds_call = nil                   -- which way of asking for the engine's box works here
local function engine_box(c)
  local ksl = StaticFindObject(KSL_BOUNDS)
  if not ksl then return nil end
  local tries = {
    function() local o, e = {}, {}; ksl:GetComponentBounds(c, o, e, 0); return o, e end,
    function() local o, e = {}, {}; ksl:GetComponentBounds(c, o, e, {}); return o, e end,
    function() local o, e, r = ksl:GetComponentBounds(c, {}, {}, 0); return o, e end,
  }
  local order = bounds_call and { bounds_call } or { 1, 2, 3 }
  for _, n in ipairs(order) do
    local ok, o, e = pcall(tries[n])
    if ok and type(o) == "table" or type(o) == "userdata" then
      local okx, x, ex = pcall(function() return o.X, e.X end)
      if ok and okx and type(x) == "number" and type(ex) == "number" and ex > 0 then
        bounds_call = n
        return o, e
      end
    end
  end
  return nil
end

local function to_cart(actor, wx, wy)
  local l, r = actor:K2_GetActorLocation(), actor:K2_GetActorRotation()
  local c, s = math.cos(math.rad(-r.Yaw)), math.sin(math.rad(-r.Yaw))
  local x, y = wx - l.X, wy - l.Y
  return x * c - y * s, x * s + y * c
end

-- one part kind (one drawing component): its box in the cart's space, by the engine and by the mesh
local function measure(actor, comp)
  local cnt = comp:GetInstanceCount()
  if not cnt or cnt == 0 then return nil end
  local st = lifted[addr(comp)]
  local sx, sy = st and st.dx or 0, st and st.dy or 0
  local out = {}
  local o, e = engine_box(comp)
  if o then
    -- the engine's box is around the world axes: on a cart that's turned by a quarter, its sides swap
    local r = actor:K2_GetActorRotation().Yaw
    local k = math.rad(-r)
    local hx = math.abs(e.X * math.cos(k)) + math.abs(e.Y * math.sin(k))
    local hy = math.abs(e.X * math.sin(k)) + math.abs(e.Y * math.cos(k))
    local x, y = to_cart(actor, o.X, o.Y)
    out.engine = { x = x - sx, y = y - sy, hx = hx, hy = hy }
  end
  local ok = pcall(function()
    local mb = comp.StaticMesh.ExtendedBounds
    local mo, me = mb.Origin, mb.BoxExtent
    local r = actor:K2_GetActorRotation().Yaw
    local lo_x, lo_y, hi_x, hi_y, ax, ay, turn
    for n = 0, cnt - 1 do
      local t = {}
      comp:GetInstanceTransform(n, t, true)
      local w, q, sc = t.Translation, t.Rotation, t.Scale3D
      local yaw = 0
      if q and q.W then yaw = math.deg(atan2(2 * (q.W * q.Z + q.X * q.Y), 1 - 2 * (q.Y * q.Y + q.Z * q.Z))) end
      local fx, fy = (sc and sc.X or 1), (sc and sc.Y or 1)
      local k = math.rad(yaw - r)
      local kc, ks = math.cos(k), math.sin(k)
      local x, y = to_cart(actor, w.X, w.Y)
      x, y = x - sx, y - sy
      ax, ay, turn = ax or x, ay or y, turn or (yaw - r)
      local ox, oy = mo.X * fx, mo.Y * fy
      x, y = x + ox * kc - oy * ks, y + ox * ks + oy * kc
      local ex, ey = math.abs(me.X * fx), math.abs(me.Y * fy)
      local hx = math.abs(ex * kc) + math.abs(ey * ks)
      local hy = math.abs(ex * ks) + math.abs(ey * kc)
      lo_x, hi_x = math.min(lo_x or x - hx, x - hx), math.max(hi_x or x + hx, x + hx)
      lo_y, hi_y = math.min(lo_y or y - hy, y - hy), math.max(hi_y or y + hy, y + hy)
    end
    out.mesh = { x = (lo_x + hi_x) / 2, y = (lo_y + hi_y) / 2, hx = (hi_x - lo_x) / 2, hy = (hi_y - lo_y) / 2,
      ax = ax, ay = ay, turn = turn }
  end)
  return out
end

local told_middle = false
local function parts_middle(actor, parts)
  local lo_x, lo_y, hi_x, hi_y
  local ok, err = pcall(function()
    for _, p in ipairs(parts) do
      local m = measure(actor, p.c)
      local b = m and (m.engine or m.mesh)
      if b then
        lo_x, hi_x = math.min(lo_x or b.x - b.hx, b.x - b.hx), math.max(hi_x or b.x + b.hx, b.x + b.hx)
        lo_y, hi_y = math.min(lo_y or b.y - b.hy, b.y - b.hy), math.max(hi_y or b.y + b.hy, b.y + b.hy)
      end
    end
  end)
  if not ok then
    if not told_middle then told_middle = true; warn("can't tell where the parts are, they stay where the game puts them: %s", tostring(err)) end
    return nil
  end
  if not lo_x then return nil end
  return (lo_x + hi_x) / 2, (lo_y + hi_y) / 2, (hi_x - lo_x) / 2, (hi_y - lo_y) / 2
end

-- Where a compartment's parts go on the tray (the model's tray, inside its lips): a part that fits in its bay goes in
-- the middle of the bay; one too wide for a bay (like a large blade) goes in the middle of the tray, where the game
-- puts it on a real shelf too. Front to back, it stays inside the tray.
local TRAY_X0, TRAY_X1 = -20, 28          -- inside the lips, front to back
local TRAY_Y = 46                         -- inside the end lips, each way from the middle
local BAY = 22.5                          -- half a bay, side to side
local function place_on_tray(slot_x, slot_y, hx, hy)
  local x
  if hx * 2 >= TRAY_X1 - TRAY_X0 then x = (TRAY_X0 + TRAY_X1) / 2
  else x = math.max(TRAY_X0 + hx, math.min(TRAY_X1 - hx, slot_x)) end
  local y = (hy <= BAY) and slot_y or 0
  if math.abs(y) + hy > TRAY_Y then y = 0 end
  return x, y
end

local told_center = false
local function lift(actor)
  local list = children(actor)
  -- first: which parts the game has put somewhere new since the last look (those carry nothing from the mod now)
  for _, p in ipairs(list) do
    if DCT.valid(p.c) then
      local rel = p.c.RelativeLocation
      local st = lifted[p.key]
      if not st or math.abs(rel.X - (st.x + st.dx)) > 0.5 or math.abs(rel.Y - (st.y + st.dy)) > 0.5
          or math.abs(rel.Z - (st.z + st.dz)) > 0.5 then
        lifted[p.key] = { x = rel.X, y = rel.Y, z = rel.Z, dx = 0, dy = 0, dz = 0 }
      end
    end
  end
  -- then: where each compartment's parts go (the middle of the bay, which is the game's slot)
  local want = {}         -- slot -> { dx, dy }
  local by_slot, slots = {}, {}
  for _, p in ipairs(list) do
    if p.slot then by_slot[p.slot] = by_slot[p.slot] or {}; table.insert(by_slot[p.slot], p) end
    local n = tonumber(p.name:match("^Slot(%d+)$"))
    if n then slots[n] = p end
  end
  for slot, parts in pairs(by_slot) do
    local mx, my, hx, hy = parts_middle(actor, parts)  -- where the game put them, without the mod's shift
    local box = slots[slot]
    if mx and box and DCT.valid(box.c) then
      local b = box.c.RelativeLocation
      local tx, ty = place_on_tray(b.X, b.Y, hx, hy)
      local dx, dy = tx - mx, ty - my
      want[slot] = { dx, dy }
      if not told_center then
        told_center = true
        log("parts on a cart: %.0f x %.0f cm, drawn %.1f, %.1f cm from where the game put them", hx * 2, hy * 2, dx, dy)
      end
    end
  end
  -- last: move what isn't where it should be
  for _, p in ipairs(list) do
    local st = lifted[p.key]
    if st and DCT.valid(p.c) then
      local w = p.slot and want[p.slot] or { 0, 0 }
      if math.abs(w[1] - st.dx) > 0.3 or math.abs(w[2] - st.dy) > 0.3 or st.dz ~= LIFT then
        st.dx, st.dy, st.dz = w[1], w[2], LIFT
        pcall(function() p.c:K2_SetRelativeLocation({ X = st.x + st.dx, Y = st.y + st.dy, Z = st.z + st.dz }, false, {}, true) end)
      end
    end
  end
end
-- The green "put here" ghost: the game moves it to the compartment you aim at. It goes where the part will be
-- drawn: up by LIFT and to the middle of the bay. If the game puts it back every frame, moving it would only
-- flicker, so then the mod leaves it alone.
local ghost = { resets = 0, since = 0, off = false }
local function ghost_step(actor)
  if ghost.off then return end
  local g = actor.PutGhost
  if not DCT.valid(g) then return end
  local okc, cnt = pcall(function() return g:GetInstanceCount() end)
  if not okc or not cnt or cnt == 0 or not g:IsVisible() then return end
  local key = addr(g)
  local rel = g.RelativeLocation
  local st = lifted[key]
  if st and math.abs(rel.X - (st.x + st.dx)) < 0.5 and math.abs(rel.Y - (st.y + st.dy)) < 0.5
      and math.abs(rel.Z - (st.z + st.dz)) < 0.5 then return end      -- already where it should be
  if st and st.dz ~= 0 then
    local now = os.clock()
    if now - ghost.since > 2 then ghost.since, ghost.resets = now, 0 end
    ghost.resets = ghost.resets + 1
    if ghost.resets > 40 then
      ghost.off = true
      log("the put-here ghost is moved by the game all the time, it stays where the game puts it")
      L.bb("ghost off")
      return
    end
  end
  st = { x = rel.X, y = rel.Y, z = rel.Z, dx = 0, dy = 0, dz = 0 }
  lifted[key] = st
  local mx, my, hx, hy = parts_middle(actor, { { c = g } })
  if not mx then return end
  -- the slot it's over: the one nearest in Y (the game's slots are at X 4, Y +-23.3)
  local best, bd
  for _, p in ipairs(children(actor)) do
    if p.name:match("^Slot%d+$") and DCT.valid(p.c) then
      local b = p.c.RelativeLocation
      local d = math.abs(b.Y - my)
      if not bd or d < bd then best, bd = b, d end
    end
  end
  if not best then return end
  local tx, ty = place_on_tray(best.X, best.Y, hx, hy)
  local dx, dy = tx - mx, ty - my
  st.dx, st.dy, st.dz = dx, dy, LIFT
  pcall(function() g:K2_SetRelativeLocation({ X = st.x + dx, Y = st.y + dy, Z = st.z + LIFT }, false, {}, true) end)
end

local model_off = false
local function lower(actor)
  for _, p in ipairs(children(actor)) do
    local st = lifted[p.key]
    if st and DCT.valid(p.c) then
      pcall(function() p.c:K2_SetRelativeLocation({ X = st.x, Y = st.y, Z = st.z }, false, {}, true) end)
      lifted[p.key] = nil
    end
  end
  kids[addr(actor)] = nil
end
-- the frame isn't drawn by the ModKit, but it would still block light (a black shape) and the game would still
-- draw its orange outline when you aim at the cart. "Only in scene captures" keeps it out of every view, outline
-- included, while the game can still aim at it, so the trays keep taking parts.
local function see_through(actor, names, on)
  for _, n in ipairs(names or {}) do
    pcall(function()
      local c = actor[n]
      if not DCT.valid(c) then return end
      pcall(function() c:SetRenderInDepthPass(not on) end)
      pcall(function() c:SetVisibleInSceneCaptureOnly(on) end)
    end)
  end
end
local function dress()
  if not model or model_off then return end
  for _, a in pairs(carts) do
    if DCT.valid(a) and not DCT.mesh.look_of(a) then
      local keep, frame = parts_of(a)
      if not keep then return end
      local ok, e = pcall(DCT.mesh.apply, a, model, { keep = keep, invisible = frame })
      if not ok then warn("model: %s", tostring(e)); model = nil; return end
      see_through(a, frame, true)
    end
    if DCT.valid(a) and DCT.mesh.look_of(a) then
      local ok, e = pcall(lift, a)
      if not ok then warn("lift: %s", tostring(e)) end
    end
  end
end

-- the player ----------------------------------------------------------------------------------------------------
-- walking around: not in a menu or on the map, and not building
local function walking()
  local pc = DCT.player()
  if not DCT.valid(pc) or pc.bShowMouseCursor then return nil end
  local building = false
  pcall(function() building = pc.Builder:IsValid() and pc.Builder:IsSessionActive() end)
  return not building and pc or nil
end

local function trace(pawn, from, to, ignore)
  local ksl = StaticFindObject(KSL)
  local hit = {}
  local ok, blocked = pcall(function()
    return ksl:LineTraceSingle(pawn, from, to, 0, false, ignore, 0, hit, true, NONE, NONE, 0)
  end)
  return ok and blocked == true
end

-- pushing ---------------------------------------------------------------------------------------------------------
local function rad(d) return math.rad(d) end
push = nil              -- { cart, key, speed, yaw, attached, good }
local attach, detach

local function movement(pawn) local ok, m = pcall(function() return pawn.CharacterMovement end); return ok and DCT.valid(m) and m or nil end

local function release(why)
  local p = push
  push = nil
  if not p then return end
  local pc = DCT.player()
  local pawn = DCT.valid(pc) and pc.Pawn
  local m = pawn and movement(pawn)
  if m and p.speed then pcall(function() m.MaxWalkSpeed = p.speed end) end
  if not DCT.valid(p.cart) then log("let go: the cart is gone"); return end
  detach(p)
  local l, r = p.cart:K2_GetActorLocation(), p.cart:K2_GetActorRotation()
  log("parked at %.0f,%.0f yaw %.0f (%s)", l.X, l.Y, r.Yaw, why or "key")
  L.bb("park", l, r.Yaw, why or "key")
  if why and why ~= "key" then DCT.toast("Let go of the cart", "info") end
  if cfg.grid == false then return end
  -- the game lines it up; the grid takes quarter turns
  local yaw = math.floor((r.Yaw % 360) / 90 + 0.5) * 90
  L.crumb(string.format("lining a cart up on the grid at %.0f,%.0f", l.X, l.Y))
  local ok, e = DCT.move(p.cart, { x = l.X, y = l.Y, z = l.Z, yaw = yaw }, { done = function(done, reason)
    if not done then log("the game didn't line it up (%s), it stays where it is", tostring(reason)) end
  end })
  if not ok then log("the game didn't line it up (%s), it stays where it is", tostring(e)) end
end

local function grab(cart, pc)
  if not DCT.has_authority() then return DCT.toast("Only the host can push carts for now", "info") end
  local pawn = pc.Pawn
  if not DCT.valid(pawn) then return end
  local m = movement(pawn)
  local speed = m and m.MaxWalkSpeed
  if m and cfg.slow ~= false and type(speed) == "number" then pcall(function() m.MaxWalkSpeed = speed * SLOWER end) end
  push = { cart = cart, key = addr(cart), speed = speed, yaw = cart:K2_GetActorRotation().Yaw }
  log("grabbed a cart")
  L.bb("grab", cart:K2_GetActorLocation())
end

local function turn_toward(from, to, most)
  local d = (to - from + 540) % 360 - 180
  if d > most then d = most elseif d < -most then d = -most end
  return from + d
end

-- Pushing. The cart is moved every frame, in step with the player, so it rolls as smooth as walking. It's never
-- attached to the player: a game saved while it was would store the cart's spot relative to the player, and the
-- cart would load somewhere else. Every frame the mod checks the cart's next spot first and doesn't move it into a
-- wall or a machine. How far it may move and turn per frame goes by the time that passed, so it's the same at any
-- frame rate.
local MOVE_RATE = 1500    -- cm a second, at most (it keeps up with a quick turn, 1 m in front of the player)
local TURN_RATE = 540     -- degrees a second, at most: it swings round a bit like something heavy
function attach() end     -- (no longer used; kept so an old call can't fail)
function detach(p) if p then p.attached = false end end

local function blocked(pawn, p, from, x, y, yaw, floor)
  local ignore = { pawn, p.cart }
  local cy, sy = math.cos(rad(yaw)), math.sin(rad(yaw))
  for _, h in ipairs({ 25, 115 }) do
    local z = floor + h
    local mid = { X = x, Y = y, Z = z }
    if trace(pawn, { X = from.X, Y = from.Y, Z = z }, mid, ignore) then return true end
    for _, c in ipairs({ { HALF_X, HALF_Y }, { -HALF_X, HALF_Y }, { HALF_X, -HALF_Y }, { -HALF_X, -HALF_Y } }) do
      local dx, dy = c[1] * cy - c[2] * sy, c[1] * sy + c[2] * cy
      if trace(pawn, mid, { X = x + dx, Y = y + dy, Z = z }, ignore) then return true end
    end
  end
  return false
end

local function step()
  local p = push
  if not p then return end
  if not DCT.valid(p.cart) then return release("gone") end
  local pc = DCT.player()
  if not DCT.valid(pc) then return release("gone") end
  local pawn = pc.Pawn
  if not DCT.valid(pawn) then return release("gone") end
  local t = os.clock()
  local dt = math.max(0, math.min(0.1, t - (p.t or t)))
  p.t = t
  if not walking() then return end                -- a menu or the map is open: the cart waits
  local me = pawn:K2_GetActorLocation()
  local now = p.cart:K2_GetActorLocation()
  local dx, dy = now.X - me.X, now.Y - me.Y
  if dx * dx + dy * dy > LET_GO * LET_GO then return release("far") end
  if dt <= 0 then return end

  local look = pc:GetControlRotation().Yaw
  local half = 90
  pcall(function() half = pawn.CapsuleComponent:GetScaledCapsuleHalfHeight() end)
  local floor = me.Z - half
  local want = look - 90                          -- the handle is at the cart's -Y end, toward the player
  local fx, fy = math.cos(rad(look)), math.sin(rad(look))
  local yaw = turn_toward(p.yaw, want, TURN_RATE * dt)
  local tx, ty = me.X + fx * AHEAD, me.Y + fy * AHEAD
  local gx, gy = tx - now.X, ty - now.Y
  local far = math.sqrt(gx * gx + gy * gy)
  local most = MOVE_RATE * dt
  if far > most then tx, ty = now.X + gx / far * most, now.Y + gy / far * most end
  if far < 0.05 and math.abs(yaw - p.yaw) < 0.01 and math.abs(now.Z - floor) < 0.5 then return end   -- already there
  if blocked(pawn, p, now, tx, ty, yaw, floor) then
    if not p.stuck then p.stuck = true; L.bb("bump", now) end
    return
  end
  p.stuck = false
  p.yaw = yaw
  pcall(function()
    p.cart:K2_SetActorLocationAndRotation({ X = tx, Y = ty, Z = floor }, { Pitch = 0, Yaw = yaw, Roll = 0 }, false, {}, true)
  end)
end
-- every frame where UE4SS has it (4.0), else as often as a timer goes
local every_frame = false
if rawget(_G, "EngineTickAvailable") and type(rawget(_G, "LoopInGameThreadAfterFrames")) == "function" then
  every_frame = pcall(LoopInGameThreadAfterFrames, 1, function()
    if push then local ok, e = pcall(step); if not ok then L.err("pushing: %s", tostring(e)); pcall(release, "error") end end
    return false
  end)
end
if not every_frame then DCT.every(15, function() if push then step() end end) end

DCT.key(KEY, function()
  if push then return release("key") end
  local pc = walking()
  if not pc then return end
  local actor, info = DCT.aim({ reach = REACH })
  local cart = cart_of(info and info.placed) or cart_of(actor)
  if cart then grab(cart, pc) end
end)

-- the outline: the game turns it on for the shelf frame, which nobody sees, so the model copies it
local frames = {}       -- cart address -> its frame parts
local function outline(cart)
  local k = addr(cart)
  local look = DCT.mesh.look_of(cart)
  local pmc = look and look.component
  if not k or not DCT.valid(pmc) then return end
  if not frames[k] then
    local _, names = parts_of(cart)
    frames[k] = {}
    for _, n in ipairs(names or {}) do local c = cart[n]; if DCT.valid(c) then table.insert(frames[k], c) end end
  end
  local lit, stencil = false, nil
  for _, f in ipairs(frames[k]) do
    if DCT.valid(f) and f.bRenderCustomDepth then lit, stencil = true, f.CustomDepthStencilValue end
  end
  if pmc.bRenderCustomDepth ~= lit then
    if lit and stencil then pmc:SetCustomDepthStencilValue(stencil) end
    pmc:SetRenderCustomDepth(lit)
  end
end
DCT.every(15, function()
  for _, a in pairs(carts) do
    if DCT.valid(a) then pcall(outline, a); if not model_off then pcall(ghost_step, a) end end
  end
end)

DCT.every(100, function()
  if model_off then return end
  for _, a in pairs(carts) do
    if DCT.valid(a) and DCT.mesh.look_of(a) then pcall(lift, a) end
  end
end)

-- the hint: which key does what, while looking at a cart or pushing one
local hint_fails = 0
DCT.every(150, function()
  if cfg.hints == false or hint_fails >= 20 then return end
  local pc = walking()
  local h = nil
  if pc and push then h = { title = "Supply cart", keys = { { KEY, "Park" } } }
  elseif pc then
    local actor, info = DCT.aim({ reach = REACH })
    if cart_of(info and info.placed) or cart_of(actor) then h = { title = "Supply cart", keys = { { KEY, "Push" } } } end
  end
  local ok, e = pcall(Hint.show, pc, h)
  if ok then hint_fails = 0; return end
  hint_fails = hint_fails + 1
  if hint_fails == 1 then warn("hint: %s", tostring(e)) end
  if hint_fails >= 20 then pcall(Hint.hide); warn("no more hints, they keep failing") end
end)

DCT.every(1000, function()
  if not DCT.save_data() then return end
  if not found then
    local last = os.time() - ready_at > 30
    local n, all = find_carts(last)
    if n > 0 then log("%d carts found in this save", n) end
    if all or last then found = true end
  end
  swap_new()
  dress()
  remember()
end)

-- the game's own keys: say so if ours is one of them
local function game_keys_check()
  local pc = DCT.player()
  local ctx = DCT.valid(pc) and pc.KeyboardContext
  if not ctx or not DCT.valid(ctx) then return end
  for _, field in ipairs({ "Mappings", "DefaultKeyMappings" }) do
    pcall(function()
      local arr = field == "Mappings" and ctx.Mappings or ctx.DefaultKeyMappings.Mappings
      arr:ForEach(function(_, e)
        local m = e:get()
        local k = m.Key.KeyName:ToString()
        if k == KEY then
          local what = m.Action:GetFName():ToString():gsub("^IA_", "")
          warn("%s is also the game's key for %s", KEY, what)
          DCT.toast("Supply Cart: " .. KEY .. " is also the game's " .. what .. " key. Pick another one in the launcher.", "warning")
        end
      end)
    end)
  end
end

local in_world = false
DCT.on("map_loaded", function()
  if in_world then                        -- back from a game: the game saved itself, the mods' data has to follow
    in_world = false
    local n, why = Leaving.write()
    log("left the game, data of %d mods written%s", n, why and (": " .. why) or "")
  end
  DCT.after(5000, function() if not DCT.save_data() then L.in_game(false) end end)
end)
DCT.on("game_ready", function()
  in_world = true
  L.in_game(true)
  L.bb("game ready")
  lifted = {}
  kids = {}
  frames = {}
  push = nil
  carts, swapping, found, ready_at, lost = {}, {}, false, os.time(), {}
  Hint.forget()
  DCT.after(3000, function() pcall(game_keys_check) end)
end)

-- the cart's look off and on, to tell a problem of the model from one of the cart
DCT.key("F6", { "CONTROL", "SHIFT" }, function()
  model_off = not model_off
  refresh()
  for _, a in pairs(carts) do
    local look = DCT.mesh.look_of(a)
    if model_off and look then
      pcall(function() local _, frame = parts_of(a); see_through(a, frame, false) end)
      pcall(function() look:remove() end); pcall(lower, a)
    end
  end
  dress()
  DCT.toast("Supply Cart: model " .. (model_off and "off" or "on"), "info")
end)

-- Ctrl+Shift+H at a supply shelf: it becomes a cart, or a cart becomes a plain shelf again (a cart is a supply
-- shelf, same price, so nothing is bought or sold). For a cart that a save lost, or to try a shelf as a cart.
DCT.key("H", { "CONTROL", "SHIFT" }, function()
  L.guard("turn", function()
    if push then return end
    local pc = walking()
    if not pc then return end
    local actor, info = DCT.aim({ reach = REACH })
    local sh = (info and info.placed) or actor
    local ok, cls = pcall(function() return sh:GetClass():GetFName():ToString() end)
    if not ok or not tostring(cls):find("SupplyShelf") then return DCT.toast("Look at a supply shelf or a cart", "info") end
    local c = cart_of(sh)
    local l = sh:K2_GetActorLocation()
    if c then
      carts[addr(c)] = nil
      pcall(function() local lk = DCT.mesh.look_of(c); if lk then local _, fr = parts_of(c); see_through(c, fr, false); lk:remove() end end)
      pcall(lower, c)
      log("a cart at %.0f,%.0f is a plain shelf again", l.X, l.Y)
      DCT.toast("That's a plain supply shelf again", "info")
    else
      mark(sh)
      -- it may be one the save lost: that one is found now
      local bi, bd
      for i, w in ipairs(lost) do
        local d = ((w.x or 0) - l.X) ^ 2 + ((w.y or 0) - l.Y) ^ 2
        if not bd or d < bd then bi, bd = i, d end
      end
      if bi then table.remove(lost, bi) end
      log("a supply shelf at %.0f,%.0f is a cart now", l.X, l.Y)
      DCT.toast("That shelf is a supply cart now", "info")
    end
    found = true
    remember()
    dress()
  end)
end)

-- what the mod knows right now, for the bug report
report_now = function()
  local lines = {}
  local function add(f, ...) lines[#lines + 1] = string.format(f, ...) end
  local n = 0
  for _, a in pairs(carts) do
    n = n + 1
    local l, r = a:K2_GetActorLocation(), a:K2_GetActorRotation()
    add("cart %d at %.0f,%.0f,%.0f yaw %.0f, model %s", n, l.X, l.Y, l.Z, r.Yaw, tostring(DCT.mesh.look_of(a) ~= nil))
    for _, p in ipairs(children(a)) do
      if p.slot then
        local ok, m = pcall(measure, a, p.c)
        if ok and m then
          local st = lifted[p.key] or { dx = 0, dy = 0 }
          local en, me = m.engine, m.mesh
          add("  %s: moved %.1f,%.1f%s%s", p.name, st.dx, st.dy,
            en and string.format("; engine box %.1f,%.1f half %.1f x %.1f", en.x, en.y, en.hx, en.hy) or "; no engine box",
            me and string.format("; anchor %.1f,%.1f turned %.0f, mesh box %.1f,%.1f half %.1f x %.1f", me.ax, me.ay, me.turn, me.x, me.y, me.hx, me.hy) or "")
        elseif not ok then add("  %s: %s", p.name, tostring(m)) end
      end
    end
  end
  add("%d carts, pushing %s (riding along %s), key %s, engine boxes %s, model %s, ModKit %s",
    n, tostring(push ~= nil), tostring(push and push.attached or false), KEY, tostring(bounds_call),
    model_off and "off" or (model and "on" or "missing"), tostring(DCT.version))
  add("settings: slow %s, grid %s, hints %s, crash recorder %s, verbose %s", tostring(cfg.slow), tostring(cfg.grid),
    tostring(cfg.hints), tostring(cfg.crash_recorder), tostring(cfg.verbose))
  return table.concat(lines, "\n")
end
DCT.key("F5", { "CONTROL", "SHIFT" }, function() L.guard("report", L.bug_report) end)

log("Supply Cart %s loaded, key %s, pushing %s", tostring(DCT.mod and DCT.mod.version), KEY, every_frame and "every frame" or "on a timer")

-- for the offline tests in tests/ only (nothing sets this in the game)
if rawget(_G, "SUPPLYCART_TEST") then SUPPLYCART_TEST.lift, SUPPLYCART_TEST.lifted = lift, function() return lifted end end
