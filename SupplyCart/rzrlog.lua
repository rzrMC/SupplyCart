--[[
  rzrlog 2: the logs of rzr's Data Center Tycoon mods (Build Mode+, Supply Cart, ...). MIT, same as the mods.

  Every mod ships the same copy of this file, so each one works alone. Several of them together find each other:
  one press of Ctrl+Shift+F5 makes one bug report that holds all of them, and puts it in the out folder of each.

  In a mod's out folder:
    report.txt                       the bug report: the answers for the GitHub form, then everything below
    Report a bug.url                 opens that form on GitHub with the answers already in it
    session.log, session_prev.log    this session and the one before
    errors.log                       warnings and errors of every session (kept short)
    last_action.txt                  the last risky thing the mod did
    blackbox.txt, blackbox_prev.txt  the crash recorder: the last few hundred things the mod did
    crash_latest.txt                 written on the next start if the game closed while you were playing
    rzrlog.txt, now.txt, in_game.txt small notes the mods leave for each other
  Nothing personal goes in: no Windows user name, no Steam name, no paths outside the game folder. Nothing is sent
  anywhere by itself, these are only files.

  Use:
    local L = require("rzrlog").new{
      id = "SupplyCart", title = "Supply Cart", version = "0.1.0", dir = DCT.mod.dir,
      repo = "rzrMC/SupplyCart",             where its bug form is (leave it out: no link)
      after = DCT.after,                     after(ms, fn), on the game thread
      toast = function(text) end,            a short message in the game
      now = function() return "..." end,     what the mod knows right now, for the report
      state = function() return "..." end,   the same in one line, for the crash recorder
      print = function(level, text) end }    where lines go besides the file (default: the UE4SS console)
    L.info("found %d carts", n)   L.warn(...)   L.err(...)   L.debug(...)   string.format style, or one value
    L.log(level, "category", text)
    L.bb("grab", x, y)            a line in the crash recorder
    L.crumb("placing a shelf")    the last risky thing, written right away
    L.guard("name", fn, ...)      runs fn, logs any error with where it happened
    L.in_game(true / false)       a save is loaded or not (the mod says so)
    L.flush()                     call it about 4 times a second: writes the crash recorder when there's something new
    L.recorder(on)  L.verbose(on) settings
    L.bug_report()                the report key: call it from Ctrl+Shift+F5
]]
local M = { VERSION = "2.0.0" }

-- mods this file knows by name. New ones don't have to be here: they find each other while they run, and each one
-- writes down who it met (rzrlog.txt), so a mod that didn't start is found too.
M.FAMILY = { "BuildModePlus", "SupplyCart" }

local ROOT = "../../../"                        -- the game folder, from Win64 (where the game runs)
local UE4SS_LOG = "ue4ss/UE4SS.log"

