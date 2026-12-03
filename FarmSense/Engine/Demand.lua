-- FarmSense: profession-demand research index and route resolver.
--
-- The supplied workbook is a research starter, not a live market feed. Guide
-- quantities are route totals, not confirmed demand. This module only maps a
-- material to locations FarmSense already knows about; it never invents a node,
-- drop source, price or respawn time.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local D = { cache = {}, farmIndex = nil, cacheKey = nil }
ns.Demand = D

local SOURCE_LABEL = {
  gather = "Gathering", mob = "Mob drop", skinning = "Skinning",
  fishing = "Fishing", vendor = "Vendor", disenchant = "Disenchanting",
  cooldown = "Cooldown / craft", none = "No direct route",
}

local ORE_TERMS = {
  ["Copper Ore"] = { "Copper" }, ["Tin Ore"] = { "Tin" }, ["Silver Ore"] = { "Silver" },
  ["Iron Ore"] = { "Iron" }, ["Gold Ore"] = { "Gold" }, ["Mithril Ore"] = { "Mithril" },
  ["Truesilver Ore"] = { "Truesilver" }, ["Thorium Ore"] = { "Thorium" },
  ["Rich Thorium Ore"] = { "Rich Thorium" },
  ["Thorium Bar"] = { "Thorium" }, ["Mithril Bar"] = { "Mithril" }, ["Iron Bar"] = { "Iron" },
  ["Bronze Bar"] = { "Copper", "Tin" }, ["Steel Bar"] = { "Iron" },
  ["Arcane Crystal"] = { "Mithril", "Thorium" },
}

local function norm(s) return U.lower(s or ""):gsub("%s+", " ") end

function D:Init()
  self.data = ns.Data.Demand or { Materials = {}, Rare = {}, Rows = {}, ItemIDs = {}, Sources = {}, Meta = {} }
  self.byName = {}
  self.rareByName = {}
  for _, m in ipairs(self.data.Materials or {}) do self.byName[norm(m.material)] = m end
  for _, r in ipairs(self.data.Rare or {}) do
    self.rareByName[norm(r.material)] = r
    if not self.byName[norm(r.material)] then
      local rk = "none"
      local src = U.lower(r.source or "")
      if (r.profession == "Mining" and (src:find("vein", 1, true) or src:find("deposit", 1, true)))
        or (r.profession == "Herbalism" and (src:find("herb", 1, true) or src:find("node", 1, true))) then
        rk = "gather"
      end
      self.byName[norm(r.material)] = {
        material = r.material, routeKind = rk, maxQty = nil, sumQty = 0,
        skillMin = tonumber((r.gatheringSkill or ""):match("(%d+)")),
        skillText = r.gatheringSkill or "", requirementType = "Rare / cooldown",
        notes = r.demandDriver or "", professions = { r.profession }, sourceTypes = {}, sources = {},
        rows = 1, rare = true, itemID = r.itemID,
      }
    end
  end
  self:Invalidate()
  ns:On("FARMS_UPDATED", function() self:Invalidate() end)
  ns:On("OBSERVED_UPDATED", function() self:Invalidate() end)
  ns:On("GATHERING_UPDATED", function() self:Invalidate() end)
  ns:On("PLAYER_UPDATED", function() self:Invalidate() end)
end

function D:Invalidate()
  self.cache, self.cacheKey = {}, nil
  self.farmIndex = nil
end

