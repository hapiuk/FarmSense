-- FarmSense: Discover recommendations.
--
-- Ranking uses only FarmSense observations and bundled, attributed reference
-- data. XP/gold figures are explicitly labelled: observed when sessions exist,
-- otherwise a documented estimate. Gathering areas show node locations, not
-- invented yields.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local D = { cache = nil, cacheKey = nil, modelCache = {} }
ns.Discovery = D

function D:Init()
  self:Invalidate()
  if ns then ns:On("AUTOROUTES_UPDATED", function() self:Invalidate() end) end
end
function D:Invalidate()
  self.cache, self.cacheKey = nil, nil
  self.modelCache = {}
  ns:Emit("DISCOVERY_UPDATED")
end

local function playerKey()
  local p = ns:GetPlayer()
  return ("%d:%s:%s:%s:%s"):format(p.level or 1, p.faction or "", ns.db.settings.profile or "",
    tostring(ns.Observed and ns.Observed:Revision() or 0), tostring(ns.Gathering and ns.Gathering:Revision() or 0))
end

local function levelRange(farm)
  local lo, hi = farm.levelMin, farm.levelMax
  if not lo or not hi then
    local rel = ns.Farms:GetRelatedReferenceFarm(farm)
    if rel then lo, hi = rel.levelMin, rel.levelMax end
  end
  return lo, hi
end

local function zoneLevelRange(farm)
  local z = ns.Data.Zones and ns.Data.Zones[farm.map]
  return z and z.minLevel, z and z.maxLevel
end

local function tagsFor(farm)
  local tags = {}
  for _, n in ipairs(farm.nodes or {}) do
    if n.kind == "ore" or n.kind == "herb" then tags[n.kind] = true end
  end
  for _, d in ipairs(farm.drops or {}) do
    local name = U.lower(d.name or C.GetItemName(d.id))
    local info = C.GetItemInfo(d.id)
    if info and info.classID == 7 then
      if info.subclassID == 7 then tags.ore = true
      elseif info.subclassID == 9 then tags.herb = true
      elseif info.subclassID == 6 then tags.leather = true
      elseif info.subclassID == 5 then tags.cloth = true
      elseif info.subclassID == 8 then tags.fish = true end
    end
    if name:find("cloth", 1, true) or name:find("linen", 1, true) or name:find("wool", 1, true)
      or name:find("silk", 1, true) or name:find("mageweave", 1, true) or name:find("runecloth", 1, true) then tags.cloth = true end
    if name:find("leather", 1, true) or name:find("hide", 1, true) or name:find("scale", 1, true) then tags.leather = true end
    if name:find("ore", 1, true) or name:find("vein", 1, true) or name:find("deposit", 1, true) then tags.ore = true end
    if name:find("herb", 1, true) or name:find("leaf", 1, true) or name:find("bloom", 1, true)
      or name:find("root", 1, true) or name:find("weed", 1, true) or name:find("lotus", 1, true) then tags.herb = true end
    tags.other = true
  end
  if farm.kind == "ore" or farm.kind == "herb" then tags[farm.kind] = true end
  return tags
end

local function hasTag(tags, tag)
  if tag == "all" then return true end
  return tags[tag] == true
end

local function itemValue(itemID)
  local f = ns.Valuation:GetItemFacts(itemID)
  if not f then return nil, nil end
  return f.vendor, f.netMarket
end

