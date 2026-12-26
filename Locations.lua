-- Recipe Tracker: where a recipe comes from, as people and places that can be marked on the map.
-- Data_Vanilla.lua says what kind of sources a recipe has, Data_World.lua adds the exact
-- quest givers, turn-ins, prerequisite quests, every trainer and every vendor.
local ADDON, ns = ...
local K = ns.K

-- zone name -> UiMapID. Classic clients (Era, Anniversary, progression, Forever) / Retail.
local ZONES = {
  ["Durotar"] = { 1411, 1 }, ["Mulgore"] = { 1412, 7 }, ["The Barrens"] = { 1413, 10 },
  ["Alterac Mountains"] = { 1416 }, ["Arathi Highlands"] = { 1417, 14 }, ["Badlands"] = { 1418, 15 },
  ["Blasted Lands"] = { 1419, 17 }, ["Tirisfal Glades"] = { 1420, 18 }, ["Silverpine Forest"] = { 1421, 21 },
  ["Western Plaguelands"] = { 1422, 22 }, ["Eastern Plaguelands"] = { 1423, 23 },
  ["Hillsbrad Foothills"] = { 1424, 25 }, ["The Hinterlands"] = { 1425, 26 }, ["Dun Morogh"] = { 1426, 27 },
  ["Searing Gorge"] = { 1427, 32 }, ["Burning Steppes"] = { 1428, 36 }, ["Elwynn Forest"] = { 1429, 37 },
  ["Deadwind Pass"] = { 1430, 42 }, ["Duskwood"] = { 1431, 47 }, ["Loch Modan"] = { 1432, 48 },
  ["Redridge Mountains"] = { 1433, 49 }, ["Stranglethorn Vale"] = { 1434, 50 },
  ["Swamp of Sorrows"] = { 1435, 51 }, ["Westfall"] = { 1436, 52 }, ["Wetlands"] = { 1437, 56 },
  ["Teldrassil"] = { 1438, 57 }, ["Darkshore"] = { 1439, 62 }, ["Ashenvale"] = { 1440, 63 },
  ["Thousand Needles"] = { 1441, 64 }, ["Stonetalon Mountains"] = { 1442, 65 }, ["Desolace"] = { 1443, 66 },
  ["Feralas"] = { 1444, 69 }, ["Dustwallow Marsh"] = { 1445, 70 }, ["Tanaris"] = { 1446, 71 },
  ["Azshara"] = { 1447, 76 }, ["Felwood"] = { 1448, 77 }, ["Un'Goro Crater"] = { 1449, 78 },
  ["Moonglade"] = { 1450, 80 }, ["Silithus"] = { 1451, 81 }, ["Winterspring"] = { 1452, 83 },
  ["Stormwind City"] = { 1453, 84 }, ["Orgrimmar"] = { 1454, 85 }, ["Ironforge"] = { 1455, 87 },
  ["Thunder Bluff"] = { 1456, 88 }, ["Darnassus"] = { 1457, 89 }, ["Undercity"] = { 1458, 90 },
}
ns.ZONES = ZONES

-- Only the live game (interface 100000+) has the new map ids. WoW Forever (16001) and every
-- Classic flavour use the classic ones, whatever project id they report.
local function ModernMaps()
  local build = GetBuildInfo and select(4, GetBuildInfo())
  return (tonumber(build) or 0) >= 100000
end

function ns.MapID(zone)
  local z = zone and ZONES[zone]
  if not z then return nil end
  local id = z[ModernMaps() and 2 or 1]
  if id and C_Map and C_Map.GetMapInfo and not C_Map.GetMapInfo(id) then return nil end
  return id
end

-- The zone name in the client's language.
function ns.ZoneName(zone)
  local id = ns.MapID(zone)
  local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
  return (info and info.name) or zone
end

local function PlayerWorld()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos) then
    return nil
  end
  local map = C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  return C_Map.GetWorldPosFromMapPos(map, pos)
end

-- Yards from the player, or nil when unknown (instance, other continent).
function ns.Distance(place, continent, me)
  if not (continent and me and place.mapID and place.x and CreateVector2D) then return nil end
  local c, p = C_Map.GetWorldPosFromMapPos(place.mapID, CreateVector2D(place.x / 100, place.y / 100))
  if c ~= continent or not p then return nil end
  local x1, y1 = me:GetXY()
  local x2, y2 = p:GetXY()
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

local function Place(name, zone, x, y, faction, role, note)
  return {
    name = name, zone = zone, x = x, y = y, faction = faction, role = role, note = note,
    mapID = (x and y) and ns.MapID(zone) or nil,
  }
end

local function NpcPlace(id, role, note)
  if type(id) == "string" then
    return Place(id, nil, nil, nil, nil, role, "starts from this item")
  end
  local n = ns.world_npcs and ns.world_npcs[id]
  if not n then return nil end
  local p = Place(n.n, n.z, n.x, n.y, n.f, role, note)
  p.title, p.object = n.s, id < 0
  return p
end

