--[[
  rzrlog: the logs of rzr's Data Center Tycoon mods (Build Mode+, Supply Cart, ...). MIT, same as the mods.

  Every mod ships its own copy, so each one works alone. Several of them together find each other's logs,
  and the bug report of any of them holds all of them: one file to send.

  What a mod gets, in its out folder:
    session.log, session_prev.log   this run and the one before
    errors.log                       warnings and errors from every run (kept short)
    last_action.txt                  the last risky thing the mod did (after a crash, look here)
    blackbox.txt, blackbox_prev.txt  the crash recorder: the last few hundred things the mod did, written 4 times a second
    crash_latest.txt                 written on the next start if the game closed while you were playing
    report.txt                       written when you press the mod's report key: everything above, for every
                                     one of these mods that's installed, plus what the mod knows right now
  Nothing personal goes in: no Windows user name, no Steam name, no paths outside the game folder.

  Use:
    local L = require("rzrlog").new{ id = "SupplyCart", title = "Supply Cart", version = "0.1.0", dir = DCT.mod.dir }
    L.info("found %d carts", n)   L.warn(...)   L.err(...)   L.debug(...)   (string.format style, or one value)
    L.bb("grab", x, y)            a line in the crash recorder
    L.crumb("placing a shelf")    the last risky thing, written right away
    L.guard("name", fn, ...)      runs fn, logs any error with where it happened
    L.in_game(true / false)       the mod says when a game is loaded (for crash_latest.txt)
    L.report(extra)               writes out/report.txt; extra is text the mod adds (its state)
    L.recorder(on)                the crash recorder on or off (a setting)

  A mod with logs of its own (Build Mode+) passes attach = true: then rzrlog leaves session.log, errors.log, the
  crash recorder and README.txt to the mod (same file names) and only adds the marker, crash_latest.txt and the report.
]]
local M = { VERSION = "1.1.0" }

-- the mods of the family; a new mod also finds the others by the marker file each one writes (out/rzrlog.txt)
M.FAMILY = { "BuildModePlus", "SupplyCart" }

-- The ones that run right now also tell each other their names (1.1.0): a mod that isn't in the list above is found
-- too, also when it was copied in by hand and so isn't in the launcher's load order. UE4SS shares the value between
-- mods; _G is for mods that live in the same Lua state.
local SHARED = "rzrlog_mods"
local function running(add_id)
  local s = ""
  pcall(function() local v = ModRef:GetSharedVariable(SHARED); if type(v) == "string" then s = v end end)
  local g = rawget(_G, SHARED)
  if type(g) == "string" then s = s .. "," .. g end
  local list, seen = {}, {}
  if add_id then s = s .. "," .. add_id end
  for id in s:gmatch("[%w_]+") do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
  if add_id then
    local all = table.concat(list, ",")
    rawset(_G, SHARED, all)
    pcall(function() ModRef:SetSharedVariable(SHARED, all) end)
  end
  return list
end
M.running = running

local ROOT = "../../../"          -- the game folder, from Win64 (where the game runs)