function D:GoldModel(farm)
  local id = farm.id or "?"
  local cached = self.modelCache[id]
  if cached and (U.now() - cached.at) < 60 then return cached end
  local vendor, market, knownVendor, knownMarket = 0, 0, 0, 0
  local drops = ns.Farms:GetFarmDrops(farm)
  local missing = {}
  for _, d in ipairs(drops) do
    if not d.quest then
      local chance = d.observedChance or d.chance
      if chance and chance > 0 then
        local v, m = itemValue(d.id)
        if v then vendor = vendor + (chance / 100) * v; knownVendor = knownVendor + 1
        else missing[#missing + 1] = d.id end
        if m then market = market + (chance / 100) * m; knownMarket = knownMarket + 1 end
      end
    end
  end
  if #missing > 0 then C.RequestItemData(missing) end
  local model = {
    at = U.now(), vendorPerKill = knownVendor > 0 and vendor or nil,
    marketPerKill = knownMarket > 0 and market or nil,
    knownVendor = knownVendor, knownMarket = knownMarket, drops = #drops,
  }
  self.modelCache[id] = model
  return model
end

function D:KillPace(farm)
  local density = farm.density or 2
  local base = 14 * (1.2 - density * 0.08)
  if farm.group then base = base * 1.5 end
  base = math.max(5, math.min(45, base))
  return base
end

function D:XPPerKill(farm, playerLevel)
  -- Prefer an actual observed sample from the farm's top mob.
  local top = farm.npcs and farm.npcs[1]
  if top and ns.Observed then
    local rate = ns.Observed:GetObservedRate(top.id)
    if rate and rate.xpPerKill and rate.xpSamples and rate.xpSamples >= 3 then
      return rate.xpPerKill, "OBSERVED", rate.xpSamples
    end
  end
  local lo, hi = levelRange(farm)
  local mobLevel = farm.avgLevel or (lo and hi and (lo + hi) / 2) or playerLevel
  if hi and playerLevel > hi + 5 then return 0, "ESTIMATE", 0 end
  local base = 5 * playerLevel + 45
  local delta = playerLevel - mobLevel
  local scale = 1 - math.max(0, delta) * 0.08
  if delta < -2 then scale = scale + math.min(0.3, (-delta - 2) * 0.04) end
  return math.max(0, base * math.max(0.1, math.min(1.3, scale))), "ESTIMATE", 0
end

local function observedFarmStats(farm)
  return ns.Farms:GetFarmStats(farm.id)
end

function D:Estimate(farm, playerLevel)
  local model = self:GoldModel(farm)
  local pace = self:KillPace(farm)
  local killsPerHour = 3600 / pace
  local stats = observedFarmStats(farm)
  local xpPerKill, xpQuality, xpSamples = self:XPPerKill(farm, playerLevel)
  local observedXP = stats.sessions > 0 and stats.seconds > 0 and stats.xp > 0
  local xpPerHour = observedXP and (stats.xp * 3600 / stats.seconds) or (xpPerKill * killsPerHour)
  local observedKills = stats.sessions > 0 and stats.seconds > 0 and stats.kills > 0
  if observedKills then killsPerHour = stats.kills * 3600 / stats.seconds end
  local vendorPerHour, marketPerHour
  if farm.kind == "gather" then
    vendorPerHour, marketPerHour = nil, nil
  elseif stats.sessions > 0 and stats.seconds > 0 and stats.vendor > 0 then
    vendorPerHour = stats.vendor * 3600 / stats.seconds
    marketPerHour = stats.market > 0 and stats.market * 3600 / stats.seconds or nil
  else
    vendorPerHour = model.vendorPerKill and model.vendorPerKill * killsPerHour or nil
    marketPerHour = model.marketPerKill and model.marketPerKill * killsPerHour or nil
  end
  local quality = "ESTIMATE"
  if observedXP or observedKills or (stats.vendor > 0) then quality = "OBSERVED" end
  return {
    xpPerKill = xpPerKill, xpQuality = xpQuality, xpSamples = xpSamples,
    xpPerHour = xpPerHour, killsPerHour = killsPerHour, killPace = pace,
    vendorPerKill = model.vendorPerKill, marketPerKill = model.marketPerKill,
    vendorPerHour = vendorPerHour, marketPerHour = marketPerHour,
    quality = quality, stats = stats,
  }
end

function D:Collect(scope, player, resource, search, region)
  local farms = ns.Farms:All()
  local rows, seen = {}, {}
  local observedRef = {}
  for _, farm in ipairs(ns.Farms:GetObserved()) do
    if (farm.observedActivity or 0) > 0 then
      local rel = ns.Farms:GetRelatedReferenceFarm(farm)
      if rel then observedRef[rel.id] = true end
    end
  end
  local function consider(farm, gather)
    if not farm or not farm.id or seen[farm.id] then return end
    -- Faction suitability: an Alliance reference farm is not offered to Horde.
    if not gather and farm.side == "h" and player.faction ~= "Horde" then return end
    if not gather and farm.side == "a" and player.faction ~= "Alliance" then return end
    if observedRef[farm.id] and not ns.Farms:IsSaved(farm.id) then return end
    if region and region ~= "all" and region ~= "" and tonumber(region) and farm.map ~= tonumber(region) then return end
    local tags = tagsFor(farm)
    if resource ~= "all" and not hasTag(tags, resource) then return end
    local lo, hi = levelRange(farm)
    if gather then lo, hi = zoneLevelRange(farm) end
    if scope == "level" then
      if lo and hi and (hi < player.level - 6 or lo > player.level + 6) then return end
    elseif scope == "nearby" then
      local map = C.GetMapID()
      if farm.map ~= map then
        local a, b = C.GetContinentID(farm.map), C.GetContinentID(map)
        if not a or not b or a ~= b then return end
      end
    elseif scope == "saved" then
      if not ns.Farms:IsSaved(farm.id) then return end
    end
    if search and search ~= "" then
      local hay = U.lower(table.concat({
        farm.name or "", farm.zone or "", tostring(farm.kind or ""),
        table.concat((function()
          local t = {}
          for _, n in ipairs(farm.npcs or {}) do t[#t + 1] = n.name or "" end
          for _, d in ipairs(farm.drops or {}) do t[#t + 1] = d.name or "" end
          for _, n in ipairs(farm.nodes or {}) do t[#t + 1] = n.name or "" end
          return t
        end)(), " "),
      }, " "))
      if not hay:find(search, 1, true) then return end
    end
    seen[farm.id] = true
    rows[#rows + 1] = { farm = farm, gather = gather, tags = tags, levelMin = lo, levelMax = hi }
  end
  for _, farm in ipairs(farms) do consider(farm, false) end
  if ns.AutoRoutes then
    for _, farm in ipairs(ns.AutoRoutes:GetFarms()) do consider(farm, false) end
  end
  for _, area in ipairs(ns.Data.Gather or {}) do
    if (area.kind == "ore" and ns:CanGather("ore")) or (area.kind == "herb" and ns:CanGather("herb")) then
      consider(area, true)
    end
  end
  return rows
end

function D:Score(row, player, profile, maxXP, maxGold)
  local farm = row.farm
  local lo, hi = row.levelMin, row.levelMax
  local levelFit
  if lo and hi then
    if player.level < lo then levelFit = U.clamp(1 - (lo - player.level) / 12, 0.05, 1)
    elseif player.level > hi then levelFit = U.clamp(1 - (player.level - hi) / 15, 0.05, 1)
    else levelFit = 1 end
  else
    levelFit = 0.55
  end
  local density = farm.density or math.max(1, math.min(5, math.ceil((farm.spawnCount or 1) / 25)))
  local densityScore = U.clamp(density / 5, 0.1, 1)
  local stats = observedFarmStats(farm)
  local activity = (stats.kills or 0) + (stats.loots or 0)
  local activityScore = activity > 0 and math.min(1, math.log(1 + activity) / math.log(51)) or 0
  local est = row._est or self:Estimate(farm, player.level)
  local xpScore = maxXP > 0 and math.min(1, (est.xpPerHour or 0) / maxXP) or 0
  local goldScore = maxGold > 0 and math.min(1, (est.vendorPerHour or 0) / maxGold) or 0
  local travelScore = 0.5
  local distance
  if farm.hub and farm.map then
    local info = ns.Mapping:PointInfo({ map = farm.map, x = farm.hub.x, y = farm.hub.y })
    if info then
      distance = info.distance
      if info.sameMap then travelScore = 1 / (1 + (distance or 0) / 800)
      elseif info.sameContinent then travelScore = 0.4
      else travelScore = 0.05 end
    end
  end
  local professionScore = 0.5
  if row.gather then professionScore = ns:CanGather(farm.kind) and 1 or 0 end
  local weights
  if profile == "xp" then
    weights = { level = 0.30, xp = 0.35, gold = 0.05, activity = 0.10, density = 0.10, travel = 0.08, profession = 0.02 }
  elseif profile == "gold" then
    weights = { level = 0.10, xp = 0.05, gold = 0.40, activity = 0.20, density = 0.10, travel = 0.13, profession = 0.02 }
  else
    weights = { level = 0.25, xp = 0.20, gold = 0.20, activity = 0.10, density = 0.10, travel = 0.10, profession = 0.05 }
  end
  local components = {
    level = levelFit, density = densityScore, xp = xpScore, gold = goldScore,
    activity = activityScore, travel = travelScore, profession = professionScore,
  }
  local score = 0
  for k, w in pairs(weights) do score = score + (components[k] or 0) * w end
  -- Auto-generated farms are the player's own current observations; surface
  -- them slightly above otherwise similar reference entries.
  if farm.auto then score = math.min(1, score + 0.08) end
  local quality = "REFERENCE"
  if farm.confidence == "OBSERVED" then
    quality = "OBSERVED"
  elseif stats.sessions > 0 or activity >= 10 then
    quality = "OBSERVED+REFERENCE"
  end
  if row.gather then quality = "REFERENCE" end
  local why = {}
  if levelFit >= 0.85 and lo and hi then why[#why + 1] = ("level fit %d-%d"):format(lo, hi) end
  if stats.sessions > 0 then why[#why + 1] = ("%d measured session%s"):format(stats.sessions, stats.sessions == 1 and "" or "s")
  elseif activity > 0 then why[#why + 1] = ("%d observed kill/loot event%s"):format(activity, activity == 1 and "" or "s") end
  if farm.density and farm.density >= 4 then why[#why + 1] = ("dense reference spawns (%d)"):format(farm.spawnCount or 0) end
  local tagList = {}
  for _, t in ipairs({ "ore", "herb", "cloth", "leather", "fish" }) do if row.tags[t] then tagList[#tagList + 1] = t end end
  if #tagList > 0 then why[#why + 1] = "drops: " .. table.concat(tagList, ", ") end
  if est.marketPerHour then why[#why + 1] = "Auctionator market estimate" end
  if distance then why[#why + 1] = ("%d yd away"):format(math.floor(distance + 0.5)) end
  if farm.group then why[#why + 1] = "elite spawns (group)" end
  if farm.auto then why[#why + 1] = "auto-generated from your observations" end
  return {
    farm = farm, gather = row.gather, tags = row.tags, levelMin = lo, levelMax = hi,
    score = U.round(score * 100, 0), components = components, why = why,
    quality = quality, estimates = est, distance = distance, stats = stats,
  }
end

function D:Regions()
  local maps = {}
  local function add(map, zone)
    map = tonumber(map); if not map then return end
    local r = maps[map]
    if not r then r = { map = map, zone = zone or C.GetMapName(map), count = 0 }; maps[map] = r end
    r.count = r.count + 1
  end
  for _, farm in ipairs(ns.Farms:All()) do add(farm.map, farm.zone) end
  if ns.AutoRoutes then for _, farm in ipairs(ns.AutoRoutes:GetFarms()) do add(farm.map, farm.zone) end end
  for _, a in ipairs(ns.Data.Gather or {}) do add(a.map, a.zone) end
  local out = { { key = "all", label = "All regions", count = 0 }, { key = "current", label = "Current zone", count = 0 } }
  local current = C.GetMapID()
  for _, r in pairs(maps) do
    r.key = tostring(r.map)
    r.label = r.zone or ("Map " .. tostring(r.map))
    if r.map == current then r.label = r.label .. " (here)" end
    out[#out + 1] = r
  end
  table.sort(out, function(a, b)
    if a.key == "all" then return true end
    if b.key == "all" then return false end
    if a.key == "current" then return true end
    if b.key == "current" then return false end
    return (a.label or "") < (b.label or "")
  end)
  return out
end

function D:Build(opts)
  opts = opts or {}
  local player = ns:GetPlayer()
  local scope = opts.scope or ns.db.settings.discoverScope or "level"
  local resource = opts.resource or ns.db.settings.discoverResource or "all"
  local search = U.lower(opts.search or ns.db.settings.discoverSearch or "")
  local profile = opts.profile or ns.db.settings.profile or "balanced"
  local region = opts.region or ns.db.settings.discoverRegion or "all"
  if region == "current" then region = tostring(player.mapID or "") end
  local rows = self:Collect(scope, player, resource, search, region)
  local totalRows = #rows
  -- Score a bounded set so opening Discover never walks an unbounded catalogue.
  -- The user still sees the true match count; the best 160 by a cheap level/
  -- density/activity pre-rank are the ones that get full estimates.
  if #rows > 160 then
    local pre = {}
    for i, r in ipairs(rows) do
      local lo, hi = r.levelMin, r.levelMax
      local fit = 0.55
      if lo and hi then
        if player.level < lo then fit = math.max(0.05, 1 - (lo - player.level) / 12)
        elseif player.level > hi then fit = math.max(0.05, 1 - (player.level - hi) / 15)
        else fit = 1 end
      end
      local density = (r.farm.density or 2) / 5
      local st = ns.Farms:GetFarmStats(r.farm.id)
      local activity = math.min(1, ((st.kills or 0) + (st.loots or 0)) / 100)
      pre[i] = { r = r, score = fit * 0.6 + density * 0.2 + activity * 0.2 + (r.farm.auto and 0.5 or 0) }
    end
    table.sort(pre, function(a, b) return a.score > b.score end)
    rows = {}
    for i = 1, 160 do if pre[i] then rows[i] = pre[i].r end end
  end
  local scored = {}
  local maxXP, maxGold = 0, 0
  for _, row in ipairs(rows) do
    local est = self:Estimate(row.farm, player.level)
    row._est = est
    maxXP = math.max(maxXP, est.xpPerHour or 0)
    maxGold = math.max(maxGold, est.vendorPerHour or 0)
  end
  for _, row in ipairs(rows) do
    local s = self:Score(row, player, profile, maxXP, maxGold)
    scored[#scored + 1] = s
  end
  table.sort(scored, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if (a.quality == "OBSERVED") ~= (b.quality == "OBSERVED") then return a.quality == "OBSERVED" end
    return (a.farm.name or "") < (b.farm.name or "")
  end)
  local limit = tonumber(opts.limit) or 80
  local out = {}
  for i = 1, math.min(limit, #scored) do out[i] = scored[i] end
  return out, { scope = scope, resource = resource, profile = profile, region = region, total = totalRows, showing = #out, scored = #scored }
end

function D:GetById(id)
  local farm = ns.Farms:Get(id)
  if not farm then return nil end
  local rows = self:Collect("all", ns:GetPlayer(), "all", "")
  for _, row in ipairs(rows) do
    if row.farm.id == id then return self:Score(row, ns:GetPlayer(), ns.db.settings.profile, 0, 0) end
  end
  return nil
end

function D:AvailableTags()
  local tags = { all = true }
  for _, farm in ipairs(ns.Farms:All()) do
    for t in pairs(tagsFor(farm)) do tags[t] = true end
  end
  for _, area in ipairs(ns.Data.Gather or {}) do tags[area.kind] = true end
  return tags
end

function D:GetStatus()
  local rows, ctx = self:Build({ limit = 1000 })
  return { total = ctx.total, showing = ctx.showing, scope = ctx.scope, profile = ctx.profile }
end
