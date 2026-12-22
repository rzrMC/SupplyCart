-- "Leave game" saves the game and closes the world right after it. The ModKit (0.8.8) looks at a new save 30 ms later,
-- finds no game any more and leaves the mods' data as it was at the save before: what a player did since then is lost,
-- although the game itself kept it. The ModKit still has the data at that point, so it's asked to write it once the
-- main menu is there. After a crash there's no main menu, so nothing is written that the game didn't save.
-- Shared by rzr's mods. MIT.
local M = {}
function M.write()
  local ok, n = pcall(function()
    local saves = require("dctmk.saves")
    if type(saves) ~= "table" or type(saves.write_all) ~= "function" or not saves.slot then return 0 end
    return saves.write_all("left the game")
  end)
  return ok and tonumber(n) or 0, not ok and tostring(n) or nil
end
return M
