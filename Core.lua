local ADDON, ns = ...
local K = ns.K
ns.title = "Recipe Tracker"
local metadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = (metadata and metadata(ADDON, "Version")) or "1.2.0"

local DEFAULTS = {
  v = 1,
  chars = {},
  ui = { pos = {}, browse = {}, marks = {}, wanted = {} },
  opt = { tooltip = true, bothFactions = false, minimap = { angle = 300, hide = false } },
}

local db, cur
ns.index = { byName = {}, craft = {}, spell = {}, count = 0 }

-- The profession window and the skill list do not always use the same name.
local ALIAS = { Smelting = "Mining" }
ns.profAlias = ALIAS

-- The game reports profession names in its own language; the recipe data is English.
-- Each profession has a spell with the same name, which gives the translation.
local PROF_SPELLS = {
  Alchemy = { 2259 }, Blacksmithing = { 2018 }, Cooking = { 2550 }, Enchanting = { 7411 },
  Engineering = { 4036 }, ["First Aid"] = { 3273 }, Fishing = { 7620 }, Leatherworking = { 2108 },
  Mining = { 2575, 2656 }, Tailoring = { 3908 },
}

function ns.SpellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local localProfs
function ns.CanonProf(name)
  if PROF_SPELLS[name] then return name end
  if ALIAS[name] then return ALIAS[name] end
  if not localProfs then
    localProfs = {}
    for prof, ids in pairs(PROF_SPELLS) do
      for _, id in ipairs(ids) do
        local n = ns.SpellName(id)
        if n then localProfs[n] = prof end
      end
    end
  end
  return localProfs[name] or name
end
ns.reqPattern = K.Pattern(ITEM_MIN_SKILL or "Requires %s (%d)")

function ns.Prof(name)
  local p = cur.profs[name]
  if not p then
    -- "Mining" from the skill list and "Smelting" from the window are one profession
    local canon = ns.CanonProf(name)
    for other, entry in pairs(cur.profs) do
      if ns.CanonProf(other) == canon and not next(entry.recipes or {}) then
        p = entry
        cur.profs[other] = nil
        break
      end
    end
    p = p or { recipes = {} }
    cur.profs[name] = p
  end
  p.recipes = p.recipes or {}
  p.spells = p.spells or {}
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
  local want = prof:lower()
  for pname, p in pairs(c.profs) do
    if type(pname) == "string" and pname:lower() == want then return p, "base" end
  end
  for _, p in pairs(c.profs) do
    if type(p.child) == "string" and p.child:lower() == want then return p, "child" end
  end
  for pname, p in pairs(c.profs) do
    if type(pname) == "string" and pname ~= "" and want:find(pname:lower(), 1, true) then return p, "other" end
  end
  return nil
end