function ns.MyFaction()
  if not UnitFactionGroup then return nil end
  local f = UnitFactionGroup("player")
  if f == "Alliance" or f == "Horde" then return f end
end

local function Visible(faction, mine, both)
  return both or not mine or not faction or faction == mine
end

local function Coords(p)
  if p.x and p.y then return format("%.1f, %.1f", p.x, p.y) end
end

-- "Name - Zone (53.5, 13.4)"
function ns.PlaceText(p)
  local out = p.name or "?"
  if p.zone then
    out = out .. " - " .. ns.ZoneName(p.zone)
    local c = Coords(p)
    if c then out = out .. " (" .. c .. ")" end
  end
  return out
end

-- quest name / giver from the two spellings used in Data_Vanilla
local function ParseQuest(s)
  local name, quest = s.n, nil
  if type(name) == "string" then
    local giver, q = name:match("^(.-) — quest: (.+)$")
    if q then
      name, quest = giver, q
    else
      q = name:match("^quest: (.+)$")
      if q then name, quest = nil, q end
    end
  end
  local extra = s.e
  if not quest and type(extra) == "string" then
    quest = extra:match("^[Qq]uest: (.+)$")
    if quest then extra = nil end
  end
  return name, quest, extra
end
ns.ParseQuest = ParseQuest

local LABEL = {
  trainer = "Trainer", vendor = "Vendor", drop = "Drop", rare_drop = "Rare drop",
  world_drop = "World drop", quest = "Quest", reputation = "Reputation", other = "Other",
}
ns.SOURCE_LABEL = LABEL

-- Does the recipe have a source of this kind?
function ns.HasSource(r, kind)
  if kind == "drop" then
    return ns.HasSource(r, "rare_drop") or ns.HasSource(r, "world_drop") or ns.HasSource(r, "drop_only")
  end
  local want = (kind == "drop_only") and "drop" or kind
  for _, s in ipairs(r.sources or {}) do
    if s.t == want then return true end
  end
  local w = ns.world_recipes and ns.world_recipes[r.spell]
  if w then
    if kind == "quest" and w.q then return true end
    if kind == "trainer" and w.t then return true end
    if kind == "vendor" and w.v then return true end
  end
  return false
end