local function read(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = f:read("a"); f:close()
  return t
end
local function there(path) local f = io.open(path, "r"); if f then f:close(); return true end; return false end
-- nothing personal: paths are cut to the game folder, a Windows user name is never written
local function scrub(text)
  text = tostring(text)
  text = text:gsub("[A-Za-z]:[\\/][^\n\"'<>|]-[\\/](DCTMods[\\/])", "%1")
  text = text:gsub("[A-Za-z]:[\\/][^\n\"'<>|]-[\\/](ue4ss[\\/])", "%1")
  text = text:gsub("([Uu]sers[\\/])[^\\/\n]+", "%1<you>")
  return text
end
M.scrub = scrub

local function tail(text, n)
  if not text then return nil end
  if #text <= n then return text end
  local cut = text:sub(-n)
  return "... (" .. (#text - n) .. " bytes before this left out)\n" .. (cut:gsub("^[^\n]*\n", "", 1))
end

-- where a family mod keeps its logs: launcher install first, then by hand
local function out_of(id)
  for _, d in ipairs({ ROOT .. "DCTMods/" .. id .. "/out/", "ue4ss/Mods/" .. id .. "/out/" }) do
    if there(d .. "session.log") or there(d .. "rzrlog.txt") then return d end
  end
  return nil
end

-- every family mod that's installed: the known ones, and any other mod in the launcher's list with a marker
local function family()
  local ids, seen = {}, {}
  local function add(id) if id and id ~= "" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  for _, id in ipairs(M.FAMILY) do add(id) end
  for _, id in ipairs(running()) do add(id) end
  local lo = read(ROOT .. "DCTMods/load_order.txt")
  if lo then
    for line in lo:gmatch("[^\r\n]+") do
      local id = line:gsub("^%s*%-?", ""):gsub("%s+$", "")
      if id ~= "" and not seen[id] and there(ROOT .. "DCTMods/" .. id .. "/out/rzrlog.txt") then add(id) end
    end
  end
  local out = {}
  for _, id in ipairs(ids) do
    local d = out_of(id)
    if d then
      local marker = read(d .. "rzrlog.txt") or ""
      local mj = read(d .. "../mod.json") or ""
      out[#out + 1] = { id = id, out = d,
        version = marker:match("version=([%w%.%-]+)") or mj:match('"version"%s*:%s*"([^"]+)"'),
        title = marker:match("title=([^\r\n]+)") or mj:match('"name"%s*:%s*"([^"]+)"') }
    end
  end
  return out
end
M.family = family

function M.new(o)
  local L = { id = o.id, title = o.title or o.id, version = o.version or "?", level = 2, n = { 0, 0, 0, 0 },
    ring = {}, box = {}, dirty = false, recording = o.recorder ~= false, t0 = os.clock(), session = os.date("%Y%m%d-%H%M%S") }
  local dir = (tostring(o.dir or ""):gsub("\\", "/"):gsub("/+$", ""))
  if dir == "" then dir = "ue4ss/Mods/" .. L.id end
  L.dir = dir .. "/"
  L.out = L.dir .. "out/"
  -- a zip unpacked by hand can come without the out folder, and Lua can't make one: then the mod's own folder
  local probe = io.open(L.out .. "README.txt", "a")
  if probe then probe:close() else L.out = L.dir end

  local function file(name, mode, text)
    local f = io.open(L.out .. name, mode)
    if f then f:write(text); f:close(); return true end
    return false
  end
  L.file = file
  running(L.id)

  -- the last run's logs become the _prev ones
  if not o.attach then pcall(function()
    local s = read(L.out .. "session.log")
    if s and #s > 0 then file("session_prev.log", "w", s) end
    file("session.log", "w", "")
    local e = read(L.out .. "errors.log")
    if e and #e > 120000 then file("errors.log", "w", e:sub(-60000)) end
    local b = read(L.out .. "blackbox.txt")
    if b then file("blackbox_prev.txt", "w", b) end
    file("README.txt", "w", L.title .. " logs (rzrlog " .. M.VERSION .. ").\n"
      .. "session.log: this session.  session_prev.log: the one before.  errors.log: all warnings and errors.\n"
      .. "last_action.txt: the last risky thing the mod did.  blackbox.txt / blackbox_prev.txt: the crash recorder.\n"
      .. "crash_latest.txt: what the mod was doing when the game last closed while you played.\n"
      .. "report.txt: made by the mod's report key, with the logs of all of rzr's mods. Send this one.\n"
      .. "Nothing personal is in these files.\n")
  end) end
  pcall(file, "rzrlog.txt", "w", "id=" .. L.id .. "\ntitle=" .. L.title .. "\nversion=" .. L.version .. "\nrzrlog=" .. M.VERSION .. "\n")

  -- the game closed while a game was loaded last time: put what we know in crash_latest.txt
  pcall(function()
    local flag = read(L.out .. "in_game.txt")
    if flag and flag:find("yes", 1, true) then
      local parts = { L.title .. " crash report, written " .. os.date("%Y-%m-%d %H:%M") .. ".",
        "The game closed while a game was loaded (a crash, or the game was closed from outside, e.g. Alt+F4).", "",
        "== last action ==", read(L.out .. "last_action.txt") or "(none)", "",
        "== crash recorder (newest last) ==", tail(read(L.out .. "blackbox_prev.txt"), 12000) or "(off or empty)", "",
        "== log ==", tail(read(L.out .. "session_prev.log"), 20000) or "(empty)" }
      file("crash_latest.txt", "w", table.concat(parts, "\n") .. "\n")
    end
    file("in_game.txt", "w", "no\n")
  end)

  local LV = { "DEBUG", "INFO ", "WARN ", "ERROR" }
  local function fmt(s, ...)
    if select("#", ...) > 0 and type(s) == "string" then
      local ok, r = pcall(string.format, s, ...)
      if ok then return r end
    end
    return tostring(s)
  end
  function L.at(lv, s, ...)
    if lv < L.level then return end
    local text = scrub(fmt(s, ...))
    local line = string.format("%s t+%.1fs %s %s", os.date("%H:%M:%S"), os.clock() - L.t0, LV[lv], text)
    L.n[lv] = L.n[lv] + 1
    L.ring[#L.ring + 1] = line
    if #L.ring > 400 then table.remove(L.ring, 1) end
    file("session.log", "a", line .. "\n")
    if lv >= 3 then file("errors.log", "a", L.session .. " " .. line .. "\n") end
    if o.print then pcall(o.print, lv, text) else print("[" .. L.id .. "] " .. text .. "\n") end
    if lv >= 3 then L.bb(LV[lv], text) end
  end
  function L.debug(s, ...) L.at(1, s, ...) end
  function L.info(s, ...) L.at(2, s, ...) end
  function L.warn(s, ...) L.at(3, s, ...) end
  function L.err(s, ...) L.at(4, s, ...) end
  function L.verbose(on) L.level = on and 1 or 2 end

  -- the crash recorder
  local function desc(v)
    local t = type(v)
    if t == "number" then return (math.floor(v) == v) and tostring(v) or string.format("%.1f", v) end
    if t == "string" then return '"' .. scrub(v):sub(1, 60) .. '"' end
    if t == "table" and v.X then return string.format("(%.0f,%.0f,%.0f)", v.X or 0, v.Y or 0, v.Z or 0) end
    if t == "userdata" then return "obj" end
    return tostring(v)
  end
  function L.bb(name, ...)
    if not L.recording then return end
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = desc((select(i, ...))) end
    local c = os.clock()
    L.box[#L.box + 1] = string.format("%s.%03d  %-20s %s", os.date("%H:%M:%S"), math.floor((c % 1) * 1000), name, table.concat(parts, "  "))
    if #L.box > 400 then table.remove(L.box, 1) end
    L.dirty = true
  end
  L.state = o.state      -- function returning one line of the mod's state, for the recorder and the report
  function L.flush()
    if not L.recording or not L.dirty then return end
    L.dirty = false
    local st = ""
    if L.state then local ok, s = pcall(L.state); if ok and s then st = "state: " .. tostring(s) .. "\n" end end
    file("blackbox.txt", "w", L.title .. " " .. L.version .. " crash recorder, newest last. Written 4 times a second.\n"
      .. st .. "\n" .. table.concat(L.box, "\n") .. "\n")
  end
  function L.recorder(on)
    L.recording = on ~= false
    if not L.recording then file("blackbox.txt", "w", "(the crash recorder is off in the settings)\n") end
  end
  function L.crumb(what)
    file("last_action.txt", "w", os.date("%H:%M:%S ") .. scrub(what) .. "\n")
    L.bb("ACTION", tostring(what))
    pcall(L.flush)
  end
  function L.guard(name, fn, ...)
    local tb = (debug and debug.traceback) or function(m) return m end
    local res = table.pack(xpcall(fn, tb, ...))
    if not res[1] then L.err("%s: %s", tostring(name or "?"), tostring(res[2])) end
    return table.unpack(res, 1, res.n)
  end
  function L.in_game(yes) file("in_game.txt", "w", yes and "yes\n" or "no\n") end

  -- one file to send: this mod's state, then every family mod's logs
  function L.report(extra)
    pcall(L.flush)
    local p = { "Bug report from " .. L.title .. " " .. L.version .. ", " .. os.date("%Y-%m-%d %H:%M") .. " (rzrlog " .. M.VERSION .. ")", "" }
    if extra and extra ~= "" then p[#p + 1] = "== " .. L.title .. " right now =="; p[#p + 1] = extra; p[#p + 1] = "" end
    local fam = family()
    local names = {}
    for _, m in ipairs(fam) do names[#names + 1] = (m.title or m.id) .. " " .. (m.version or "?") end
    p[#p + 1] = "rzr's mods installed: " .. (#names > 0 and table.concat(names, ", ") or L.title)
    p[#p + 1] = ""
    for _, m in ipairs(fam) do
      local mine = m.id == L.id
      local d = mine and L.out or m.out
      p[#p + 1] = "######## " .. (m.title or m.id) .. " " .. (m.version or "?") .. " ########"
      for _, f in ipairs({ { "session.log", 30000 }, { "crash_latest.txt", 20000 }, { "blackbox.txt", 8000 },
          { "session_prev.log", 12000 }, { "last_action.txt", 400 } }) do
        local t = read(d .. f[1])
        if t and #t > 0 then p[#p + 1] = "== " .. f[1] .. " =="; p[#p + 1] = tail(t, f[2]); p[#p + 1] = "" end
      end
    end
    file("report.txt", "w", table.concat(p, "\n") .. "\n")
    return L.out .. "report.txt"
  end

  if not o.attach then file("session.log", "a", "===== " .. L.title .. " " .. L.version .. " session " .. L.session .. " (rzrlog " .. M.VERSION .. ") =====\n") end
  return L
end

return M