function ns.Rebuild()
  local byName, craft, spell, count = {}, {}, {}, 0
  for key, c in pairs(db.chars) do
    for pname, p in pairs(c.profs or {}) do
      for rname, id in pairs(p.spells or {}) do
        if p.recipes and p.recipes[rname] then
          spell[id] = spell[id] or {}
          table.insert(spell[id], { key = key, prof = pname })
        end
      end
      for rname, item in pairs(p.recipes or {}) do
        local l = rname:lower()
        local e = byName[l]
        if not e then
          e = { name = rname, who = {} }
          byName[l] = e
          count = count + 1
        end
        e.who[#e.who + 1] = { key = key, prof = pname }
        if type(item) == "number" then
          craft[item] = craft[item] or {}
          table.insert(craft[item], { key = key, prof = pname })
        end
      end
    end
  end
  ns.index.byName, ns.index.craft, ns.index.spell, ns.index.count = byName, craft, spell, count
end

-- Learned recipes are stored by (localized) name; recipes[name] is the crafted item id or
-- true, spells[name] the recipe's spell id where the client tells it. The browser data is
-- English, so it matches by name, then spell id, then by an item only one recipe makes.
function ns.LearnedHere(prof, key)
  local set, rank = { names = {}, spells = {}, items = {} }, nil
  local c = key and db.chars[key] or cur
  if not c then return set, rank end
  for pname, p in pairs(c.profs or {}) do
    if ns.CanonProf(pname) == prof then
      if p.rank and (not rank or p.rank > rank) then rank = p.rank end
      for rname, item in pairs(p.recipes or {}) do
        if type(rname) == "string" then
          set.names[rname:lower()] = true
          if type(item) == "number" then set.items[item] = true end
        end
      end
      for _, spell in pairs(p.spells or {}) do set.spells[spell] = true end
    end
  end
  return set, rank
end

local makers = {}
local function UniqueItem(prof, item)
  if not makers[prof] then
    local count = {}
    for _, r in ipairs((ns.vanilla or {})[prof] or {}) do
      if r.item then count[r.item] = (count[r.item] or 0) + 1 end
    end
    makers[prof] = count
  end
  return makers[prof][item] == 1
end

function ns.IsLearned(set, prof, r)
  if set.names[r.name:lower()] or set.spells[r.spell] then return true end
  local loc = ns.SpellName(r.spell)
  if loc and set.names[loc:lower()] then return true end
  return r.item ~= nil and set.items[r.item] == true and UniqueItem(prof, r.item)
end

-- Labels of every character who knows this recipe of the data.
function ns.WhoKnowsRecipe(prof, r)
  local out, seen = {}, {}
  local function add(list)
    for _, w in ipairs(list or {}) do
      if not seen[w.key] and ns.CanonProf(w.prof) == prof then
        seen[w.key] = true
        out[#out + 1] = ns.Label(w.key)
      end
    end
  end
  local byName = ns.index.byName
  local e = byName[r.name:lower()]
  add(e and e.who)
  local loc = ns.SpellName(r.spell)
  e = loc and byName[loc:lower()]
  add(e and e.who)
  add(ns.index.spell[r.spell])
  if r.item and UniqueItem(prof, r.item) then add(ns.index.craft[r.item]) end
  table.sort(out)
  return out
end

-- Skill-up colour of a recipe at a skill level: "orange", "yellow", "green", "gray", "locked"
-- when the skill is still too low, nil when unknown.
function ns.Difficulty(r, rank)
  if not rank or not r.gray then return nil end
  if rank < (r.skill or 0) then return "locked" end
  if rank < r.yellow then return "orange" end
  if rank < math.floor((r.yellow + r.gray) / 2) then return "yellow" end
  if rank < r.gray then return "green" end
  return "gray"
end

-- Every recorded character as { key, label }, the current one first.
function ns.Characters()
  local keys = {}
  for key, c in pairs(db.chars) do
    if key ~= ns.me and next(c.profs or {}) then keys[#keys + 1] = key end
  end
  table.sort(keys)
  table.insert(keys, 1, ns.me)
  local out = {}
  for _, key in ipairs(keys) do out[#out + 1] = { key = key, label = ns.Label(key) } end
  return out
end

-- "name" or "name-realm" (any case) of a recorded character other than the current one.
function ns.FindCharacter(text)
  local want = strtrim(text or ""):lower()
  if want == "" then return nil end
  local found, n = nil, 0
  for key, c in pairs(db.chars) do
    if key ~= ns.me then
      if key:lower() == want then return key end
      if (c.name or ""):lower() == want then found, n = key, n + 1 end
    end
  end
  if n == 1 then return found end
end

function ns.ForgetCharacter(key)
  if key == ns.me or not db.chars[key] then return false end
  db.chars[key] = nil
  ns.Rebuild()
  return true
end

-- Profession names the current character has (canonical names, sorted).
function ns.MyProfessions()
  local out, seen = {}, {}
  if cur then
    for pname in pairs(cur.profs or {}) do
      local canon = ns.CanonProf(pname)
      if not seen[canon] then
        seen[canon] = true
        out[#out + 1] = canon
      end
    end
  end
  table.sort(out)
  return out
end

-- How many characters and professions have recipes recorded (for the empty states).
function ns.Recorded()
  local chars, profs = 0, 0
  for _, c in pairs(db.chars) do
    local any = false
    for _, p in pairs(c.profs or {}) do
      if next(p.recipes or {}) then
        profs = profs + 1
        any = true
      end
    end
    if any then chars = chars + 1 end
  end
  return chars, profs
end

-- scanning ------------------------------------------------------------------------------------
-- Modern clients: C_TradeSkillUI. Returns true only when it really read this profession; any
-- other answer lets the classic scanner try, and the next trade skill event tries again.
local function ScanRetail()
  local T = C_TradeSkillUI
  if type(T) ~= "table" or type(T.GetAllRecipeIDs) ~= "function" or type(T.GetRecipeInfo) ~= "function"
    or type(T.GetBaseProfessionInfo) ~= "function" then return false end
  -- someone else's profession, a guild list or an NPC crafting order: never record it
  if (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
    or (T.IsNPCCrafting and T.IsNPCCrafting()) then return true end
  if T.IsTradeSkillReady then
    local ok, ready = pcall(T.IsTradeSkillReady)
    if not ok or not ready then return false end
  end
  local okb, base = pcall(T.GetBaseProfessionInfo)
  if not okb or not K.Readable(base) then return false end
  local prof = base.professionName
  if type(prof) ~= "string" or prof == "" or K.Secret(prof) then return false end
  local oki, ids = pcall(T.GetAllRecipeIDs)
  if not oki or type(ids) ~= "table" or #ids == 0 then return false end
  local p = ns.Prof(prof)
  p.rank, p.max = base.skillLevel, base.maxSkillLevel
  if T.GetChildProfessionInfo then
    local okc, child = pcall(T.GetChildProfessionInfo)
    if okc and K.Readable(child) and type(child.professionName) == "string" and child.professionName ~= prof then
      p.child, p.childRank, p.childMax = child.professionName, child.skillLevel, child.maxSkillLevel
    end
  end
  local n = 0
  for _, rid in ipairs(ids) do
    local okr, r = pcall(T.GetRecipeInfo, rid)
    if okr and K.Readable(r) and r.learned and type(r.name) == "string" and not K.Secret(r.name) then
      n = n + 1
      p.spells[r.name] = rid
      if p.recipes[r.name] == nil or p.recipes[r.name] == true then
        local id
        if T.GetRecipeOutputItemData then
          local ok, out = pcall(T.GetRecipeOutputItemData, rid)
          if ok and K.Readable(out) and type(out.itemID) == "number" then id = out.itemID end
        end
        p.recipes[r.name] = id or true
      end
    end
  end
  if n == 0 then return false end
  p.scanned = time()
  return true
end

-- The classic list only holds what is visible: open every collapsed header and drop the
-- "have materials" / skill-up / name filters first, or most recipes are never seen.
-- Returns a restore function that puts the player's own filters back afterwards;
-- scanning must not silently change how their profession window is filtered.
-- Changing filters or headers fires more update events. Reacting to our own would scan,
-- change and scan again for as long as the window is open.
local muteUntil = 0
local function Mute()
  muteUntil = GetTime() + 0.6
end

local function OpenClassicList()
  local touched = false
  local saved = {}
  local function checked(names)
    for _, name in ipairs(names) do
      local f = _G[name]
      if f and f.GetChecked then
        local ok, v = pcall(f.GetChecked, f)
        if ok then return v and true or false end
      end
    end
    return nil
  end
  saved.makeable = checked({ "TradeSkillFrameAvailableFilterCheckButton",
    "TradeSkillAvailableFilterCheckButton" })
  saved.skillups = checked({ "TradeSkillFrameSkillUpFilterCheckButton",
    "TradeSkillSkillUpFilterCheckButton" })
  if GetTradeSkillItemNameFilter then
    local ok, v = pcall(GetTradeSkillItemNameFilter)
    if ok and type(v) == "string" then saved.name = v end
  end
  if saved.makeable ~= false and TradeSkillOnlyShowMakeable then
    touched = true
    pcall(TradeSkillOnlyShowMakeable, false)
  end
  if saved.skillups ~= false and TradeSkillOnlyShowSkillUps then
    touched = true
    pcall(TradeSkillOnlyShowSkillUps, false)
  end
  if saved.name and saved.name ~= "" and SetTradeSkillItemNameFilter then
    touched = true
    pcall(SetTradeSkillItemNameFilter, "")
  end
  saved.collapsed = {}
  if GetTradeSkillInfo then
    for i = 1, GetNumTradeSkills() or 0 do
      local name, kind, _, expanded = GetTradeSkillInfo(i)
      if (kind == "header" or kind == "subheader") and not expanded and name then
        saved.collapsed[name] = true
      end
    end
  end
  if ExpandTradeSkillSubClass then
    for _ = 1, 3 do
      local opened = false
      for i = (GetNumTradeSkills() or 0), 1, -1 do
        local _, kind, _, expanded = GetTradeSkillInfo(i)
        if (kind == "header" or kind == "subheader") and not expanded then
          touched = true
          pcall(ExpandTradeSkillSubClass, i)
          opened = true
        end
      end
      if not opened then break end
    end
  end
  return function()
    if touched then Mute() end
    if saved.makeable ~= nil and TradeSkillOnlyShowMakeable then
      pcall(TradeSkillOnlyShowMakeable, saved.makeable)
    end
    if saved.skillups ~= nil and TradeSkillOnlyShowSkillUps then
      pcall(TradeSkillOnlyShowSkillUps, saved.skillups)
    end
    if saved.name ~= nil and saved.name ~= "" and SetTradeSkillItemNameFilter then
      pcall(SetTradeSkillItemNameFilter, saved.name)
    end
    -- put back the categories the player had collapsed (indices moved while
    -- expanding, so find them again by name)
    if saved.collapsed and CollapseTradeSkillSubClass and GetTradeSkillInfo then
      for i = (GetNumTradeSkills() or 0), 1, -1 do
        local name, kind, _, expanded = GetTradeSkillInfo(i)
        if (kind == "header" or kind == "subheader") and expanded and saved.collapsed[name] then
          pcall(CollapseTradeSkillSubClass, i)
        end
      end
    end
  end
end

-- Drop recorded recipes a complete classic scan no longer sees (the character
-- unlearned and relearned the profession, for example). Conservative on
-- purpose: a subclass filter we cannot read may hide part of the list, so a
-- scan that sees far fewer recipes than recorded prunes nothing.
local function Filtered()
  for _, get in ipairs({ GetTradeSkillSubClassFilter, GetTradeSkillInvSlotFilter }) do
    local ok, all = pcall(get, 0)
    if ok and not all then return true end
  end
  return false
end

local function PruneStale(p, seen, got)
  local existing = 0
  for _ in pairs(p.recipes or {}) do existing = existing + 1 end
  if existing == 0 or got < existing * 0.6 then return end
  for rname in pairs(p.recipes) do
    if not seen[rname] then
      p.recipes[rname] = nil
      if p.spells then p.spells[rname] = nil end
    end
  end
end

local function ScanClassicTrade()
  if not GetTradeSkillLine or not GetNumTradeSkills or not GetTradeSkillInfo then return false end
  if IsTradeSkillLinked and IsTradeSkillLinked() then return false end
  local prof, rank, maxRank = GetTradeSkillLine()
  if type(prof) ~= "string" or prof == "" or prof == "UNKNOWN" then return false end
  local restore = OpenClassicList()
  local n = GetNumTradeSkills() or 0
  if n == 0 then
    restore()
    return false
  end
  local p = ns.Prof(prof)
  p.rank, p.max = rank, maxRank
  local got, seen = 0, {}
  for i = 1, n do
    local name, kind = GetTradeSkillInfo(i)
    if type(name) == "string" and name ~= "" and kind ~= "header" and kind ~= "subheader" then
      local id = K.IDFromLink(GetTradeSkillItemLink and GetTradeSkillItemLink(i))
      p.recipes[name] = id or p.recipes[name] or true
      local link = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
      local sid = type(link) == "string" and tonumber(link:match("enchant:(%d+)"))
      if sid then p.spells[name] = sid end
      seen[name] = true
      got = got + 1
    end
  end
  if got > 0 then
    if not Filtered() then PruneStale(p, seen, got) end
    p.scanned = time()
  end
  restore()
  return got > 0
end

-- Enchanting (and nothing else with a skill) uses the old Craft window on Classic Era.
local function ScanCraft()
  if not GetCraftDisplaySkillLine or not GetNumCrafts then return end
  local prof, rank, maxRank = GetCraftDisplaySkillLine()
  if type(prof) ~= "string" or prof == "" or type(rank) ~= "number" or (maxRank or 0) <= 0 then return end
  local collapsed = {}
  local touched = false
  if ExpandCraftSkillLine and GetCraftInfo then
    for i = (GetNumCrafts() or 0), 1, -1 do
      local name, _, kind, _, expanded = GetCraftInfo(i)
      if kind == "header" and not expanded then
        if name then collapsed[name] = true end
        touched = true
        pcall(ExpandCraftSkillLine, i)
      end
    end
  end
  local n = GetNumCrafts() or 0
  if touched then Mute() end
  if n == 0 then return end
  local p = ns.Prof(prof)
  p.rank, p.max = rank, maxRank
  local got, seen = 0, {}
  for i = 1, n do
    local name, _, kind = GetCraftInfo(i)
    if type(name) == "string" and kind ~= "header" then
      local link = GetCraftItemLink and GetCraftItemLink(i)
      local id = K.IDFromLink(link)
      local sid = type(link) == "string" and tonumber(link:match("enchant:(%d+)"))
      if sid then p.spells[name] = sid end
      p.recipes[name] = id or p.recipes[name] or true
      seen[name] = true
      got = got + 1
    end
  end
  local filter = CraftFrameAvailableFilterCheckButton
  if got > 0 and not (filter and filter.GetChecked and filter:GetChecked()) then PruneStale(p, seen, got) end
  p.scanned = time()
  if CollapseCraftSkillLine and GetCraftInfo then
    for i = (GetNumCrafts() or 0), 1, -1 do
      local name, _, kind, _, expanded = GetCraftInfo(i)
      if kind == "header" and expanded and collapsed[name] then
        pcall(CollapseCraftSkillLine, i)
      end
    end
  end
end

-- Skill levels of the professions, without opening any window. Only Retail drops a profession
-- the character unlearned: there GetProfessions lists every profession the character has.
-- Classic never deletes (collapsed skill headers hide lines, Mining / Smelting differ).
local function UpdateSkills()
  if not cur then return end
  local got, present = false, {}
  if GetProfessions and GetProfessionInfo then
    local idx = { GetProfessions() }
    for i = 1, 6 do
      local ix = idx[i]
      if ix then
        local ok, name, _, rank, maxRank = pcall(GetProfessionInfo, ix)
        if ok and type(name) == "string" and name ~= "" and not K.Secret(name) then
          got = true
          present[name] = true
          local p = ns.Prof(name)
          p.rank, p.max = rank, maxRank
        end
      end
    end
  end
  if got and K.retail then
    for name in pairs(cur.profs) do
      local alias = ALIAS[name]
      if not present[name] and not (alias and present[alias]) then cur.profs[name] = nil end
    end
  end
  if not got and GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() or 0 do
      local name, header, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      if not header and type(name) == "string" then
        local canon, found = ns.CanonProf(name), false
        for pname, p in pairs(cur.profs) do
          if ns.CanonProf(pname) == canon then
            p.rank, p.max, found = rank, maxRank, true
          end
        end
        -- only the professions that have recipes
        if not found and ns.vanilla and ns.vanilla[canon] then
          local p = ns.Prof(name)
          p.rank, p.max = rank, maxRank
        end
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
    -- "Pattern: X" (zhCN/zhTW use a full-width colon)
    local rname = type(iname) == "string" and (iname:match("^[^:]+:%s*(.+)$") or iname:match("^.-：%s*(.+)$"))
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

-- Every word of the search must appear in the recipe name, in any order.
function ns.Search(q)
  q = strtrim(q or ""):lower()
  local res = {}
  if #q < 2 then return res end
  local words = {}
  for w in q:gmatch("%S+") do words[#words + 1] = w end
  for l, e in pairs(ns.index.byName) do
    local hit = true
    for _, w in ipairs(words) do
      if not l:find(w, 1, true) then
        hit = false
        break
      end
    end
    if hit then res[#res + 1] = e end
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
local function Queue(kind, delay)
  if queued[kind] then return end
  queued[kind] = true
  C_Timer.After(delay or 0.5, function()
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

local function SkillsNow()
  UpdateSkills()
  ns.Rebuild()
  if ns.Refresh then ns.Refresh() end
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
    if ns.InitMap then ns.InitMap() end
    if ns.CreateMinimap then ns.CreateMinimap() end
    K.On(self, "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
      "TRADE_SKILL_DATA_SOURCE_CHANGING", "CRAFT_SHOW", "CRAFT_UPDATE", "SKILL_LINES_CHANGED")
    C_Timer.After(3, SkillsNow)
    C_Timer.After(15, SkillsNow)
    K.Print(ns.version .. " loaded - /recipes opens all Vanilla recipes")
  elseif (ev == "CRAFT_UPDATE" or ev == "TRADE_SKILL_UPDATE" or ev == "TRADE_SKILL_LIST_UPDATE")
    and GetTime() < muteUntil then
    return
  elseif ev == "CRAFT_SHOW" or ev == "CRAFT_UPDATE" then
    Queue("craft")
  elseif ev == "SKILL_LINES_CHANGED" then
    SkillsNow()
  elseif ev == "TRADE_SKILL_SHOW" then
    -- the list fills a moment after the window opens: read it now and once more when it settled
    Queue("trade")
    C_Timer.After(1.5, function() Queue("trade", 0.1) end)
  elseif ev ~= "TRADE_SKILL_DATA_SOURCE_CHANGING" then
    Queue("trade")
  end
end)
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")

-- Own slash key only: never rebind a Blizzard SlashCmdList entry. Registered
-- unconditionally so /recipes always answers, even if something else claimed it.
if SlashCmdList then
  SLASH_AURELIARECIPES1 = "/recipes"
  SLASH_AURELIARECIPES2 = "/arecipes"
  SlashCmdList.AURELIARECIPES = function(msg)
    if not db then return end
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" then
      ns.Toggle()
    elseif cmd == "browse" or cmd == "all" then
      ns.Show(1)
      if rest ~= "" and ns.SetBrowseProf then ns.SetBrowseProf(rest) end
    elseif cmd == "find" or cmd == "search" then
      ns.Show(2, rest)
    elseif cmd == "where" then
      ns.Where(rest)
    elseif cmd == "clear" then
      ns.ClearMarks()
    elseif cmd == "shopping" then
      ns.PrintShopping()
    elseif cmd == "forget" then
      local key = ns.FindCharacter(rest)
      if not key then
        K.Print("no other character matches '" .. rest .. "' (use Name-Realm if two share a name)")
      else
        K.Confirm("Forget every profession and recipe of " .. K.Plain(ns.Label(key)) .. "?", function()
          ns.ForgetCharacter(key)
          if ns.Refresh then ns.Refresh() end
        end)
      end
    elseif cmd == "tooltip" then
      db.opt.tooltip = not db.opt.tooltip
      K.Print("recipe info in tooltips: " .. (db.opt.tooltip and "on" or "off"))
      if ns.Refresh then ns.Refresh() end
    elseif cmd == "minimap" then
      -- the button is shared by all Aurelia addons: toggle what is shown now
      if ns.mm then
        db.opt.minimap.hide = ns.mm:IsShown()
      else
        db.opt.minimap.hide = not db.opt.minimap.hide
      end
      if ns.UpdateMinimap then ns.UpdateMinimap() end
      if ns.Refresh then ns.Refresh() end
    else
      K.Print("/recipes  open the window (all Vanilla recipes, learned and missing)")
      K.Print("/recipes browse <profession>  browse one profession")
      K.Print("/recipes find <name>  which characters know a recipe")
      K.Print("/recipes where <name>  mark where a recipe comes from on the map")
      K.Print("/recipes clear  remove all map marks")
      K.Print("/recipes shopping  reagents needed for your Wanted recipes")
      K.Print("/recipes forget <character>  remove a deleted or renamed character")
      K.Print("/recipes tooltip  tooltip lines on/off")
      K.Print("/recipes minimap  minimap button on/off")
      K.Print("Keys: Game menu > Options > Keybindings > AddOns > Aurelia Recipe Tracker.")
      K.Print("Open each profession window once per character to record its recipes.")
    end
  end
end

function AureliaRecipes_OnAddonCompartmentClick()
  if ns.Toggle then ns.Toggle() end
end

-- key bindings (Bindings.xml)
BINDING_HEADER_AURELIARECIPES = "Aurelia Recipe Tracker"
BINDING_NAME_AURELIARECIPES_TOGGLE = "Open / close the recipe window"
BINDING_NAME_AURELIARECIPES_SEARCH = "Search all recipes"
BINDING_NAME_AURELIARECIPES_CLEAR = "Remove all map marks"

function AureliaRecipes_Binding(what)
  if not db then return end
  if what == "toggle" then
    ns.Toggle()
  elseif what == "search" then
    ns.FocusSearch()
  elseif what == "clear" then
    ns.ClearMarks()
  end
end