function D:PlayerKey()
  local p = ns:GetPlayer()
  local prof = {}
  for _, x in ipairs(p.professions or {}) do prof[#prof + 1] = tostring(x.name) .. ":" .. tostring(x.rank) end
  return ("%s:%s:%s:%s"):format(tostring(p.mapID), tostring(p.faction), tostring(p.level), table.concat(prof, ","))
end

function D:GetRare(name) return self.rareByName[norm(name)] end

function D:GetMaterials(opts)
  opts = opts or {}
  local key = self:PlayerKey()
  if self.cacheKey ~= key then self.cache, self.cacheKey = {}, key end
  local profession = U.lower(opts.profession or "all")
  local source = U.lower(opts.source or "all")
  local search = U.lower(opts.search or "")
  local routeOnly = opts.routeOnly == true
  local out = {}
  local seen = {}
  local function consider(name, base)
    local k = norm(name)
    if seen[k] then return end
    local m = self.byName[k]
    if not m then
      m = base or { material = name, routeKind = "none", maxQty = nil, sumQty = 0, professions = {}, sourceTypes = {}, sources = {} }
      m.material = name
    end
    local rare = self.rareByName[k]
    local resolve = self:Resolve(m.material)
    if profession ~= "all" then
      local found = false
      for _, p in ipairs(m.professions or {}) do if U.lower(p) == profession then found = true; break end end
      if rare and U.lower(rare.profession or "") == profession then found = true end
      if not found then return end
    end
    if source ~= "all" then
      local kind = m.routeKind or (resolve and resolve.kind) or "none"
      local ok = false
      if source == "gather" then ok = kind == "gather"
      elseif source == "mob" then ok = kind == "mob"
      elseif source == "skinning" then ok = kind == "skinning"
      elseif source == "fishing" then ok = kind == "fishing"
      elseif source == "rare" then ok = rare ~= nil
      elseif source == "cooldown" then ok = rare and (rare.category or ""):lower():find("cooldown", 1, true) ~= nil
      elseif source == "vendor" then
        local srcText = U.lower(table.concat(m.sources or {}, " "))
        ok = kind == "none" and srcText:find("vendor", 1, true) ~= nil
      elseif source == "none" then ok = kind == "none" end
      if not ok then return end
    end
    if search ~= "" then
      local hay = U.lower(table.concat({
        m.material or "", table.concat(m.professions or {}, " "), table.concat(m.sources or {}, " "),
        m.notes or "", rare and (rare.demandDriver or "") or "",
      }, " "))
      if not hay:find(search, 1, true) then return end
    end
    if routeOnly and not (resolve and resolve.available) then return end
    seen[k] = true
    out[#out + 1] = {
      material = m.material, itemID = m.itemID or (rare and rare.itemID),
      maxQty = m.maxQty, sumQty = m.sumQty or 0, skillMin = m.skillMin, skillText = m.skillText,
      professions = m.professions or {}, sources = m.sources or {}, sourceTypes = m.sourceTypes or {},
      notes = m.notes or "", requirementType = m.requirementType or "", rows = m.rows or 1,
      routeKind = resolve and resolve.kind or m.routeKind or "none",
      rare = rare, resolve = resolve,
    }
  end
  for _, m in ipairs(self.data.Materials or {}) do consider(m.material, m) end
  for _, r in ipairs(self.data.Rare or {}) do consider(r.material) end
  table.sort(out, function(a, b)
    local aq, bq = a.maxQty or 0, b.maxQty or 0
    if aq ~= bq then return aq > bq end
    if (a.rare ~= nil) ~= (b.rare ~= nil) then return a.rare == nil end
    return (a.material or "") < (b.material or "")
  end)
  return out, { total = #out, profession = profession, source = source, search = search, routeOnly = routeOnly }
end

function D:BuildFarmIndex()
  if self.farmIndex then return self.farmIndex end
  local idx = {}
  for _, farm in ipairs(ns.Farms:All()) do
    if farm.hub then
      local function add(d)
        if not d or not d.name then return end
        local k = norm(d.name)
        idx[k] = idx[k] or {}
        idx[k][#idx[k] + 1] = { farm = farm, drop = d }
      end
      for _, d in ipairs(farm.drops or {}) do if not d.quest then add(d) end end
      for _, d in ipairs(farm.questDrops or {}) do add(d) end
    end
  end
  self.farmIndex = idx
  return idx
end

function D:MatchNodeTerms(areaName, terms)
  local a = norm(areaName)
  for _, t in ipairs(terms or {}) do
    t = norm(t)
    if t ~= "" and (a == t or a:find(t, 1, true)) then return true end
  end
  return false
end

function D:GetNodeTerms(name)
  local k = norm(name)
  local terms = ORE_TERMS[name] or ORE_TERMS[k]
  if terms then return terms end
  return { name }
end

function D:Resolve(name, force)
  local k = norm(name)
  local m = self.byName[k]
  if not m then return { kind = "none", available = false, reason = "Material is not in the bundled research data." } end
  local cached = self.cache[k]
  if cached and not force then return cached end
  local kind = m.routeKind or "none"
  local result = { material = m.material, kind = kind, available = false, areas = {}, farms = {}, groups = {} }
  if kind == "gather" then
    local terms = self:GetNodeTerms(m.material)
    for _, area in ipairs(ns.Data.Gather or {}) do
      if area.kind == "ore" or area.kind == "herb" then
        if self:MatchNodeTerms(area.name, terms) then
          local info = ns.Mapping:PointInfo({ map = area.map, x = area.hub.x, y = area.hub.y })
          local skillOk = true
          if m.skillMin then
            skillOk = false
            for _, p in ipairs(ns:GetPlayer().professions or {}) do
              if U.lower(p.name or ""):find(U.lower(m.professions and m.professions[1] or ""), 1, true)
                or (area.kind == "ore" and U.lower(p.name or ""):find("mining", 1, true))
                or (area.kind == "herb" and U.lower(p.name or ""):find("herbalism", 1, true)) then
                if (p.rank or 0) >= m.skillMin then skillOk = true end
              end
            end
          end
          result.areas[#result.areas + 1] = {
            area = area, map = area.map, zone = area.zone, name = area.name,
            spawnCount = area.spawnCount, skillOk = skillOk,
            distance = info and info.distance, sameMap = info and info.sameMap,
          }
        end
      end
    end
    table.sort(result.areas, function(a, b)
      if a.sameMap ~= b.sameMap then return a.sameMap end
      if a.skillOk ~= b.skillOk then return a.skillOk end
      if a.distance and b.distance then return a.distance < b.distance end
      return (a.spawnCount or 0) > (b.spawnCount or 0)
    end)
    result.available = #result.areas > 0
    if not result.available then result.reason = "No matching gathering-node locations in the bundled data." end
  elseif kind == "mob" or kind == "skinning" then
    local idx = self:BuildFarmIndex()
    local list = idx[k]
    if not list then
      for key, entries in pairs(idx) do
        if key:find(k, 1, true) or k:find(key, 1, true) then list = entries; break end
      end
    end
    local seen = {}
    for _, e in ipairs(list or {}) do
      if not seen[e.farm.id] then
        seen[e.farm.id] = true
        local info = e.farm.hub and ns.Mapping:PointInfo({ map = e.farm.map, x = e.farm.hub.x, y = e.farm.hub.y })
        local p = ns:GetPlayer()
        local fit, levelOk = 0.55, nil
        if e.farm.levelMin and e.farm.levelMax then
          if p.level >= e.farm.levelMin - 3 and p.level <= e.farm.levelMax + 4 then
            fit, levelOk = 1, true
          elseif p.level < e.farm.levelMin then
            fit, levelOk = math.max(0.05, 1 - (e.farm.levelMin - p.level) / 20), false
          else
            fit, levelOk = math.max(0.05, 1 - (p.level - e.farm.levelMax) / 20), false
          end
        end
        result.farms[#result.farms + 1] = { farm = e.farm, map = e.farm.map, zone = e.farm.zone,
          levelMin = e.farm.levelMin, levelMax = e.farm.levelMax, levelFit = fit, levelOk = levelOk,
          distance = info and info.distance, sameMap = info and info.sameMap,
          drop = e.drop, chance = e.drop.chance or e.drop.observedChance }
      end
    end
    table.sort(result.farms, function(a, b)
      if a.sameMap ~= b.sameMap then return a.sameMap end
      local af, bf = a.levelFit or 0, b.levelFit or 0
      if af ~= bf then return af > bf end
      local ac, bc = a.chance or 0, b.chance or 0
      if ac ~= bc then return ac > bc end
      if a.distance and b.distance then return a.distance < b.distance end
      return (a.levelMin or 0) < (b.levelMin or 0)
    end)
    result.available = #result.farms > 0
    if not result.available then
      result.reason = kind == "skinning"
        and "No bundled skinning source matched this material; record skinning observations first."
        or "No bundled farm drop reference matched this material."
    end
  elseif kind == "fishing" then
    local groups = ns.Gathering:GetGroups("fish")
    for _, g in ipairs(groups) do
      result.groups[#result.groups + 1] = g
    end
    result.available = #result.groups > 0
    if not result.available then result.reason = "No observed fishing spots yet; fish to record locations." end
  else
    local rare = self.rareByName[k]
    if rare then
      result.reason = ("%s. No direct gathering route is available from this data."):format(rare.cooldown or rare.category or "Craft/cooldown material")
    else
      result.reason = "This material has no direct gathering source in the bundled data."
    end
  end
  self.cache[k] = result
  return result
end

function D:GetPrice(name)
  local m = self.byName[norm(name)]
  local id = (m and m.itemID) or (self.data.ItemIDs or {})[name] or (self.data.ItemIDs or {})[norm(name)]
  if not id then return nil end
  local facts = ns.Valuation:GetItemFacts(id)
  if not facts then return nil end
  return {
    id = id, name = facts.name, vendor = facts.vendor, market = facts.market,
    netMarket = facts.netMarket, best = facts.best, source = facts.bestSource,
    ageDays = facts.marketAgeDays, freshness = facts.marketFreshness,
  }
end

function D:GetLocations(name)
  local res = self:Resolve(name)
  if not res.available then return {} end
  local groups = {}
  local function ensure(map, zone, kind)
    map = tonumber(map)
    if not map then return nil end
    local k = tostring(map)
    local g = groups[k]
    if not g then g = { map = map, zone = zone or C.GetMapName(map), kind = kind, count = 0, farms = {}, areas = {}, groups = {} }; groups[k] = g end
    if zone then g.zone = zone end
    return g
  end
  for _, f in ipairs(res.farms or {}) do
    local g = ensure(f.map, f.zone, res.kind)
    if g then g.count = g.count + 1; g.farms[#g.farms + 1] = f end
  end
  for _, a in ipairs(res.areas or {}) do
    local g = ensure(a.map, a.zone, "gather")
    if g then g.count = g.count + 1; g.areas[#g.areas + 1] = a end
  end
  for _, fg in ipairs(res.groups or {}) do
    local g = ensure(fg.map, fg.zone, "fishing")
    if g then g.groups[#g.groups + 1] = fg; g.count = g.count + #(fg.nodes or {}) end
  end
  local p = ns:GetPlayer()
  local out = {}
  for _, g in pairs(groups) do
    g.sameMap = g.map == p.mapID
    g.label = ("%s — %s%s"):format(g.zone or ("Map " .. tostring(g.map)), tostring(g.count), g.kind == "mob" and " farm source(s)" or g.kind == "skinning" and " skin source(s)" or g.kind == "gather" and " node area(s)" or " fishing point(s)")
    out[#out + 1] = g
  end
  table.sort(out, function(a, b)
    if a.sameMap ~= b.sameMap then return a.sameMap end
    if (a.count or 0) ~= (b.count or 0) then return (a.count or 0) > (b.count or 0) end
    return (a.zone or "") < (b.zone or "")
  end)
  return out
end

function D:GetLeaderboard(metric, opts)
  local rows = self:GetMaterials(opts)
  for _, row in ipairs(rows) do
    local price = self:GetPrice(row.material)
    row.price = price
    row.unitValue = price and (price.netMarket or price.market or price.vendor) or 0
    row.farmValue = row.unitValue * (row.maxQty or 1)
    row.valueSource = price and price.source or "none"
  end
  table.sort(rows, function(a, b)
    if metric == "unit" then
      if (a.unitValue or 0) ~= (b.unitValue or 0) then return (a.unitValue or 0) > (b.unitValue or 0) end
    elseif metric == "value" then
      if (a.farmValue or 0) ~= (b.farmValue or 0) then return (a.farmValue or 0) > (b.farmValue or 0) end
    else
      if (a.maxQty or 0) ~= (b.maxQty or 0) then return (a.maxQty or 0) > (b.maxQty or 0) end
      if (a.farmValue or 0) ~= (b.farmValue or 0) then return (a.farmValue or 0) > (b.farmValue or 0) end
    end
    return (a.material or "") < (b.material or "")
  end)
  return rows, { metric = metric or "demand" }
end

local function saveDemandFarm(name, map, kind, points, zone)
  if not (map and points and #points > 0) then return nil end
  local hub = points[1]
  local id = "demand:" .. tostring(map) .. ":" .. tostring(U.hash(tostring(name) .. ":" .. tostring(map)))
  local farm = {
    id = id, name = ("Demand: %s — %s"):format(zone or C.GetMapName(map), name), zone = zone or C.GetMapName(map), map = map,
    side = "any", faction = "Any", hub = { x = hub.x, y = hub.y }, route = points, spots = {},
    spawnCount = #points, density = 3, confidence = "REFERENCE", derived = "demand",
    generated = true, kind = kind, source = { demand = "Profession-demand research" },
    notes = "Created from the Demand tab. Positions come from known FarmSense data.", npcs = {}, nodes = {}, drops = {}, questDrops = {},
  }
  ns.Farms:SaveFarm(farm)
  return farm
end

function D:CreateRouteAt(name, map)
  local res = self:Resolve(name, true)
  if not res.available then return false, res.reason or "No route available." end
  local points, kind, zone, farm
  if res.kind == "gather" then
    local a
    for _, x in ipairs(res.areas) do if not map or x.map == map then a = x; break end end
    a = a or res.areas[1]
    if not a then return false, "No gathering area." end
    local area = a.area
    points = {}
    local src = (area.route and #area.route > 0) and area.route or area.spots or {}
    for _, p in ipairs(src) do if p.x and p.y then points[#points + 1] = { map = area.map, x = p.x, y = p.y, title = area.name } end end
    if #points == 0 and area.hub then points[1] = { map = area.map, x = area.hub.x, y = area.hub.y, title = area.name } end
    kind, zone = "gather", area.zone
  elseif res.kind == "mob" or res.kind == "skinning" then
    local f
    for _, x in ipairs(res.farms) do if not map or x.map == map then f = x; break end end
    f = f or res.farms[1]
    if not f then return false, "No farm." end
    ns.Farms:SaveFarm(f.farm)
    farm = f.farm
    local loop = ns.Farms:BuildFarmRoute(f.farm)
    if not loop or #loop.points == 0 then return false, "This farm has no route points." end
    points, kind, zone = loop.points, res.kind, f.zone
  elseif res.kind == "fishing" then
    local g
    for _, x in ipairs(res.groups) do if not map or x.map == map then g = x; break end end
    g = g or res.groups[1]
    if not g then return false, "No fishing group." end
    points = {}
    for _, n in ipairs(g.nodes or {}) do if n.map and n.x and n.y then points[#points + 1] = { map = n.map, x = n.x, y = n.y, title = n.name or name } end end
    kind, zone = "fishing", g.zone
  end
  if not (points and #points >= 1) then return false, "No route points for this location." end
  if not farm then farm = saveDemandFarm(name, points[1].map or map, kind, points, zone) end
  local route = ns.Farms:SaveRoute({
    id = "demandroute:" .. tostring(U.hash(tostring(name) .. ":" .. tostring(map or 0))),
    name = name .. " — " .. tostring(zone or "demand"), map = points[1].map or map, points = points, loop = true,
    farmID = farm and farm.id or nil, generated = true,
  })
  return true, { farm = farm, route = route, kind = kind, map = points[1].map or map, points = #points }
end

function D:CreateRoute(name)
  local ok, res = self:CreateRouteAt(name, nil)
  if not ok then return false, res end
  return res.route, res
end

function D:StartRouteAt(name, map)
  local ok, res = self:CreateRouteAt(name, map)
  if not ok then return false, res end
  local navOK, err = ns.Navigation:StartRoute(res.route)
  if not navOK then return false, err end
  ns.UI.selectedFarmID = res.farm and res.farm.id or ns.UI.selectedFarmID
  return true, res
end

function D:StartRoute(name)
  local res = self:Resolve(name, true)
  if not res.available then return false, res.reason or "No route available." end
  if res.kind == "gather" then
    local a = res.areas[1]
    if not a then return false, "No gathering area." end
    local area = a.area
    local points = {}
    local src = (area.route and #area.route > 0) and area.route or area.spots or {}
    for _, p in ipairs(src) do
      if p.x and p.y then points[#points + 1] = { map = area.map, x = p.x, y = p.y, title = area.name } end
    end
    if #points == 0 and area.hub then points[1] = { map = area.map, x = area.hub.x, y = area.hub.y, title = area.name } end
    if #points == 0 then return false, "This gathering area has no route points." end
    local ok, err = ns.Navigation:StartRoute({ name = name .. " — " .. (area.zone or "route"), map = area.map, points = points, loop = true })
    if not ok then return false, err end
    return true, { kind = "gather", area = area, map = area.map }
  elseif res.kind == "mob" or res.kind == "skinning" then
    local f = res.farms[1]
    if not f then return false, "No farm." end
    local ok, err = ns.Navigation:StartFarm(f.farm)
    if not ok then return false, err end
    ns.UI.selectedFarmID = f.farm.id
    return true, { kind = "farm", farm = f.farm, map = f.farm.map }
  elseif res.kind == "fishing" then
    local g = res.groups[1]
    if not g then return false, "No fishing group." end
    local nodes = {}
    for _, n in ipairs(g.nodes or {}) do
      if n.map and n.x and n.y then nodes[#nodes + 1] = { map = n.map, x = n.x, y = n.y, name = n.name or name } end
    end
    if #nodes == 0 then return false, "No fishing route points." end
    local ok, err = ns.Navigation:StartNodes(nodes, name .. " fishing")
    if not ok then return false, err end
    return true, { kind = "fishing", group = g, map = nodes[1].map }
  end
  return false, res.reason or "No route available."
end

function D:GetStats()
  local gather, mob, fish, skin, none, rare = 0, 0, 0, 0, 0, 0
  for _, m in ipairs(self.data.Materials or {}) do
    local k = m.routeKind
    if k == "gather" then gather = gather + 1
    elseif k == "mob" then mob = mob + 1
    elseif k == "fishing" then fish = fish + 1
    elseif k == "skinning" then skin = skin + 1
    else none = none + 1 end
  end
  rare = #(self.data.Rare or {})
  return { materials = #(self.data.Materials or {}), rows = #(self.data.Rows or {}), gather = gather,
    mob = mob, fishing = fish, skinning = skin, none = none, rare = rare,
    sources = #(self.data.Sources or {}) }
end

function D:GetSourceLabel(kind) return SOURCE_LABEL[kind] or kind end
