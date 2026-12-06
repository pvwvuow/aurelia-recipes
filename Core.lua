local ADDON, ns = ...
local K = ns.K
ns.title = "Recipe Tracker"

local DEFAULTS = {
  v = 1,
  chars = {},
  ui = { pos = {} },
  opt = { tooltip = true, minimap = { angle = 300, hide = false } },
}

local db, cur
ns.index = { byName = {}, craft = {} }
ns.reqPattern = K.Pattern(ITEM_MIN_SKILL or "Requires %s (%d)")

function ns.Prof(name)
  local p = cur.profs[name]
  if not p then
    p = { recipes = {} }
    cur.profs[name] = p
  end
  return p
end

function ns.Label(key)
  local c = db.chars[key] or {}
  local name = c.name or key:match("^[^-]+") or key
  if c.realm and c.realm ~= GetRealmName() then name = name .. "-" .. c.realm end
  return K.Colored(name, K.ClassHex(c.class))
end

-- The requirement text can name the profession alone ("Alchemy", Classic) or with its expansion
-- ("Khaz Algar Alchemy", "Outland Alchemy", in any word order on other locales).
-- Returns the profession, then how its skill is known:
--   "base"  the requirement is the profession itself, p.rank applies
--   "child" the requirement is the expansion we scanned, p.childRank applies
--   "other" another expansion of a profession the character has: skill unknown
function ns.FindProf(c, prof)
  if not c.profs or type(prof) ~= "string" then return nil end
  if c.profs[prof] then return c.profs[prof], "base" end
  for _, p in pairs(c.profs) do
    if p.child == prof then return p, "child" end
  end
  for pname, p in pairs(c.profs) do
    if type(pname) == "string" and pname ~= "" and prof:find(pname, 1, true) then return p, "other" end
  end
  return nil
end