local searchCache = {}
-- Lowercase text a search looks through: recipe, zones, people and quests.
function ns.SearchText(r)
  local t = searchCache[r.spell]
  if t then return t end
  local parts = { r.name }
  for _, s in ipairs(r.sources or {}) do
    parts[#parts + 1] = s.n
    parts[#parts + 1] = s.z
    parts[#parts + 1] = s.e
  end
  local w = ns.world_recipes and ns.world_recipes[r.spell]
  if w then
    for _, qid in ipairs(w.q or {}) do
      local q = ns.world_quests[qid]
      parts[#parts + 1] = q.t
      for _, list in ipairs({ q.from, q.to }) do
        for _, id in ipairs(list) do
          local p = NpcPlace(id)
          if p then
            parts[#parts + 1] = p.name
            parts[#parts + 1] = p.zone
          end
        end
      end
    end
    for _, idx in ipairs({ w.t, w.v }) do
      for _, id in ipairs(ns.world_lists[idx] or {}) do
        local n = ns.world_npcs[id]
        if n then
          parts[#parts + 1] = n.n
          parts[#parts + 1] = n.z
        end
      end
    end
  end
  local out = {}
  for _, p in pairs(parts) do out[#out + 1] = p end
  t = table.concat(out, "\n"):lower()
  searchCache[r.spell] = t
  return t
end

local SHORT = 4

-- Everything about where a recipe comes from, ready to print:
-- entries { kind = "head"|"place"|"note"|"more", text, place, key, indent }
-- opt: both = show the other faction too, expanded = { key = true }
function ns.Sources(r, opt)
  opt = opt or {}
  local mine, both, expanded = ns.MyFaction(), opt.both, opt.expanded or {}
  local out = {}
  local w = ns.world_recipes and ns.world_recipes[r.spell]
  local continent, me = PlayerWorld()

  local function head(text) out[#out + 1] = { kind = "head", text = text } end
  local function note(text, indent) out[#out + 1] = { kind = "note", text = text, indent = indent or 1 } end
  local function place(p, indent)
    p.distance = ns.Distance(p, continent, me)
    out[#out + 1] = { kind = "place", place = p, indent = indent or 1 }
  end
  -- a list of people, nearest first, cut short until the player asks for all of them
  local function group(key, title, places)
    local shown = {}
    for _, p in ipairs(places) do
      if Visible(p.faction, mine, both) then
        p.distance = ns.Distance(p, continent, me)
        shown[#shown + 1] = p
      end
    end
    table.sort(shown, function(a, b)
      if (a.distance == nil) ~= (b.distance == nil) then return a.distance ~= nil end
      if a.distance and a.distance ~= b.distance then return a.distance < b.distance end
      if (a.x == nil) ~= (b.x == nil) then return a.x ~= nil end
      if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
      return (a.name or "") < (b.name or "")
    end)
    head(title .. " (" .. #shown .. ")")
    if #shown == 0 then
      note("only for the other faction")
      return
    end
    local limit = expanded[key] and #shown or math.min(SHORT, #shown)
    for i = 1, limit do place(shown[i]) end
    if #shown > SHORT then
      out[#out + 1] = { kind = "more", key = key, indent = 1,
        text = expanded[key] and "show fewer" or ("show all " .. #shown) }
    end
  end

  -- notes Data_Vanilla has about a named seller (limited supply, standing)
  local sellerNote, repNames = {}, {}
  for _, s in ipairs(r.sources or {}) do
    if s.n and s.t == "vendor" then sellerNote[s.n] = s.e end
    if s.n and s.t == "reputation" then repNames[s.n] = true end
  end

  if w and w.q then
    local questNotes = {}
    for _, s in ipairs(r.sources or {}) do
      if s.t == "quest" then
        local _, q, extra = ParseQuest(s)
        if q and extra and not extra:find("^%+") then questNotes[q] = extra end
      end
    end
    for _, qid in ipairs(w.q) do
      local q = ns.world_quests[qid]
      if Visible(q.f, mine, both) then
        local lv = {}
        if q.lvl then lv[#lv + 1] = "level " .. q.lvl end
        if q.min and q.min > 1 then lv[#lv + 1] = "needs " .. q.min end
        if q.f then lv[#lv + 1] = q.f end
        head("Quest: " .. q.t .. (#lv > 0 and ("  |cff999999(" .. table.concat(lv, ", ") .. ")|r") or ""))
        if questNotes[q.t] then note(questNotes[q.t]) end
        for _, id in ipairs(q.from) do
          local p = NpcPlace(id, "Start", q.t)
          if p then place(p) end
        end
        for _, id in ipairs(q.to) do
          local p = NpcPlace(id, "Turn in", q.t)
          if p then place(p) end
        end
        local chain = ns.world_chains and ns.world_chains[qid]
        if chain then
          note("Do these quests first:")
          for i, cid in ipairs(chain) do
            local c = ns.world_quests[cid]
            note(i .. ". " .. c.t, 2)
            local p = c.from[1] and NpcPlace(c.from[1], "Start", c.t)
            if p then place(p, 3) end
          end
        end
      end
    end
    local any = false
    for _, e in ipairs(out) do
      if e.kind == "head" then any = true end
    end
    if not any then
      head("Quest")
      note("only for the other faction")
    end
  end

  if w and w.t then
    local list = {}
    for _, id in ipairs(ns.world_lists[w.t]) do
      local p = NpcPlace(id, "Trainer")
      if p then list[#list + 1] = p end
    end
    group("trainer", "Trainers", list)
  end

  if w and w.v then
    local list = {}
    for _, id in ipairs(ns.world_lists[w.v]) do
      local p = NpcPlace(id, "Vendor")
      if p and not repNames[p.name] then
        p.note = sellerNote[p.name]
        list[#list + 1] = p
      end
    end
    if #list > 0 then group("vendor", "Vendors", list) end
  end

  -- the rest of the recipe data: drops, chests, reputation, and anything the world data lacks
  local rest, order = {}, {}
  for _, s in ipairs(r.sources or {}) do
    local covered = w and ((s.t == "quest" and w.q) or (s.t == "trainer" and w.t) or (s.t == "vendor" and w.v))
    if not covered then
      if not rest[s.t] then
        rest[s.t] = {}
        order[#order + 1] = s.t
      end
      table.insert(rest[s.t], s)
    end
  end
  for _, kind in ipairs(order) do
    head(LABEL[kind] or "Other")
    for _, s in ipairs(rest[kind]) do
      local name, quest, extra = s.n, nil, s.e
      if s.t == "quest" then name, quest, extra = ParseQuest(s) end
      if quest then note("Quest: " .. quest) end
      if name or s.z then
        if Visible(s.f, mine, both) then
          place(Place(name or ns.ZoneName(s.z), s.z, s.x, s.y, s.f, LABEL[s.t], extra))
        end
      elseif extra then
        note(extra)
      elseif s.t == "trainer" then
        note("any profession trainer")
      elseif s.t == "world_drop" then
        note("can drop from many creatures")
      end
    end
  end
  return out
end

-- Every markable place of a recipe (ignores the "show fewer" cut).
function ns.Markable(r, both)
  local entries = ns.Sources(r, { both = both, expanded = { trainer = true, vendor = true } })
  local out = {}
  for _, e in ipairs(entries) do
    -- prerequisite quest givers (indent 3) are only marked when clicked
    if e.kind == "place" and e.place.mapID and e.indent < 3 then out[#out + 1] = e.place end
  end
  return out
end

-- The one place to go: the quest start, else the nearest trainer / vendor, else any.
function ns.BestPlace(r, both)
  local all = ns.Markable(r, both)
  local best
  for _, p in ipairs(all) do
    if p.role == "Start" then return p end
    if p.distance and (not best or not best.distance or p.distance < best.distance) then best = p end
    best = best or p
  end
  return best
end