-- files -----------------------------------------------------------------------------------------------------------
local function read(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = f:read("a"); f:close()
  return t
end
local function write(path, text)
  local f = io.open(path, "w")
  if not f then return false end
  f:write(text); f:close()
  return true
end
local function there(path) local f = io.open(path, "r"); if f then f:close(); return true end; return false end

-- nothing personal: paths are cut to the game folder, a Windows user name is never written
local function scrub(text)
  text = tostring(text)
  text = text:gsub("[A-Za-z]:[\\/][^\n\"'<>|]-[\\/](DCTMods[\\/])", "%1")
  text = text:gsub("[A-Za-z]:[\\/][^\n\"'<>|]-[\\/](ue4ss[\\/])", "%1")
  text = text:gsub("([Uu][Ss][Ee][Rr][Ss][\\/])[^\\/\n]+", "%1<you>")
  return text
end
M.scrub = scrub

local function tail(text, n)
  if not text then return nil end
  if #text <= n then return text end
  local cut = text:sub(-n)
  return "... (" .. (#text - n) .. " bytes before this left out)\n" .. (cut:gsub("^[^\n]*\n", "", 1))
end

-- the mods talk to each other -------------------------------------------------------------------------------------
-- UE4SS shares a value between mods; _G is for mods that live in the same Lua state (the DCT ModKit's)
local function shared(name, value)
  if value ~= nil then
    rawset(_G, name, value)
    pcall(function() ModRef:SetSharedVariable(name, value) end)
    return value
  end
  local v
  pcall(function() v = ModRef:GetSharedVariable(name) end)
  local g = rawget(_G, name)
  if type(v) ~= "string" then v = nil end
  if type(g) ~= "string" then g = nil end
  return v, g
end

local function ids_in(...)
  local list, seen = {}, {}
  for i = 1, select("#", ...) do
    local s = (select(i, ...))
    if type(s) == "string" then
      for id in s:gmatch("[%w_%-]+") do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
    end
  end
  return list, seen
end
-- the ones that run right now
local function running(add_id)
  local v, g = shared("rzrlog_mods")
  local list, seen = ids_in(v, g, add_id)
  if add_id then shared("rzrlog_mods", table.concat(list, ",")) end
  return list, seen
end
M.running = running

-- one clock for all of them, so their lines can be put in order: the time the game started, plus its running time
local base
local function wall()
  if not base then
    local v, g = shared("rzrlog_clock")
    base = tonumber(v or g or "")
    if not base then base = os.time() - os.clock(); shared("rzrlog_clock", string.format("%.3f", base)) end
  end
  return base + os.clock()
end
local function stamp()
  local w = wall()
  return string.format("%s.%03d", os.date("%H:%M:%S", math.floor(w)), math.floor((w % 1) * 1000))
end

-- where a mod keeps its logs: DCTMods first, then ue4ss\Mods
local function out_of(id)
  for _, d in ipairs({ ROOT .. "DCTMods/" .. id .. "/", "ue4ss/Mods/" .. id .. "/" }) do
    for _, o in ipairs({ d .. "out/", d }) do
      if there(o .. "rzrlog.txt") or there(o .. "session.log") then return o, d end
    end
  end
  return nil
end

local function marker_of(out)
  local t = {}
  for k, v in (read(out .. "rzrlog.txt") or ""):gmatch("([%w_]+)=([^\r\n]*)") do t[k] = v end
  return t
end

-- every one of these mods that's installed: the known ones, the running ones, the ones they met, the launcher's list
local function family()
  local ids, seen = {}, {}
  local function add(id) if id and id ~= "" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  for _, id in ipairs(M.FAMILY) do add(id) end
  local _, runs = running()
  for _, id in ipairs((running())) do add(id) end
  for line in (read(ROOT .. "DCTMods/load_order.txt") or ""):gmatch("[^\r\n]+") do
    local id = line:gsub("^%s*%-?", ""):gsub("%s+$", "")
    if id:match("^[%w_%-]+$") and not seen[id] and there(ROOT .. "DCTMods/" .. id .. "/out/rzrlog.txt") then add(id) end
  end
  local out, i = {}, 1
  while ids[i] do
    local id = ids[i]
    local d, dir = out_of(id)
    if d then
      local mark = marker_of(d)
      for _, other in ipairs(ids_in(mark.met)) do if not seen[other] and out_of(other) then add(other) end end
      local mj = read(dir .. "mod.json") or ""
      out[#out + 1] = { id = id, out = d, dir = dir, mark = mark, runs = runs[id] == true,
        version = mark.version or mj:match('"version"%s*:%s*"([^"]+)"') or "?",
        title = mark.title or mj:match('"name"%s*:%s*"([^"]+)"') or id }
    end
    i = i + 1
  end
  return out
end
M.family = family

-- the game ---------------------------------------------------------------------------------------------------------
local function try(fn) local ok, v = pcall(fn); if ok then return v end; return nil end
local function game_version()
  local v = try(function() return StaticFindObject("/Script/EngineSettings.Default__GeneralProjectSettings").ProjectVersion:ToString() end)
  return type(v) == "string" and v ~= "" and v or nil
end
-- the words of the bug form
M.PLAY = { solo = "Single player", host = "Co-op (I'm the host)", guest = "Co-op (I joined someone)" }
M.INSTALL = { kit = "DCTMods folder (ModRack launcher)", hand = "ue4ss Mods folder (by hand)" }
local function play_mode()
  return try(function()
    local g = FindFirstOf("DCTGameState")
    if not g or not g:IsValid() then return nil end
    if g:HasAuthority() == false then return M.PLAY.guest end
    local n = 0
    g.PlayerArray:ForEach(function() n = n + 1 end)
    return n > 1 and M.PLAY.host or M.PLAY.solo
  end)
end

-- UE4SS writes down what it is and which mods it starts: read from there, nothing has to be asked from anyone
local function surroundings()
  local e = { mods = {}, trouble = {} }
  local t = read(UE4SS_LOG)
  if not t then return e end
  if #t > 3000000 then t = t:sub(1, 1000000) .. "\n" .. t:sub(-1000000) end
  -- a mod folder with a private.txt in it (something you make for yourself) stays out of the report
  local seen, hidden = {}, {}
  local function private(name)
    if hidden[name] == nil then
      hidden[name] = there("ue4ss/Mods/" .. name .. "/private.txt") or there(ROOT .. "DCTMods/" .. name .. "/private.txt")
    end
    return hidden[name]
  end
  local function mod(name, version)
    if private(name) then return end
    if seen[name] then
      if version and not e.mods[seen[name]]:find(" ", 1, true) then e.mods[seen[name]] = name .. " " .. version end
      return
    end
    e.mods[#e.mods + 1] = name .. (version and (" " .. version) or "")
    seen[name] = #e.mods
  end
  local OWN = { CheatManagerEnablerMod = true, ConsoleEnablerMod = true, ConsoleCommandsMod = true, Keybinds = true,
    BPModLoaderMod = true, BPML_GenericFunctions = true, SplitScreenMod = true, LineTraceMod = true, DCTModKit = true }
  for line in t:gmatch("[^\r\n]+") do
    e.ue4ss = e.ue4ss or line:match("UE4SS %- (v[%d%.]+[^%-]*)")
    e.modkit = e.modkit or line:match("DCT ModKit ([%d%.]+) starting")
    local id, v = line:match("%[DCTModKit%] loaded ([%w_%-]+) ([%w%.%-]+)")
    if id then mod(id, v) end
    local name = line:match("Starting %a+ mod '([^']+)'") or line:match("Mod '([^']+)' has enabled%.txt")
    if name and not OWN[name] then mod(name) end
    if line:find("[Lua]", 1, true) or line:find("[Error]", 1, true) or line:find("[error]", 1, true) then
      local low = line:lower()
      if (low:find("error", 1, true) or low:find("not loaded", 1, true)) and not low:find("errors.log", 1, true)
        and not low:find("iserror", 1, true) and not line:find("icons: ", 1, true) and #line < 1500 then
        local who
        for n in line:gmatch("%[([%w_%-]+)%]") do if private(n) then who = n end end
        if not who then e.trouble[#e.trouble + 1] = scrub((line:gsub("^%[[^%]]+%]%s*", "", 1))):sub(1, 400) end
        if #e.trouble > 25 then table.remove(e.trouble, 1) end
      end
    end
  end
  if e.ue4ss then e.ue4ss = e.ue4ss:gsub("%s+$", "") end
  return e
end
M.surroundings = surroundings

local function encode(s) return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)) end

-- the answers for a mod's bug form, by the ids the form uses (.github/ISSUE_TEMPLATE/bug_report.yml)
local function answers(m, env)
  local others = {}
  for _, s in ipairs(env.mods) do if s:match("^%S+") ~= m.id then others[#others + 1] = s end end
  if env.modkit then table.insert(others, 1, "DCT ModKit " .. env.modkit) end
  local kit = m.out:find("DCTMods/", 1, true) ~= nil
  return {
    { "version", m.title .. " version", m.version },
    { "game", "Game version", env.game or "(look at the game's main menu, bottom right)", env.game == nil },
    { "install", "Where is it installed?", kit and M.INSTALL.kit or M.INSTALL.hand },
    { "play", "Single player or co-op?", env.play or "(pick one)", env.play == nil },
    { "mods", "Other mods you run", #others > 0 and table.concat(others, ", ") or "none" },
  }
end
local function form_link(m, env)
  local repo = m.mark.repo
  if not repo or not repo:match("^[%w%-_%.]+/[%w%-_%.]+$") then return nil end
  local url = "https://github.com/" .. repo .. "/issues/new?template=bug_report.yml"
  for _, a in ipairs(answers(m, env)) do
    if not a[4] then
      local v = a[3]
      if #v > 1200 then v = v:sub(1, 1200):gsub("[^,]*$", "") .. " ..." end
      url = url .. "&" .. a[1] .. "=" .. encode(v)
    end
  end
  return url
end

-- what went wrong in a mod's session, from its log (works for every version of rzrlog)
local function health(out)
  local n, last = { WARN = 0, ERROR = 0 }, nil
  for line in (read(out .. "session.log") or ""):gmatch("[^\r\n]+") do
    local lv, text = line:match("^%d%d:%d%d:%d%d t%+[%d%.]+s (%u+)%s+(.*)$")
    if n[lv] then n[lv] = n[lv] + 1; last = lv .. ": " .. text end
  end
  if n.WARN + n.ERROR == 0 then return "no errors or warnings", 0 end
  return string.format("%d error%s, %d warning%s, the last one: %s", n.ERROR, n.ERROR == 1 and "" or "s", n.WARN, n.WARN == 1 and "" or "s",
    (last or ""):sub(1, 300)), n.ERROR
end

-- the crash recorders of all of them in one list, in the order things happened
local function timeline(fam, most)
  local all = {}
  for _, m in ipairs(fam) do
    if m.runs then
      for line in (read(m.out .. "blackbox.txt") or ""):gmatch("[^\r\n]+") do
        local t, what = line:match("^(%d%d:%d%d:%d%d%.%d%d%d)%s+(.*)$")
        if t then all[#all + 1] = { t, #all, string.format("%s  %-12s %s", t, m.title, what) } end
      end
    end
  end
  table.sort(all, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end; return a[2] < b[2] end)
  local out = {}
  for i = math.max(1, #all - most + 1), #all do out[#out + 1] = all[i][3] end
  return out
end

-- a mod's logs ----------------------------------------------------------------------------------------------------
function M.new(o)
  local L = { id = o.id, title = o.title or o.id, version = o.version or "?", level = 2, n = { 0, 0, 0, 0 },
    ring = {}, box = {}, dirty = false, recording = o.recorder ~= false, t0 = os.clock(), session = os.date("%Y%m%d-%H%M%S"),
    state = o.state, now = o.now, playing = false }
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
  wall()

  -- the last session's logs become the _prev ones
  pcall(function()
    local s = read(L.out .. "session.log")
    if s and #s > 0 then file("session_prev.log", "w", s) end
    file("session.log", "w", "")
    local e = read(L.out .. "errors.log")
    if e and #e > 120000 then file("errors.log", "w", (e:sub(-60000):gsub("^[^\n]*\n", "", 1))) end
    file("blackbox_prev.txt", "w", read(L.out .. "blackbox.txt") or "")
    file("blackbox.txt", "w", "")
    file("README.txt", "w", L.title .. " logs.\n\n"
      .. "Something broke? In the game, press Ctrl+Shift+F5. That makes two files here:\n"
      .. "  report.txt          everything needed to find the bug, for all of rzr's mods you have\n"
      .. (o.repo and "  Report a bug.url    double-click it: the bug form on GitHub opens with most of it filled in.\n" or "")
      .. (o.repo and "Say what happened, drag report.txt into the form's log box, done.\n" or "")
      .. "After a crash: start the game again, then press Ctrl+Shift+F5.\n\n"
      .. "The other files are what report.txt is made of:\n"
      .. "  session.log, session_prev.log    this session and the one before\n"
      .. "  errors.log                       warnings and errors of every session\n"
      .. "  last_action.txt                  the last risky thing the mod did\n"
      .. "  blackbox.txt, blackbox_prev.txt  the crash recorder\n"
      .. "  crash_latest.txt                 what the mod was doing when the game last closed while you played\n"
      .. "Nothing personal is in them, and nothing is sent anywhere by itself.\n")
  end)

  -- the game closed while a save was loaded: put what we know in crash_latest.txt
  local last_close = "first start"
  pcall(function()
    local flag = read(L.out .. "in_game.txt")
    if flag and flag:find("yes", 1, true) then
      last_close = "while playing"
      local parts = { L.title .. " crash report, written " .. os.date("%Y-%m-%d %H:%M") .. ".",
        "The game closed while a save was loaded (a crash, or it was closed from outside, e.g. Alt+F4).", "",
        "== last action ==", read(L.out .. "last_action.txt") or "(none)", "",
        "== crash recorder (newest last) ==", tail(read(L.out .. "blackbox_prev.txt"), 12000) or "(off or empty)", "",
        "== log ==", tail(read(L.out .. "session_prev.log"), 20000) or "(empty)" }
      file("crash_latest.txt", "w", table.concat(parts, "\n") .. "\n")
    elseif flag then last_close = "normally" end
    file("in_game.txt", "w", "no\n")
  end)
  L.last_close = last_close

  -- the note for the other mods, with everyone this mod ever met (that's still there)
  local function mark()
    local met = {}
    for _, id in ipairs(ids_in(marker_of(L.out).met, table.concat((running()), ","))) do
      if id ~= L.id and out_of(id) then met[#met + 1] = id end
    end
    file("rzrlog.txt", "w", "id=" .. L.id .. "\ntitle=" .. L.title .. "\nversion=" .. L.version .. "\nrzrlog=" .. M.VERSION
      .. "\nrepo=" .. (o.repo or "") .. "\nlast_close=" .. last_close .. "\nmet=" .. table.concat(met, ",") .. "\n")
  end
  pcall(mark)

  -- lines
  local LV = { "DEBUG", "INFO ", "WARN ", "ERROR" }
  local function fmt(s, ...)
    if select("#", ...) > 0 and type(s) == "string" then
      local ok, r = pcall(string.format, s, ...)
      if ok then return r end
    end
    return tostring(s)
  end
  local times, size = {}, 0
  function L.log(lv, cat, text)
    if lv < L.level then return end
    text = scrub(text)
    if cat and cat ~= "" then text = "[" .. cat .. "] " .. text end
    L.n[lv] = L.n[lv] + 1
    -- the same trouble over and over (numbers aside) is written 5 times, then only counted
    if lv >= 3 then
      local key = text:gsub("%d+", "#")
      local c = (times[key] or 0) + 1
      times[key] = c
      if c > 5 then
        if c ~= 10 and c ~= 100 and c % 1000 ~= 0 then return end
        text = text .. "  (" .. c .. " times now)"
      elseif c == 5 then text = text .. "  (from here on only counted)" end
    end
    local line = string.format("%s t+%.1fs %s %s", os.date("%H:%M:%S"), os.clock() - L.t0, LV[lv], text)
    L.ring[#L.ring + 1] = line
    if #L.ring > 400 then table.remove(L.ring, 1) end
    size = size + #line
    if size < 3000000 or lv >= 3 then file("session.log", "a", line .. "\n") end
    if lv >= 3 then file("errors.log", "a", L.session .. " " .. L.version .. " " .. line .. "\n") end
    if o.print then pcall(o.print, lv, text) else print("[" .. L.id .. "] " .. text .. "\n") end
    if lv >= 3 then L.bb(LV[lv]:gsub("%s", ""), text) end
  end
  function L.at(lv, s, ...) L.log(lv, nil, fmt(s, ...)) end
  function L.debug(s, ...) L.at(1, s, ...) end
  function L.info(s, ...) L.at(2, s, ...) end
  function L.warn(s, ...) L.at(3, s, ...) end
  function L.err(s, ...) L.at(4, s, ...) end
  function L.verbose(on) L.level = on and 1 or 2 end

  -- the crash recorder
  local function desc(v)
    if o.desc then local ok, s = pcall(o.desc, v); if ok and s then return tostring(s) end end
    local t = type(v)
    if t == "number" then return (math.floor(v) == v) and string.format("%d", v) or string.format("%.1f", v) end
    if t == "string" then return '"' .. scrub(v):sub(1, 60) .. '"' end
    if t == "table" and v.X then return string.format("(%.0f,%.0f,%.0f)", v.X or 0, v.Y or 0, v.Z or 0) end
    if t == "table" then return "{}" end
    if t == "userdata" then
      return try(function() if v.X then return string.format("(%.0f,%.0f,%.0f)", v.X, v.Y, v.Z or 0) end end) or "obj"
    end
    return tostring(v)
  end
  function L.bb(name, ...)
    if not L.recording then return end
    local parts = {}
    for i = 1, select("#", ...) do
      local ok, s = pcall(desc, (select(i, ...)))
      parts[#parts + 1] = ok and s or "?"
    end
    L.box[#L.box + 1] = string.format("%s  %-22s %s", stamp(), name, table.concat(parts, "  "))
    if #L.box > 400 then table.remove(L.box, 1) end
    L.dirty = true
  end
  function L.flush()
    if not L.recording or not L.dirty then return end
    L.dirty = false
    local st = ""
    if L.state then local ok, s = pcall(L.state); if ok and s then st = "state: " .. scrub(s) .. "\n" end end
    file("blackbox.txt", "w", L.title .. " " .. L.version .. " crash recorder, newest last. Written 4 times a second.\n"
      .. st .. "\n" .. table.concat(L.box, "\n") .. "\n")
  end
  function L.recorder(on)
    on = on ~= false
    if on == L.recording then return end
    L.recording = on
    if not on then L.box = {}; file("blackbox.txt", "w", "(the crash recorder is off in the settings)\n") end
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

  -- what the mod runs in, once per session, so it's also there after a crash
  local told = false
  local function env_now()
    local env = surroundings()
    env.game, env.play = game_version(), play_mode()
    return env
  end
  function L.in_game(yes)
    yes = yes == true
    if yes ~= L.playing then
      L.playing = yes
      L.bb(yes and "save loaded" or "no save loaded")
    end
    file("in_game.txt", "w", yes and "yes\n" or "no\n")
    if yes and not told then
      told = true
      pcall(mark)
      pcall(function()
        local env = env_now()
        L.log(2, "around", string.format("game %s, UE4SS %s, DCT ModKit %s, %s", env.game or "?", env.ue4ss or "?", env.modkit or "none", env.play or "?"))
        L.log(2, "around", "mods: " .. (#env.mods > 0 and table.concat(env.mods, ", ") or "?"))
      end)
    end
  end

  -- the bug report ------------------------------------------------------------------------------------------------
  local function write_report()
    local env, fam = env_now(), family()
    local p = {}
    local function add(...) for i = 1, select("#", ...) do p[#p + 1] = (select(i, ...)) end end
    add("BUG REPORT, " .. os.date("%Y-%m-%d %H:%M") .. "  (rzrlog " .. M.VERSION .. ")", "",
      "How to send it: double-click \"Report a bug.url\" next to this file (the one of the mod with the problem), or open its",
      "link below. The form has these answers in it already. Say what happened and drag this file into the \"Log files\" box.", "")
    for _, m in ipairs(fam) do
      add("==== for the form: " .. m.title .. " ====")
      for _, a in ipairs(answers(m, env)) do add(string.format("%-26s %s", a[2] .. ":", a[3])) end
      local link = form_link(m, env)
      if link then add("link: " .. link) end
      add("")
    end
    add("==== at a glance ====")
    add(string.format("%-26s %s", "UE4SS:", env.ue4ss or "?"))
    for _, m in ipairs(fam) do
      add(string.format("%-26s %s", m.title .. " " .. m.version .. ":", m.runs and (health(m.out)) or "installed, but not running"))
      if m.runs and m.mark.last_close == "while playing" then
        add(string.format("%-26s %s", "", "last time, the game closed while playing (a crash, or Alt+F4)"))
      end
    end
    add("", "Not everything here is from my mods, but it may help. Other errors in UE4SS.log:")
    if #env.trouble == 0 then add("  none") else for _, s in ipairs(env.trouble) do add("  " .. s) end end
    add("")
    for _, m in ipairs(fam) do
      local t = m.runs and read(m.out .. "now.txt")
      local at, body = (t or ""):match("^([%d%.]+)\n(.*)$")
      if at and math.abs(wall() - tonumber(at)) < 10 then add("==== " .. m.title .. " right now ====", body, "") end
    end
    add("==== the last things they did, all mods in order ====")
    local tl = timeline(fam, 150)
    if #tl == 0 then add("(nothing recorded)") else for _, s in ipairs(tl) do add(s) end end
    add("")
    for _, m in ipairs(fam) do
      add("######## " .. m.title .. " " .. m.version .. " ########")
      local fresh = m.mark.last_close == "while playing"
      for _, f in ipairs({ { "session.log", 40000 }, { "crash_latest.txt", fresh and 30000 or 6000 }, { "session_prev.log", 12000 },
          { "blackbox.txt", 12000 }, { "errors.log", 6000 }, { "last_action.txt", 400 } }) do
        local t = read(m.out .. f[1])
        if t and #t > 0 then
          local name = f[1]
          if name == "crash_latest.txt" and not fresh then name = name .. " (an older one, not from last time)" end
          add("== " .. name .. " ==", tail(t, f[2]), "")
        end
      end
    end
    local text = scrub(table.concat(p, "\n")) .. "\n"
    -- the same file in the folder of every one of them: whichever folder the player opens, it's there
    local saved = {}
    for _, m in ipairs(fam) do
      if write(m.out .. "report.txt", text) then saved[#saved + 1] = m.title end
      local link = form_link(m, env)
      if link then write(m.out .. "Report a bug.url", "[InternetShortcut]\r\nURL=" .. link .. "\r\n") end
    end
    return saved, fam
  end

  -- All of these mods get the same key press. Each one writes down what it knows, the first one makes the report.
  function L.bug_report()
    pcall(L.flush)
    local text = ""
    if L.now then
      local ok, s = pcall(L.now)
      text = ok and tostring(s or "") or ("(couldn't be read: " .. tostring(s) .. ")")
    end
    file("now.txt", "w", string.format("%.3f\n%s\n", wall(), scrub(text)))
    local v, g = shared("rzrlog_report")
    local t = tonumber(v or g or "")
    if t and math.abs(wall() - t) < 2 then return false end        -- another one is on it
    shared("rzrlog_report", string.format("%.3f", wall()))
    local function go()
      local ok, saved, fam = pcall(write_report)
      if not ok then
        L.err("bug report: %s", tostring(saved))
        if o.toast then pcall(o.toast, "The bug report couldn't be written. Send the files in the mod's out folder instead.") end
        return
      end
      L.info("bug report saved (%s)", table.concat(saved, ", "))
      local where = L.dir:find("DCTMods", 1, true) and "DCTMods\\" or "ue4ss\\Mods\\"
      where = where .. L.id .. (L.out ~= L.dir and "\\out" or "")
      if o.toast then pcall(o.toast, "Bug report saved: report.txt in " .. where) end
      return fam
    end
    if o.after then o.after(400, go) else go() end
    return true
  end

  file("session.log", "a", "===== " .. L.title .. " " .. L.version .. " session " .. L.session .. " (rzrlog " .. M.VERSION .. ") =====\n")
  if last_close == "while playing" then L.log(2, nil, "the game closed while a save was loaded last time: crash_latest.txt has what this mod was doing") end
  return L
end

return M