function ns.Rebuild()
  local byName, craft = {}, {}
  for key, c in pairs(db.chars) do
    for pname, p in pairs(c.profs or {}) do
      for rname, item in pairs(p.recipes or {}) do
        local l = rname:lower()
        local e = byName[l]
        if not e then
          e = { name = rname, who = {} }
          byName[l] = e
        end
        e.who[#e.who + 1] = { key = key, prof = pname }
        if type(item) == "number" then
          craft[item] = craft[item] or {}
          table.insert(craft[item], { key = key, prof = pname })
        end
      end
    end
  end
  ns.index.byName, ns.index.craft = byName, craft
end

-- scanning ------------------------------------------------------------------------------------
-- Retail: C_TradeSkillUI. Returns true when it scanned something.
local function ScanRetail()
  local T = C_TradeSkillUI
  if not T or not T.GetAllRecipeIDs or not T.GetRecipeInfo or not T.GetBaseProfessionInfo then return false end
  if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
    or (T.IsNPCCrafting and T.IsNPCCrafting()) then return true end
  if T.IsTradeSkillReady and not T.IsTradeSkillReady() then return true end
  local base = T.GetBaseProfessionInfo()
  local prof = type(base) == "table" and base.professionName
  if type(prof) ~= "string" or prof == "" then return false end
  local p = ns.Prof(prof)
  p.rank, p.max = base.skillLevel, base.maxSkillLevel
  local child = T.GetChildProfessionInfo and T.GetChildProfessionInfo()
  if type(child) == "table" and type(child.professionName) == "string" and child.professionName ~= prof then
    p.child, p.childRank, p.childMax = child.professionName, child.skillLevel, child.maxSkillLevel
  end
  for _, rid in ipairs(T.GetAllRecipeIDs() or {}) do
    local r = T.GetRecipeInfo(rid)
    if type(r) == "table" and r.learned and type(r.name) == "string" then
      if p.recipes[r.name] == nil or p.recipes[r.name] == true then
        local id
        if T.GetRecipeOutputItemData then
          local ok, out = pcall(T.GetRecipeOutputItemData, rid)
          if ok and type(out) == "table" and type(out.itemID) == "number" then id = out.itemID end
        end
        p.recipes[r.name] = id or true
      end
    end
  end
  p.scanned = time()
  return true
end

local function ScanClassicTrade()
  if not GetTradeSkillLine or not GetNumTradeSkills then return end
  if IsTradeSkillLinked and IsTradeSkillLinked() then return end
  local prof, rank, maxRank = GetTradeSkillLine()
  if type(prof) ~= "string" or prof == "" or prof == "UNKNOWN" then return end
  local n = GetNumTradeSkills() or 0
  if n == 0 then return end
  local p = ns.Prof(prof)
  p.rank, p.max = rank, maxRank
  for i = 1, n do
    local name, kind = GetTradeSkillInfo(i)
    if type(name) == "string" and kind ~= "header" and kind ~= "subheader" then
      local id = K.IDFromLink(GetTradeSkillItemLink and GetTradeSkillItemLink(i))
      p.recipes[name] = id or p.recipes[name] or true
    end
  end
  p.scanned = time()
end

-- Enchanting (and nothing else with a skill) uses the old Craft window on Classic Era.
local function ScanCraft()
  if not GetCraftDisplaySkillLine or not GetNumCrafts then return end
  local prof, rank, maxRank = GetCraftDisplaySkillLine()
  if type(prof) ~= "string" or prof == "" or type(rank) ~= "number" or (maxRank or 0) <= 0 then return end
  local n = GetNumCrafts() or 0
  if n == 0 then return end
  local p = ns.Prof(prof)
  p.rank, p.max = rank, maxRank
  for i = 1, n do
    local name, _, kind = GetCraftInfo(i)
    if type(name) == "string" and kind ~= "header" then
      p.recipes[name] = p.recipes[name] or true
    end
  end
  p.scanned = time()
end

local function UpdateSkills()
  if not cur then return end
  if GetProfessions and GetProfessionInfo then
    local idx = { GetProfessions() }
    local present, found = {}, 0
    for i = 1, select("#", GetProfessions()) do
      local ix = idx[i]
      if ix then
        local name, _, rank, maxRank = GetProfessionInfo(ix)
        if type(name) == "string" then
          present[name] = true
          found = found + 1
          local p = cur.profs[name]
          if p then p.rank, p.max = rank, maxRank end
        end
      end
    end
    -- a profession that is gone was unlearned (only trusted when the list came back at all)
    if found > 0 then
      for name in pairs(cur.profs) do
        if not present[name] then cur.profs[name] = nil end
      end
    end
  elseif GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() or 0 do
      local name, header, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      if not header and type(name) == "string" and cur.profs[name] then
        cur.profs[name].rank, cur.profs[name].max = rank, maxRank
      end
    end
  end
end

-- tooltips ------------------------------------------------------------------------------------
function ns.Requirement(lines)
  for _, l in ipairs(lines) do
    local prof, lvl = strtrim(K.Plain(l)):match(ns.reqPattern)
    if prof then return strtrim(prof), tonumber(lvl) end
  end
end

local function Sorted(t)
  table.sort(t)
  return t
end

function ns.TooltipFor(id, lines)
  local out = {}
  local _, _, _, _, _, classID = K.ItemInstant(id)
  if classID == 9 then
    local iname = K.ItemInfo(id) or lines[1]
    local rname = type(iname) == "string" and iname:match("^[^:]+:%s*(.+)$")
    if rname then
      rname = strtrim(rname)
      local prof, req = ns.Requirement(lines)
      local entry = ns.index.byName[rname:lower()]
      local knownBy, known, can, low, has = {}, {}, {}, {}, {}
      if entry then
        for _, w in ipairs(entry.who) do
          if not knownBy[w.key] then
            knownBy[w.key] = true
            known[#known + 1] = ns.Label(w.key)
          end
        end
      end
      if prof then
        for key, c in pairs(db.chars) do
          if not knownBy[key] then
            local p, how = ns.FindProf(c, prof)
            if p and how == "other" then
              has[#has + 1] = ns.Label(key)
            elseif p then
              local rank = ((how == "child") and p.childRank or p.rank) or 0
              if not req or rank >= req then
                can[#can + 1] = ns.Label(key) .. " (" .. rank .. ")"
              else
                low[#low + 1] = ns.Label(key) .. " (" .. rank .. "/" .. req .. ")"
              end
            end
          end
        end
      end
      if #known > 0 then out[#out + 1] = "|cff80d080Known by:|r " .. table.concat(Sorted(known), ", ") end
      if #can > 0 then out[#out + 1] = "|cffe6c77aCan learn now:|r " .. table.concat(Sorted(can), ", ") end
      if #low > 0 then out[#out + 1] = "|cfff2a659Needs more skill:|r " .. table.concat(Sorted(low), ", ") end
      if #has > 0 then out[#out + 1] = "|cffa0a0a0Has the profession:|r " .. table.concat(Sorted(has), ", ") end
      if #known == 0 and #can == 0 and #low == 0 and #has == 0 and prof then
        out[#out + 1] = "|cff999999None of your characters has " .. prof .. "|r"
      end
    end
  end
  local cr = ns.index.craft[id]
  if cr then
    local seen, who = {}, {}
    for _, w in ipairs(cr) do
      if not seen[w.key] then
        seen[w.key] = true
        who[#who + 1] = ns.Label(w.key) .. " (" .. w.prof .. ")"
      end
    end
    out[#out + 1] = "|cffe6c77aCrafted by:|r " .. table.concat(Sorted(who), ", ")
  end
  return out
end

local function OnItem(tt, id, data)
  if not db or not db.opt.tooltip then return end
  local out = ns.TooltipFor(id, K.TooltipLines(tt, data))
  if #out == 0 then return end
  tt:AddLine(" ")
  for _, l in ipairs(out) do tt:AddLine(l, 1, 1, 1, true) end
  tt:Show()
end

function ns.Search(q)
  q = strtrim(q or ""):lower()
  local res = {}
  if #q < 2 then return res end
  for l, e in pairs(ns.index.byName) do
    if l:find(q, 1, true) then res[#res + 1] = e end
  end
  table.sort(res, function(a, b) return a.name < b.name end)
  return res
end

function ns.Forget(key, prof)
  local c = db.chars[key]
  if not c or not c.profs then return end
  c.profs[prof] = nil
  ns.Rebuild()
end

-- events -------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
local queued = {}
local function Queue(kind)
  if queued[kind] then return end
  queued[kind] = true
  C_Timer.After(0.5, function()
    queued[kind] = nil
    if kind == "craft" then
      ScanCraft()
    elseif not ScanRetail() then
      ScanClassicTrade()
    end
    ns.Rebuild()
    if ns.Refresh then ns.Refresh() end
  end)
end

f:SetScript("OnEvent", function(self, ev, a1)
  if ev == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    AureliaRecipesDB = K.Defaults(AureliaRecipesDB, DEFAULTS)
    db = AureliaRecipesDB
    ns.db = db
    self:UnregisterEvent("ADDON_LOADED")
  elseif ev == "PLAYER_LOGIN" then
    ns.me = K.CharKey()
    db.chars[ns.me] = K.Defaults(db.chars[ns.me], { profs = {} })
    cur = db.chars[ns.me]
    ns.cur = cur
    cur.name = UnitName("player")
    cur.realm = GetRealmName()
    local _, class = UnitClass("player")
    cur.class = class
    ns.Rebuild()
    K.HookItemTooltip(OnItem)
    if ns.CreateMinimap then ns.CreateMinimap() end
    K.On(self, "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
      "CRAFT_SHOW", "CRAFT_UPDATE", "SKILL_LINES_CHANGED")
    C_Timer.After(10, UpdateSkills)
  elseif ev == "CRAFT_SHOW" or ev == "CRAFT_UPDATE" then
    Queue("craft")
  elseif ev == "SKILL_LINES_CHANGED" then
    UpdateSkills()
    ns.Rebuild()
  else
    Queue("trade")
  end
end)
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")

SLASH_AURELIARECIPES1 = "/recipes"
SLASH_AURELIARECIPES2 = "/arecipes"
SlashCmdList.AURELIARECIPES = function(msg)
  if not db then return end
  msg = strtrim(msg or "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    ns.Toggle()
  elseif cmd == "find" or cmd == "search" then
    ns.Show(1, rest)
  elseif cmd == "tooltip" then
    db.opt.tooltip = not db.opt.tooltip
    K.Print("recipe info in tooltips: " .. (db.opt.tooltip and "on" or "off"))
  elseif cmd == "minimap" then
    db.opt.minimap.hide = not db.opt.minimap.hide
    if ns.UpdateMinimap then ns.UpdateMinimap() end
  else
    K.Print("/recipes  open the window")
    K.Print("/recipes find <name>  which characters know a recipe")
    K.Print("/recipes tooltip  tooltip lines on/off")
    K.Print("/recipes minimap  minimap button on/off")
    K.Print("Open each profession window once per character to record its recipes.")
  end
end

function AureliaRecipes_OnAddonCompartmentClick()
  if ns.Toggle then ns.Toggle() end
end
