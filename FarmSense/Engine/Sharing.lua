-- FarmSense: community route sharing format, strict local import/export and
-- opt-in anonymous performance contributions.
--
-- Blizzard boundary:
--   * This addon has no HTTP, raw network transport, chat or addon-message
--     channel. Nothing here uploads anything. Shared routes and performance
--     records move only as explicit, copy/paste text that the player chooses
--     to move to/from another player.
--   * Shared text is DATA, never Lua. It is parsed with a strict, bounded,
--     line-oriented parser and is never passed to loadstring/loadfile/dofile.
--   * Character identity is never attached unless the player explicitly turns
--     on public attribution for a publication. Anonymous is the default.
local ADDON, ns = ...
local U = ns.Util
local C = ns.Compat

local S = {
  FORMAT = "FARMSENSE-ROUTE",
  FORMAT_VERSION = 1,
  CATALOG_FORMAT = "FARMSENSE-CATALOG",
  PERF_FORMAT = "FARMSENSE-PERF",
  PERF_VERSION = 1,
  -- Interface 16001 is the Forever client targeted by this build. The live
  -- value is read from GetBuildInfo when the client exposes it.
  INTERFACE = 16001,
  MAX_TEXT = 524288,          -- 512 KiB of pasted text
  MAX_ROUTES = 200,           -- routes in one catalog import
  MAX_WAYPOINTS = 160,
  MAX_RESOURCES = 16,
  MAX_HISTORY = 20,
  MAX_LINE = 1000,
  MIN_VALID_RUNS = 5,
  MIN_VALID_CONTRIBUTORS = 2,
  MIN_SESSION_SECONDS = 30,
  CONTRIBUTION_LIMIT = 1000,
}
ns.Sharing = S

local floor, min, max = math.floor, math.min, math.max
local tinsert = table.insert

local REPEATABLE = { resource = true, waypoint = true, history = true }
local ALLOWED = {
  id = true, version = true, interface = true, addon = true,
  name = true, description = true, map = true, zone = true,
  levelMin = true, levelMax = true, faction = true, type = true,
  professions = true, author = true, attribution = true, authorCharacter = true,
  created = true, updated = true, stats = true, hub = true,
  resource = true, waypoint = true, history = true,
}
local RESOURCE_KINDS = { ore = true, herb = true, skin = true, fish = true, item = true, mob = true }
local PROFESSIONS = { mining = true, herbalism = true, skinning = true, mob = true, fishing = true }
local WAYPOINT_KINDS = { hub = true, route = true, node = true, mob = true, waypoint = true, target = true }
local STAT_KEYS = {
  runs = true, contributors = true, gph = true, xph = true, kph = true,
  loop = true, completion = true, rating = true, reviews = true, lastAt = true,
}

-- --- small, dependency-free helpers ---------------------------------------

local function split(s, sep)
  local out, start = {}, 1
  while true do
    local at = s:find(sep, start, true)
    if not at then out[#out + 1] = s:sub(start); break end
    out[#out + 1] = s:sub(start, at - 1)
    start = at + #sep
  end
  return out
end

local function splitLines(text)
  local lines = {}
  text = tostring(text or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
  for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  return lines
end

local function cleanText(v, maxLen, label)
  if type(v) ~= "string" then return nil, label .. " is missing" end
  if #v > maxLen then return nil, label .. " is too long" end
  if v:find("[%z\1-\31\127]") then return nil, label .. " contains control characters" end
  return v
end

local function trimText(v, maxLen, label)
  local t = U.trim(v)
  if t == "" then return nil, label .. " is empty" end
  return cleanText(t, maxLen, label)
end

local function number(v, minimum, maximum, integral, label)
  local n = tonumber(v)
  if not n or n ~= n or n == math.huge or n == -math.huge then return nil, label .. " is not a number" end
  if integral and n % 1 ~= 0 then return nil, label .. " must be a whole number" end
  if minimum and n < minimum then return nil, label .. " is below the allowed minimum" end
  if maximum and n > maximum then return nil, label .. " is above the allowed maximum" end
  return n
end

local function coords(v, label)
  local parts = split(tostring(v or ""), ",")
  if #parts ~= 2 then return nil, label .. " must be x,y" end
  local x, e1 = number(U.trim(parts[1]), 0, 100, false, label .. " x")
  if not x then return nil, e1 end
  local y, e2 = number(U.trim(parts[2]), 0, 100, false, label .. " y")
  if not y then return nil, e2 end
  return { x = U.round(x, 2), y = U.round(y, 2) }
end

local function normaliseFaction(v)
  local s = U.lower(U.trim(v or ""))
  if s == "alliance" or s == "a" then return "Alliance" end
  if s == "horde" or s == "h" then return "Horde" end
  if s == "any" or s == "neutral" or s == "" then return "Any" end
  return nil
end

local function normaliseRouteType(v)
  local s = U.lower(U.trim(v or ""))
  if s == "recorded" then return "recorded" end
  if s == "generated" then return "generated" end
  return nil
end

-- --- format parsing --------------------------------------------------------

function S:GetInterface()
  if type(GetBuildInfo) == "function" then
    local ok, _, _, _, toc = pcall(GetBuildInfo)
    if ok then
      local n = tonumber(toc)
      if n and n > 0 then return n end
    end
  end
  return S.INTERFACE
end

function S:GetGameVersion()
  if type(GetBuildInfo) == "function" then
    local ok, version = pcall(GetBuildInfo)
    if ok and type(version) == "string" and version ~= "" then return version end
  end
  return nil
end

function S:KnownMap(map)
  if type(map) ~= "number" then return false end
  local zones = ns.Data and ns.Data.Zones
  if zones and zones[map] then return true end
  -- A map may exist in the client without being part of the bundled catalogue.
  local info = C.GetMapInfo(map)
  return info ~= nil and info.name ~= nil and info.name ~= ("Map " .. tostring(map))
end

local function parseStats(value)
  local stats = {}
  local seen = {}
  for _, part in ipairs(split(value, ";")) do
    part = U.trim(part)
    if part ~= "" then
      local k, v = part:match("^([%a_]+)=(.*)$")
      if not k then return nil, "stats entry is malformed" end
      if not STAT_KEYS[k] then return nil, "unsupported stat '" .. tostring(k) .. "'" end
      if seen[k] then return nil, "duplicate stat '" .. tostring(k) .. "'" end
      seen[k] = true
      local integral = (k == "runs" or k == "contributors" or k == "reviews")
      local n, err = number(v, 0, k == "rating" and 5 or 1e12, integral, "stat " .. k)
      if not n then return nil, err end
      if k == "completion" and n > 1 then return nil, "completion must be between 0 and 1" end
      stats[k] = n
    end
  end
  if stats.contributors and stats.runs and stats.contributors > stats.runs then
    return nil, "contributors cannot exceed completed runs"
  end
  return stats
end

local function buildResource(value)
  local p = split(value, "|")
  if #p < 3 or #p > 5 then return nil, "resource must be name|kind|itemID|perLoop|perHour" end
  local name, err = cleanText(U.trim(p[1]), 60, "resource name")
  if not name or name == "" then return nil, err or "resource name is empty" end
  if name:find(";", 1, true) then return nil, "resource name cannot contain ';'" end
  local kind = U.lower(U.trim(p[2]))
  if not RESOURCE_KINDS[kind] then return nil, "unsupported resource kind '" .. tostring(p[2]) .. "'" end
  local itemID = 0
  if U.trim(p[3]) ~= "" then
    local n, e = number(U.trim(p[3]), 0, 1e7, true, "resource item id")
    if not n then return nil, e end
    itemID = n
  end
  local perLoop = 0
  if p[4] ~= nil and U.trim(p[4]) ~= "" then
    local n, e = number(U.trim(p[4]), 0, 1e6, false, "resource per-loop amount")
    if not n then return nil, e end
    perLoop = n
  end
  local perHour = 0
  if p[5] ~= nil and U.trim(p[5]) ~= "" then
    local n, e = number(U.trim(p[5]), 0, 1e6, false, "resource per-hour amount")
    if not n then return nil, e end
    perHour = n
  end
  return { name = name, kind = kind, itemID = itemID, perLoop = perLoop, perHour = perHour }
end

local function buildWaypoint(value, map)
  local p = split(value, "|")
  if #p < 1 or #p > 3 then return nil, "waypoint must be x,y|kind|title" end
  local pt, err = coords(p[1], "waypoint")
  if not pt then return nil, err end
  local kind = "waypoint"
  if p[2] ~= nil and U.trim(p[2]) ~= "" then
    kind = U.lower(U.trim(p[2]))
    if not WAYPOINT_KINDS[kind] then return nil, "unsupported waypoint kind '" .. tostring(p[2]) .. "'" end
  end
  local title = "Waypoint"
  if p[3] ~= nil and U.trim(p[3]) ~= "" then
    local t, e = cleanText(U.trim(p[3]), 60, "waypoint title")
    if not t then return nil, e end
    title = t
  end
  pt.map = map
  pt.kind = kind
  pt.title = title
  return pt
end

local function buildHistory(value)
  local p = split(value, "|")
  if #p ~= 3 then return nil, "history must be version|timestamp|note" end
  local version, e1 = number(U.trim(p[1]), 1, 100000, true, "history version")
  if not version then return nil, e1 end
  local at, e2 = number(U.trim(p[2]), 0, 1e12, true, "history timestamp")
  if not at then return nil, e2 end
  if U.trim(p[3]):find("|", 1, true) then return nil, "history note cannot contain '|'" end
  local note, e3 = cleanText(U.trim(p[3]), 100, "history note")
  if not note then return nil, e3 end
  return { version = version, at = at, note = note }
end

local function buildRoute(sharing, raw)
  local route = { formatVersion = S.FORMAT_VERSION }

  local id, err = trimText(raw.id, 64, "route id")
  if not id then return nil, err end
  if not id:match("^[%w:_%.%-]+$") then return nil, "route id contains unsupported characters" end
  route.id = id

  local version, e = number(raw.version, 1, 100000, true, "route version")
  if not version then return nil, e end
  route.version = version

  local name, ne = trimText(raw.name, 80, "route name")
  if not name then return nil, ne end
  route.name = name

  local description = ""
  if raw.description ~= nil then
    local d, de = cleanText(U.trim(raw.description), 500, "description")
    if not d then return nil, de end
    description = d
  end
  route.description = description

  local map, me = number(raw.map, 1, 100000, true, "map id")
  if not map then return nil, me end
  if not sharing:KnownMap(map) then return nil, "map " .. tostring(map) .. " is not known to this client build" end
  route.map = map
  local zoneInfo = ns.Data and ns.Data.Zones and ns.Data.Zones[map]
  local zone = zoneInfo and zoneInfo.name or C.GetMapName(map)
  if raw.zone ~= nil then
    local z, ze = cleanText(U.trim(raw.zone), 60, "zone")
    if not z then return nil, ze end
    if z ~= "" then zone = z end
  end
  route.zone = zone

  local lo, hi
  if raw.levelMin ~= nil then lo, e = number(raw.levelMin, 1, 80, true, "minimum level"); if not lo then return nil, e end end
  if raw.levelMax ~= nil then hi, e = number(raw.levelMax, 1, 80, true, "maximum level"); if not hi then return nil, e end end
  if lo and hi and lo > hi then return nil, "minimum level is above maximum level" end
  route.levelMin, route.levelMax = lo or hi, hi or lo

  if raw.faction == nil then return nil, "faction is missing" end
  route.faction = normaliseFaction(raw.faction)
  if not route.faction then return nil, "faction must be Alliance, Horde or Any" end

  if raw.type == nil then return nil, "route type is missing" end
  route.routeType = normaliseRouteType(raw.type)
  if not route.routeType then return nil, "route type must be recorded or generated" end

  route.professions = {}
  if raw.professions ~= nil and U.trim(raw.professions) ~= "" then
    local seen = {}
    for _, part in ipairs(split(raw.professions, ",")) do
      local p = U.lower(U.trim(part))
      if p ~= "" then
        if not PROFESSIONS[p] then return nil, "unsupported profession '" .. tostring(part) .. "'" end
        if not seen[p] then seen[p] = true; route.professions[#route.professions + 1] = p end
      end
    end
  end

  route.attribution = "anonymous"
  if raw.attribution ~= nil then
    local a = U.lower(U.trim(raw.attribution))
    if a ~= "anonymous" and a ~= "public" then return nil, "attribution must be anonymous or public" end
    route.attribution = a
  end
  if raw.authorCharacter ~= nil then
    if route.attribution ~= "public" then return nil, "character attribution requires attribution=public" end
    local ac, ae = trimText(raw.authorCharacter, 60, "author character")
    if not ac then return nil, ae end
    route.authorCharacter = ac
  elseif route.attribution == "public" then
    return nil, "public attribution requires authorCharacter"
  end
  route.author = "Anonymous"
  if raw.author ~= nil and U.trim(raw.author) ~= "" then
    local a, ae = cleanText(U.trim(raw.author), 60, "author")
    if not a then return nil, ae end
    route.author = a
  end
  if route.attribution == "public" then route.author = route.authorCharacter end

  local created = U.now()
  if raw.created ~= nil then created, e = number(raw.created, 0, 1e12, true, "created time"); if not created then return nil, e end end
  local updated = created
  if raw.updated ~= nil then updated, e = number(raw.updated, 0, 1e12, true, "updated time"); if not updated then return nil, e end end
  route.createdAt, route.updatedAt = created, updated

  if raw.interface ~= nil then
    local iface, ie = number(raw.interface, 1, 100000, true, "interface version")
    if not iface then return nil, ie end
    route.interface = iface
  end
  if route.interface and route.interface ~= sharing:GetInterface() then
    return nil, ("route targets interface %d but this client is %d"):format(route.interface, sharing:GetInterface())
  end
  if raw.addon ~= nil and U.trim(raw.addon) ~= "" then
    local av, ave = cleanText(U.trim(raw.addon), 24, "addon version")
    if not av then return nil, ave end
    route.addonVersion = av
  end

  if raw.stats ~= nil and U.trim(raw.stats) ~= "" then
    local stats, se = parseStats(raw.stats)
    if not stats then return nil, se end
    route.stats = stats
  end

  if raw.hub == nil then return nil, "hub is missing" end
  local hub, he = coords(raw.hub, "hub")
  if not hub then return nil, he end
  route.hub = hub

  route.resources = {}
  for _, line in ipairs(raw.lists.resource or {}) do
    local res, re = buildResource(line)
    if not res then return nil, re end
    if #route.resources >= S.MAX_RESOURCES then return nil, "too many resources" end
    route.resources[#route.resources + 1] = res
  end

  route.waypoints = {}
  for _, line in ipairs(raw.lists.waypoint or {}) do
    local pt, pe = buildWaypoint(line, map)
    if not pt then return nil, pe end
    if #route.waypoints >= S.MAX_WAYPOINTS then return nil, "too many waypoints" end
    route.waypoints[#route.waypoints + 1] = pt
  end
  if #route.waypoints < 2 then return nil, "a shared route needs at least two waypoints" end

  route.history = {}
  for _, line in ipairs(raw.lists.history or {}) do
    local h, hh = buildHistory(line)
    if not h then return nil, hh end
    if #route.history >= S.MAX_HISTORY then return nil, "too much route history" end
    route.history[#route.history + 1] = h
  end

  return route
end

local function parseBlock(lines, start)
  local raw = { lists = {} }
  local i = start + 1
  while i <= #lines do
    local line = U.trim(lines[i])
    if line == "END" then return raw, i + 1 end
    if line:match("^FARMSENSE%-ROUTE%s+%d+$") or line:match("^FARMSENSE%-CATALOG%s+%d+$") then
      return nil, i, "missing END before the next block"
    end
    if line ~= "" and line:sub(1, 1) ~= "#" then
      if #line > S.MAX_LINE then return nil, i, "line is too long" end
      local key, value = line:match("^([%a_][%w_]*)=(.*)$")
      if not key then return nil, i, "line is not key=value" end
      if not ALLOWED[key] then return nil, i, "unsupported field '" .. tostring(key) .. "'" end
      if REPEATABLE[key] then
        raw.lists[key] = raw.lists[key] or {}
        tinsert(raw.lists[key], value)
      elseif raw[key] ~= nil then
        return nil, i, "duplicate field '" .. tostring(key) .. "'"
      else
        raw[key] = value
      end
    end
    i = i + 1
  end
  return nil, i, "missing END"
end

-- Parse one or more route blocks. Returns a table with routes, errors and a
-- flag telling the caller whether the text was an authoritative catalog
-- snapshot (which replaces the local library) or an individual block (merge).
function S:ParseCatalog(text)
  if type(text) ~= "string" then return nil, "no route text was provided" end
  if #text > S.MAX_TEXT then return nil, "route text is larger than the permitted limit" end
  text = text:gsub("^\239\187\191", "") -- UTF-8 BOM
  local lines = splitLines(text)
  local routes, errors, isCatalog = {}, {}, false
  local i = 1
  while i <= #lines do
    local line = U.trim(lines[i])
    if line == "" or line:sub(1, 1) == "#" then
      i = i + 1
    elseif line:match("^FARMSENSE%-CATALOG%s+1$") then
      isCatalog = true
      i = i + 1
    elseif line:match("^FARMSENSE%-CATALOG%s+%d+$") then
      return nil, "unsupported catalog format version"
    elseif line:match("^FARMSENSE%-ROUTE%s+1$") then
      local raw, nextI, perr = parseBlock(lines, i)
      if not raw then
        errors[#errors + 1] = ("line %d: %s"):format(i, tostring(perr))
      else
        local route, rerr = buildRoute(self, raw)
        if route then routes[#routes + 1] = route else errors[#errors + 1] = ("line %d: %s"):format(i, tostring(rerr)) end
      end
      i = nextI or (i + 1)
    elseif line:match("^FARMSENSE%-ROUTE%s+%d+$") then
      errors[#errors + 1] = ("line %d: unsupported route format version"):format(i)
      i = i + 1
    elseif line:match("^FARMSENSE%-PERF%s+%d+$") then
      errors[#errors + 1] = ("line %d: performance records cannot be imported as routes"):format(i)
      i = i + 1
    else
      errors[#errors + 1] = ("line %d: expected a FARMSENSE-ROUTE block"):format(i)
      i = i + 1
    end
  end
  if #routes == 0 then
    return nil, (errors[1] or "no route blocks were found")
  end
  if #routes > S.MAX_ROUTES then return nil, "too many routes in one import" end
  if #errors > 0 then return nil, errors[1] .. (#errors > 1 and (" (+%d more)"):format(#errors - 1) or "") end
  return { routes = routes, isCatalog = isCatalog, errors = errors }
end

-- Parse a single route block. Convenience for tests and one-off imports.
function S:ParseRoute(text)
  local parsed, err = self:ParseCatalog(text)
  if not parsed then return nil, err end
  if #parsed.routes ~= 1 or parsed.isCatalog then return nil, "expected exactly one route block" end
  return parsed.routes[1]
end

function S:ValidateForImport(route)
  if type(route) ~= "table" then return false, "invalid route" end
  if route.formatVersion ~= S.FORMAT_VERSION then return false, "unsupported route format version" end
  if type(route.id) ~= "string" or not route.id:match("^[%w:_%.%-]+$") or #route.id > 64 then
    return false, "route id is invalid"
  end
  local routeVersion = tonumber(route.version)
  if not routeVersion or routeVersion % 1 ~= 0 or routeVersion < 1 then
    return false, "route version is invalid"
  end
  if type(route.name) ~= "string" or U.trim(route.name) == "" or #route.name > 80 then
    return false, "route name is invalid"
  end
  if route.interface and route.interface ~= self:GetInterface() then
    return false, ("route targets interface %d, client is %d"):format(route.interface, self:GetInterface())
  end
  if not self:KnownMap(route.map) then return false, "route map is not known to this client" end
  local hx = route.hub and tonumber(route.hub.x)
  local hy = route.hub and tonumber(route.hub.y)
  if not (hx and hy and hx >= 0 and hx <= 100 and hy >= 0 and hy <= 100) then
    return false, "route hub is invalid"
  end
  if #(route.waypoints or {}) < 2 then return false, "route has no usable waypoints" end
  if #(route.waypoints or {}) > S.MAX_WAYPOINTS then return false, "route has too many waypoints" end
  for _, p in ipairs(route.waypoints) do
    local px, py = p and tonumber(p.x), p and tonumber(p.y)
    if not (px and py and px >= 0 and px <= 100 and py >= 0 and py <= 100) then
      return false, "route has an invalid waypoint"
    end
  end
  return true
end

-- Sample-size policy lives in one place so the UI and the service-side rules
-- cannot drift: five completed runs from at least two contributors.
function S:IsValidated(stats)
  return type(stats) == "table"
    and (tonumber(stats.runs) or 0) >= S.MIN_VALID_RUNS
    and (tonumber(stats.contributors) or 0) >= S.MIN_VALID_CONTRIBUTORS
end

function S:GeometryFingerprint(route)
  local parts = { tostring(route.map or 0) }
  if route.hub then parts[#parts + 1] = ("%.2f,%.2f"):format(route.hub.x or 0, route.hub.y or 0) end
  for _, p in ipairs(route.waypoints or route.route or {}) do
    parts[#parts + 1] = ("%.2f,%.2f,%s,%s"):format(p.x or 0, p.y or 0,
      tostring(p.kind or ""), tostring(p.title or ""))
  end
  return U.hash(table.concat(parts, ";"))
end

function S:FarmFingerprint(farm)
  if not farm then return nil end
  local parts = { tostring(farm.map or 0) }
  if farm.hub then parts[#parts + 1] = ("%.2f,%.2f"):format(farm.hub.x or 0, farm.hub.y or 0) end
  for _, p in ipairs(farm.route or {}) do
    parts[#parts + 1] = ("%.2f,%.2f"):format(p.x or 0, p.y or 0)
  end
  return U.hash(table.concat(parts, ";"))
end

-- A farm's community identity is stable before and after it is first published,
-- so a performance sample recorded earlier can still be linked to the route
-- once the player shares it. Imported routes keep their original id.
function S:StableRouteID(farm)
  if not farm then return nil end
  if farm.community and farm.community.id then return farm.community.id end
  local fingerprint = self:FarmFingerprint(farm) or 0
  return "sr_" .. ("%08x"):format(U.hash(("farm:%s:%d:%s"):format(
    tostring(farm.id or "?"), tonumber(farm.map) or 0, tostring(fingerprint))) or 0)
end

-- --- format serialisation --------------------------------------------------

local function line(key, value)
  return tostring(key) .. "=" .. tostring(value)
end

-- Exported values are canonicalised so a local farm name (or an imported
-- field) can never inject a new line or break a delimited sub-record.
local function exportText(value, maxLen)
  local v = tostring(value or ""):gsub("[\r\n]", " "):gsub("[%z\1-\31\127]", "")
  if #v > maxLen then v = v:sub(1, maxLen) end
  return v
end

local function exportPart(value, maxLen)
  return (exportText(value, maxLen):gsub("[|;]", " "))
end

function S:ExportRoute(route)
  if type(route) ~= "table" then return nil, "invalid route" end
  local ok, err = self:ValidateForImport(route)
  if not ok then return nil, err end
  local out = {}
  local function add(k, v) out[#out + 1] = line(k, v) end
  out[#out + 1] = S.FORMAT .. " " .. tostring(S.FORMAT_VERSION)
  add("id", route.id)
  add("version", route.version)
  add("interface", route.interface or self:GetInterface())
  add("addon", exportText(route.addonVersion or ns.version or "dev", 24))
  add("name", exportText(route.name, 80) ~= "" and exportText(route.name, 80) or "Shared route")
  if route.description and route.description ~= "" then add("description", exportText(route.description, 500)) end
  add("map", route.map)
  add("zone", exportText(route.zone or C.GetMapName(route.map), 60))
  if route.levelMin then add("levelMin", route.levelMin) end
  if route.levelMax then add("levelMax", route.levelMax) end
  add("faction", route.faction or "Any")
  add("type", route.routeType or (route.generated and "generated" or "recorded"))
  if route.professions and #route.professions > 0 then add("professions", table.concat(route.professions, ",")) end
  local public = route.attribution == "public" and route.authorCharacter ~= nil
  add("author", public and exportText(route.authorCharacter, 60) or "Anonymous")
  add("attribution", public and "public" or "anonymous")
  if public then add("authorCharacter", exportText(route.authorCharacter, 60)) end
  add("created", route.createdAt or U.now())
  add("updated", route.updatedAt or U.now())
  if route.stats then
    local order = { "runs", "contributors", "gph", "xph", "kph", "loop", "completion", "rating", "reviews", "lastAt" }
    local parts = {}
    for _, k in ipairs(order) do
      local v = route.stats[k]
      if v ~= nil then parts[#parts + 1] = k .. "=" .. tostring(v) end
    end
    if #parts > 0 then add("stats", table.concat(parts, ";")) end
  end
  add("hub", ("%.2f,%.2f"):format(tonumber(route.hub.x) or 0, tonumber(route.hub.y) or 0))
  for _, res in ipairs(route.resources or {}) do
    add("resource", ("%s|%s|%d|%s|%s"):format(exportPart(res.name, 60), res.kind, res.itemID or 0,
      tostring(res.perLoop or 0), tostring(res.perHour or 0)))
  end
  for _, p in ipairs(route.waypoints or {}) do
    add("waypoint", ("%.2f,%.2f|%s|%s"):format(tonumber(p.x) or 0, tonumber(p.y) or 0,
      p.kind or "waypoint", exportPart(p.title or "Waypoint", 60)))
  end
  for _, h in ipairs(route.history or {}) do
    add("history", ("%d|%d|%s"):format(h.version or 1, h.at or 0, exportPart(h.note or "", 100)))
  end
  out[#out + 1] = "END"
  return table.concat(out, "\n")
end

function S:ExportCatalog()
  local catalog = self:GetCatalog()
  local ids = {}
  for id in pairs(catalog) do ids[#ids + 1] = id end
  table.sort(ids)
  local blocks = { S.CATALOG_FORMAT .. " " .. tostring(S.FORMAT_VERSION) }
  local size = #blocks[1]
  for _, id in ipairs(ids) do
    local text = self:ExportRoute(catalog[id].route)
    if text then
      size = size + #text + 1
      if size > S.MAX_TEXT then
        return nil, "The local library is too large to export as one catalog in the text box. Clear some routes or export fewer at a time."
      end
      blocks[#blocks + 1] = text
    end
  end
  return table.concat(blocks, "\n")
end

-- --- local community state -------------------------------------------------

function S:GetCommunityDB()
  if type(ns.db.community) ~= "table" then ns.db.community = {} end
  local c = ns.db.community
  if type(c.catalog) ~= "table" then c.catalog = {} end
  if type(c.contributions) ~= "table" then c.contributions = {} end
  if type(c.published) ~= "table" then c.published = {} end
  return c
end

function S:GetCatalog()
  return self:GetCommunityDB().catalog
end

function S:GetCatalogRoute(id)
  local entry = self:GetCatalog()[id]
  return entry and entry.route or nil
end

function S:GetCatalogList()
  local out = {}
  for _, entry in pairs(self:GetCatalog()) do
    if entry and entry.route then out[#out + 1] = entry.route end
  end
  table.sort(out, function(a, b)
    if (a.updatedAt or 0) ~= (b.updatedAt or 0) then return (a.updatedAt or 0) > (b.updatedAt or 0) end
    return tostring(a.name) < tostring(b.name)
  end)
  return out
end

function S:ClaimContributorToken()
  local c = self:GetCommunityDB()
  if type(c.contributorToken) ~= "string" or c.contributorToken == "" then
    local seed = tostring(U.now()) .. ":" .. tostring(U.clock()) .. ":" .. tostring(math.random(1, 2147483647)) .. ":" .. tostring({})
    c.contributorToken = "fs_" .. ("%08x"):format(U.hash(seed) or 0)
  end
  return c.contributorToken
end

-- The 3.6.0 test build briefly seeded three example routes. The final build
-- starts empty, so remove only those seeded entries from an existing save while
-- leaving anything the player imported themselves untouched.
function S:CleanupSeededCatalog()
  local c = self:GetCommunityDB()
  local seeded = {
    sr_durotar_boar_template = true,
    sr_durotar_boar_generated = true,
    sr_durotar_boar_camp = true,
  }
  local removed = 0
  for id, entry in pairs(c.catalog) do
    if seeded[id] and entry and (entry.source == "bundled" or entry.bundled == true) then
      c.catalog[id] = nil
      removed = removed + 1
    end
  end
  if type(c.meta) == "table" then c.meta.bundledCatalogVersion = nil end
  if removed > 0 then ns:Emit("COMMUNITY_UPDATED") end
  return removed
end

function S:Init()
  self:GetCommunityDB()
  self:ClaimContributorToken()
  self:CleanupSeededCatalog()
  ns:On("SESSION_ENDED", function(compact) S:OnSessionEnded(compact) end)
end

-- --- catalog import --------------------------------------------------------

function S:ImportCatalog(text, opts)
  opts = opts or {}
  local parsed, err = self:ParseCatalog(text)
  if not parsed then return nil, err end
  local c = self:GetCommunityDB()
  if parsed.isCatalog then c.catalog = {} end
  local added, updated, skipped = 0, 0, 0
  for _, route in ipairs(parsed.routes) do
    local ok, verr = self:ValidateForImport(route)
    if not ok then skipped = skipped + 1
    else
      local existing = c.catalog[route.id]
      local replace = not existing
        or route.version > (existing.route.version or 0)
        or (route.version == (existing.route.version or 0) and (route.updatedAt or 0) > (existing.route.updatedAt or 0))
      if replace then
        if existing then updated = updated + 1 else added = added + 1 end
        c.catalog[route.id] = {
          route = route, importedAt = U.now(), source = opts.source or "paste",
        }
      else
        skipped = skipped + 1
      end
    end
  end
  c.lastImportAt = U.now()
  ns:Emit("COMMUNITY_UPDATED")
  ns:Debug(("community catalog: %d added, %d updated, %d skipped"):format(added, updated, skipped))
  return { added = added, updated = updated, skipped = skipped, replaced = parsed.isCatalog }
end

function S:ClearCatalog()
  local c = self:GetCommunityDB()
  c.catalog = {}
  ns:Emit("COMMUNITY_UPDATED")
  return true
end

-- --- import into My Farms ---------------------------------------------------

local function factionSide(faction)
  if faction == "Horde" then return "h" end
  if faction == "Alliance" then return "a" end
  return "any"
end

local function farmLevels(route)
  local lo, hi = route.levelMin, route.levelMax
  if not lo then
    local z = ns.Data and ns.Data.Zones and ns.Data.Zones[route.map]
    if z then lo, hi = z.minLevel, z.maxLevel end
  end
  return lo, hi
end

function S:BuildFarm(route)
  local farmID = "community:" .. route.id
  local now = U.now()
  local points = {}
  points[1] = { map = route.map, x = route.hub.x, y = route.hub.y, title = "Hub", kind = "hub" }
  local function addPoint(p)
    local last = points[#points]
    if last and math.abs(last.x - p.x) < 0.01 and math.abs(last.y - p.y) < 0.01 then return end
    points[#points + 1] = { map = route.map, x = p.x, y = p.y, title = p.title or "Waypoint", kind = p.kind or "waypoint" }
  end
  for _, p in ipairs(route.waypoints or {}) do
    if p.x ~= route.hub.x or p.y ~= route.hub.y then addPoint(p) end
  end
  local last = points[#points]
  if not (last and math.abs(last.x - route.hub.x) < 0.01 and math.abs(last.y - route.hub.y) < 0.01) then
    points[#points + 1] = { map = route.map, x = route.hub.x, y = route.hub.y, title = "Loop return", kind = "hub" }
  end
  local lo, hi = farmLevels(route)
  local farm = {
    id = farmID,
    name = route.name,
    zone = route.zone,
    map = route.map,
    side = factionSide(route.faction),
    faction = route.faction,
    hub = { x = route.hub.x, y = route.hub.y },
    route = points,
    spots = {},
    levelMin = lo,
    levelMax = hi,
    avgLevel = (lo and hi) and ((lo + hi) / 2) or nil,
    generated = route.routeType == "generated",
    recorded = route.routeType == "recorded",
    confidence = "COMMUNITY",
    derived = "community-route",
    source = { community = "Imported shared route" },
    notes = route.description ~= "" and route.description or "Shared farming route imported from the community library.",
    npcs = {}, nodes = {}, drops = {}, questDrops = {},
    community = {
      id = route.id,
      version = route.version,
      author = route.author,
      attribution = route.attribution,
      authorCharacter = route.authorCharacter,
      publishedAt = route.updatedAt,
      importedAt = now,
      formatVersion = route.formatVersion,
      interface = route.interface,
      addonVersion = route.addonVersion,
      title = route.name,
      description = route.description,
      professions = U.copy(route.professions or {}),
      resources = U.copy(route.resources or {}),
      localRenamed = false,
      localName = route.name,
    },
  }
  local seenDrop = {}
  for _, res in ipairs(route.resources or {}) do
    if res.itemID and res.itemID > 0 and not seenDrop[res.itemID] then
      seenDrop[res.itemID] = true
      farm.drops[#farm.drops + 1] = {
        id = res.itemID, name = res.name, count = res.perLoop or 0,
        quality = "COMMUNITY", community = true,
      }
    end
  end
  farm.community.farmFingerprint = self:FarmFingerprint(farm)
  return farm
end

function S:ImportRoute(route, opts)
  opts = opts or {}
  local ok, err = self:ValidateForImport(route)
  if not ok then return nil, err end
  local c = self:GetCommunityDB()
  local farmID = "community:" .. route.id
  local existing = ns.db.savedFarms and ns.db.savedFarms[farmID]
  if existing and not existing.community then
    return nil, "A local farm already uses this community id; refusing to overwrite it.", "conflict"
  end
  if existing then
    local existingVersion = existing.community and existing.community.version or 0
    if existingVersion == route.version and not opts.force then
      return nil, "This route version is already in My Farms.", "current"
    end
    if route.version < existingVersion and not opts.force then
      return nil, "A newer version is already in My Farms; refusing to downgrade.", "current"
    end
    if route.version > existingVersion and not opts.force then
      return nil, "An update is available. Choose Update copy to apply it.", "update_available"
    end
  end
  local farm = self:BuildFarm(route)
  if existing and existing.community and existing.community.localRenamed then
    -- A local rename is the player's data. Keep it across an explicit update;
    -- the shared route name stays visible in the detail panel.
    farm.name = existing.name
    farm.community.localRenamed = true
    farm.community.localName = existing.name
  end
  local saved, serr = ns.Farms:SaveFarm(farm)
  if not saved then return nil, serr or "route could not be saved" end
  c.catalog[route.id] = c.catalog[route.id] or { route = route, importedAt = U.now(), source = "import" }
  ns:Emit("FARMS_UPDATED")
  ns:Emit("COMMUNITY_UPDATED")
  return ns.db.savedFarms[farmID], existing and "updated" or "imported"
end

function S:GetUpdateStatus(routeID)
  local farmID = "community:" .. tostring(routeID)
  local farm = ns.db.savedFarms and ns.db.savedFarms[farmID]
  local route = self:GetCatalogRoute(routeID)
  if not farm then return route and "not_imported" or "unknown", nil, route end
  if not route then return "source_missing", farm, nil end
  local localVersion = farm.community and farm.community.version or 0
  if route.version > localVersion then return "update_available", farm, route end
  if route.version < localVersion then return "local_newer", farm, route end
  return "current", farm, route
end

function S:ApplyUpdate(routeID, opts)
  opts = opts or {}
  local route = self:GetCatalogRoute(routeID)
  if not route then return nil, "that route is no longer in the local library; the imported copy is kept" end
  local farm = ns.db.savedFarms and ns.db.savedFarms["community:" .. routeID]
  if not farm then return nil, "route is not in My Farms" end
  local localVersion = farm.community and farm.community.version or 0
  if route.version <= localVersion then return nil, "already up to date", "current" end
  local current = self:FarmFingerprint(farm)
  local stored = farm.community and farm.community.farmFingerprint
  local localEdited = stored ~= nil and current ~= stored
  if localEdited and not opts.force then
    return nil, "The local copy has edits; confirm that they will be replaced by the update.", "confirm_local_edits"
  end
  local saved, err = self:ImportRoute(route, { force = true })
  if not saved then return nil, err end
  return saved, "updated", localEdited
end

function S:RenameImported(farmID, name)
  local farm = ns.db.savedFarms and ns.db.savedFarms[farmID]
  if not farm or not farm.community then return false, "only imported community routes can be renamed here" end
  name = U.trim(name)
  if name == "" then return false, "name cannot be empty" end
  if #name > 80 then return false, "name is too long" end
  if name:find("[%z\1-\31\127]") then return false, "name contains control characters" end
  farm.name = name
  farm.community.localRenamed = true
  farm.community.localName = name
  ns:Emit("FARMS_UPDATED")
  return true
end

-- --- getting a route ready to share ---------------------------------------

local function sideFaction(farm)
  if farm.faction and normaliseFaction(farm.faction) then return normaliseFaction(farm.faction) end
  if farm.side == "h" then return "Horde" end
  if farm.side == "a" then return "Alliance" end
  return "Any"
end

local function inferProfessions(farm, resources)
  local set = {}
  for _, n in ipairs(farm.nodes or {}) do
    if n.kind and PROFESSIONS[n.kind] then set[n.kind] = true end
  end
  for _, p in ipairs(farm.route or {}) do
    if p.kind and PROFESSIONS[p.kind] then set[p.kind] = true end
  end
  for _, r in ipairs(resources) do
    if r.kind == "ore" then set.mining = true
    elseif r.kind == "herb" then set.herbalism = true
    elseif r.kind == "skin" then set.skinning = true
    elseif r.kind == "fish" then set.fishing = true
    elseif r.kind == "mob" then set.mob = true end
  end
  if #(farm.npcs or {}) > 0 then set.mob = true end
  local out = {}
  for _, k in ipairs({ "mining", "herbalism", "skinning", "fishing", "mob" }) do
    if set[k] then out[#out + 1] = k end
  end
  return out
end

local function collectResources(farm)
  local out, seen = {}, {}
  local function add(res)
    local key = tostring(res.itemID or 0) .. ":" .. tostring(res.name)
    if seen[key] or #out >= S.MAX_RESOURCES then return end
    seen[key] = true
    out[#out + 1] = res
  end
  for _, d in ipairs(farm.drops or {}) do
    if d.id and d.name then add({ name = d.name, kind = "item", itemID = d.id, perLoop = d.count or 0, perHour = 0 }) end
  end
  local byKind = {}
  for _, n in ipairs(farm.nodes or {}) do
    if n.kind and RESOURCE_KINDS[n.kind] then byKind[n.kind] = (byKind[n.kind] or 0) + 1 end
  end
  for _, k in ipairs({ "ore", "herb", "skin", "fish" }) do
    if byKind[k] and byKind[k] > 0 then
      add({ name = k:sub(1, 1):upper() .. k:sub(2) .. " nodes", kind = k, itemID = 0, perLoop = byKind[k], perHour = 0 })
    end
  end
  for _, npc in ipairs(farm.npcs or {}) do
    if npc.name then add({ name = npc.name, kind = "mob", itemID = 0, perLoop = 0, perHour = 0 }) end
  end
  return out
end

function S:ExportFarm(farmID, opts)
  opts = opts or {}
  local farm = ns.Farms:Get(farmID)
  if not farm then return nil, "farm not found" end
  if farm.community then
    return nil, "This is an imported community route. Imported routes cannot be republished; share your own recording instead."
  end
  local source = farm
  local built = nil
  if not (source.route and #source.route >= 2) then
    built = ns.Farms:BuildFarmRoute(source)
    if built then source = U.copy(source); source.route = built.points; source.hub = source.hub or built.points[1] end
  end
  local hubX = tonumber(source.hub and source.hub.x)
  local hubY = tonumber(source.hub and source.hub.y)
  if not (hubX and hubY and hubX >= 0 and hubX <= 100 and hubY >= 0 and hubY <= 100) then
    return nil, "this farm has no usable hub location"
  end
  local waypoints, seen = {}, {}
  local function addWaypoint(p)
    local x, y = type(p) == "table" and tonumber(p.x), type(p) == "table" and tonumber(p.y)
    if not (x and y) then return end
    if x < 0 or x > 100 or y < 0 or y > 100 then return end
    local key = ("%d:%d"):format(floor(x * 10 + 0.5), floor(y * 10 + 0.5))
    if seen[key] then return end
    seen[key] = true
    local kind = tostring(p.kind or "waypoint")
    if not WAYPOINT_KINDS[kind] then kind = "waypoint" end
    waypoints[#waypoints + 1] = {
      x = U.round(x, 2), y = U.round(y, 2),
      kind = kind,
      title = cleanText(tostring(p.title or "Waypoint"), 60, "waypoint title") or "Waypoint",
    }
  end
  for _, p in ipairs(source.route or {}) do addWaypoint(p) end
  if #waypoints < 2 then return nil, "a shared route needs at least two waypoints; record or generate a longer route first" end
  if #waypoints > S.MAX_WAYPOINTS then
    while #waypoints > S.MAX_WAYPOINTS do table.remove(waypoints) end
  end
  local resources = collectResources(source)
  local shareProfessions = inferProfessions(source, resources)
  local zoneInfo = ns.Data and ns.Data.Zones and ns.Data.Zones[source.map]
  local lo = tonumber(source.levelMin) or (zoneInfo and zoneInfo.minLevel)
  local hi = tonumber(source.levelMax) or (zoneInfo and zoneInfo.maxLevel)
  if lo and hi and lo > hi then lo, hi = hi, lo end
  local shareFaction = sideFaction(source)
  local shareName = exportText(source.name or "Shared route", 80)
  if U.trim(shareName) == "" then shareName = "Shared route" end
  local public = ns.db.settings.shareCharacterAttribution == true
  local authorCharacter = public and C.GetFullName() or nil
  local shareDescription = exportText(tostring(opts.description or source.notes or source.description
    or "Shared farming route recorded with FarmSense."), 500)
  if U.trim(shareDescription) == "" then shareDescription = "Shared farming route recorded with FarmSense." end
  local fingerprint = self:GeometryFingerprint({ map = source.map, hub = { x = hubX, y = hubY }, waypoints = waypoints })
  local c = self:GetCommunityDB()
  local previous = c.published[farmID]
  local version = 1
  local routeID
  local history = {}
  local createdAt = U.now()
  local resourceSig = {}
  for _, res in ipairs(resources) do
    resourceSig[#resourceSig + 1] = ("%s|%s|%d|%s|%s"):format(res.name, res.kind, res.itemID or 0, tostring(res.perLoop or 0), tostring(res.perHour or 0))
  end
  local contentFingerprint = U.hash(table.concat({
    tostring(shareName),
    tostring(shareDescription),
    tostring(public and authorCharacter or "anonymous"),
    tostring(fingerprint),
    tostring(lo or ""), tostring(hi or ""), tostring(shareFaction),
    tostring(source.zone or ""), table.concat(shareProfessions, ","),
    table.concat(resourceSig, ";"),
  }, "|")) or 0
  if previous then
    routeID = previous.id
    createdAt = previous.created or createdAt
    history = U.copy(previous.history or {})
    local unchanged = previous.contentFingerprint
      and previous.contentFingerprint == contentFingerprint
      or (not previous.contentFingerprint and previous.fingerprint == fingerprint
        and previous.name == source.name and (previous.attribution == nil or previous.attribution == (public and "public" or "anonymous")))
    if unchanged then
      version = previous.version or 1
    else
      version = (previous.version or 0) + 1
      history[#history + 1] = { version = version, at = U.now(), note = "Updated shared route data" }
    end
  else
    routeID = self:StableRouteID(farm)
    history[1] = { version = 1, at = U.now(), note = "Initial publication" }
  end
  while #history > S.MAX_HISTORY do table.remove(history, 1) end
  local route = {
    formatVersion = S.FORMAT_VERSION,
    id = routeID,
    version = version,
    interface = self:GetInterface(),
    addonVersion = ns.version or "dev",
    name = shareName,
    description = shareDescription,
    map = source.map,
    zone = source.zone or (zoneInfo and zoneInfo.name) or C.GetMapName(source.map),
    levelMin = lo, levelMax = hi,
    faction = shareFaction,
    routeType = source.generated and "generated" or "recorded",
    professions = shareProfessions,
    author = public and authorCharacter or "Anonymous",
    attribution = public and "public" or "anonymous",
    authorCharacter = authorCharacter,
    createdAt = createdAt,
    updatedAt = U.now(),
    resources = resources,
    hub = { x = U.round(hubX, 2), y = U.round(hubY, 2) },
    waypoints = waypoints,
    history = history,
  }
  -- An author must never publish their own unverified rates as community data.
  -- Statistics are added by the community service after aggregation.
  local text, err = self:ExportRoute(route)
  if not text then return nil, err end
  c.published[farmID] = {
    id = routeID, version = version, fingerprint = fingerprint,
    contentFingerprint = contentFingerprint, name = source.name,
    attribution = route.attribution, created = createdAt, updated = U.now(), history = history,
  }
  return text, route
end

-- --- performance contributions ---------------------------------------------

local function sessionFull(compact)
  if not (compact and compact.id) then return nil end
  for i = #(ns.char.sessions or {}), 1, -1 do
    local s = ns.char.sessions[i]
    if type(s) == "table" and s.id == compact.id then return s end
  end
  return nil
end

function S:OnSessionEnded(compact)
  if type(compact) ~= "table" then return end
  local collect = ns.db.settings.sharePerformanceAnonymous == true
  local contribute = ns.db.settings.sharePerformanceCommunity == true
  if not (collect or contribute) then return end
  local seconds = tonumber(compact.seconds) or 0
  if seconds < S.MIN_SESSION_SECONDS then return end
  if not compact.farmID then return end
  local farm = ns.Farms:Get(compact.farmID)
  local full = sessionFull(compact)
  local level = (full and (tonumber(full.startLevel) or tonumber(full.lastLevel)))
    or (ns:GetPlayer() and ns:GetPlayer().level) or 1
  local c = self:GetCommunityDB()
  local published = c.published and c.published[compact.farmID]
  local routeID, routeVersion, sourceType
  if farm and farm.community then
    routeID, routeVersion = farm.community.id, farm.community.version
    sourceType = "imported"
  elseif published then
    routeID, routeVersion = published.id, published.version or 1
    sourceType = farm and (farm.recorded and "recorded" or (farm.generated and "generated" or "saved")) or "saved"
  else
    routeID = self:StableRouteID(farm or { id = compact.farmID, map = compact.map })
    routeVersion = 1
    sourceType = farm and (farm.recorded and "recorded" or (farm.generated and "generated" or "saved")) or "saved"
  end
  local token = self:ClaimContributorToken()
  local record = {
    formatVersion = S.PERF_VERSION,
    id = "perf_" .. ("%08x"):format(U.hash(token .. ":" .. tostring(compact.id) .. ":" .. tostring(compact.endedAt or 0)) or 0),
    contributor = token,
    routeID = routeID,
    routeVersion = routeVersion,
    level = level,
    map = tonumber(compact.map) or (farm and farm.map),
    zone = compact.zone or (farm and farm.zone),
    seconds = seconds,
    completedLoops = tonumber(compact.completedLoops) or 0,
    fullLoop = compact.fullLoop == true,
    kills = tonumber(compact.kills) or 0,
    xp = tonumber(compact.xp) or 0,
    cash = tonumber(compact.cash) or 0,
    vendor = tonumber(compact.vendor) or 0,
    market = tonumber(compact.market) or 0,
    estimatedLootValue = tonumber(compact.best) or tonumber(compact.vendor) or 0,
    materials = {},
    source = sourceType,
    at = tonumber(compact.endedAt) or U.now(),
    interface = self:GetInterface(),
    addonVersion = ns.version or "dev",
    contributing = contribute,
  }
  local count = 0
  for _, m in ipairs(type(compact.materials) == "table" and compact.materials or {}) do
    local itemID = type(m) == "table" and tonumber(m.id)
    if itemID and count < 20 then
      record.materials[#record.materials + 1] = { id = itemID, count = tonumber(m.count) or 0 }
      count = count + 1
    end
  end
  c.contributions[#c.contributions + 1] = record
  while #c.contributions > S.CONTRIBUTION_LIMIT do table.remove(c.contributions, 1) end
  ns:Emit("COMMUNITY_UPDATED")
  ns:Debug(("anonymous performance sample recorded for %s (%ds)"):format(tostring(routeID), seconds))
end

function S:GetContributions()
  return self:GetCommunityDB().contributions
end

function S:GetLocalPerformance(routeID, routeVersion)
  local out = {
    sessions = 0, runs = 0, seconds = 0, kills = 0, xp = 0, loops = 0, fullLoops = 0,
    cash = 0, estimatedLootValue = 0, lastAt = 0, materials = {},
  }
  local seenMaterial = {}
  for _, r in ipairs(self:GetContributions()) do
    if r.routeID == routeID and (routeVersion == nil or r.routeVersion == routeVersion) then
      out.sessions = out.sessions + 1
      if r.fullLoop or (tonumber(r.completedLoops) or 0) > 0 then out.runs = out.runs + 1 end
      out.seconds = out.seconds + (tonumber(r.seconds) or 0)
      out.kills = out.kills + (tonumber(r.kills) or 0)
      out.xp = out.xp + (tonumber(r.xp) or 0)
      out.loops = out.loops + (tonumber(r.completedLoops) or 0)
      if r.fullLoop then out.fullLoops = out.fullLoops + 1 end
      out.cash = out.cash + (tonumber(r.cash) or 0)
      out.estimatedLootValue = out.estimatedLootValue + (tonumber(r.estimatedLootValue) or 0)
      out.lastAt = max(out.lastAt, tonumber(r.at) or 0)
      for _, m in ipairs(r.materials or {}) do
        local itemID, amount = tonumber(m.id), tonumber(m.count) or 0
        if itemID then
          local e = seenMaterial[itemID]
          if not e then e = { id = itemID, count = 0 }; seenMaterial[itemID] = e; out.materials[#out.materials + 1] = e end
          e.count = e.count + amount
        end
      end
    end
  end
  local hours = out.seconds / 3600
  out.gph = hours > 0 and (out.cash + out.estimatedLootValue) / hours or 0
  out.xph = hours > 0 and out.xp / hours or 0
  out.kph = hours > 0 and out.kills / hours or 0
  out.avgLoopSeconds = out.loops > 0 and out.seconds / out.loops or 0
  out.completionRate = out.sessions > 0 and out.runs / out.sessions or 0
  out.contributors = out.sessions > 0 and 1 or 0
  table.sort(out.materials, function(a, b) return (a.count or 0) > (b.count or 0) end)
  return out
end

function S:ContributionCount(onlyContributing)
  local n = 0
  for _, r in ipairs(self:GetContributions()) do
    if not onlyContributing or r.contributing then n = n + 1 end
  end
  return n
end

function S:ClearContributions()
  local c = self:GetCommunityDB()
  c.contributions = {}
  ns:Emit("COMMUNITY_UPDATED")
  return true
end

-- Withdrawing consent stops both future collection and the export of samples
-- collected earlier. The local samples stay visible to the player until they
-- choose to clear them.
function S:WithdrawContributions()
  for _, r in ipairs(self:GetContributions()) do r.contributing = false end
  ns:Emit("COMMUNITY_UPDATED")
  return true
end

local function contributionBlock(r)
  local out = {}
  local function add(k, v) out[#out + 1] = line(k, v) end
  add("contributor", r.contributor)
  add("run", r.id)
  add("route", r.routeID)
  add("routeVersion", r.routeVersion or 0)
  add("level", r.level or 1)
  add("map", r.map or 0)
  add("zone", r.zone or "")
  add("seconds", r.seconds or 0)
  add("loops", r.completedLoops or 0)
  add("fullLoop", r.fullLoop and 1 or 0)
  add("kills", r.kills or 0)
  add("xp", r.xp or 0)
  add("cash", r.cash or 0)
  add("vendor", r.vendor or 0)
  add("market", r.market or 0)
  add("loot", r.estimatedLootValue or 0)
  add("source", r.source or "saved")
  add("at", r.at or 0)
  add("interface", r.interface or S.INTERFACE)
  for _, m in ipairs(type(r.materials) == "table" and r.materials or {}) do
    if type(m) == "table" and tonumber(m.id) and #out < 80 then
      add("material", tostring(tonumber(m.id)) .. "|" .. tostring(tonumber(m.count) or 0))
    end
  end
  out[#out + 1] = "END"
  return table.concat(out, "\n")
end

function S:ExportContributions()
  if ns.db.settings.sharePerformanceCommunity ~= true then
    return nil, "Enable 'Allow my farming data to contribute to community statistics' first."
  end
  local blocks = { S.PERF_FORMAT .. " " .. tostring(S.PERF_VERSION) }
  local count, size = 0, #blocks[1]
  for _, r in ipairs(self:GetContributions()) do
    if r.contributing then
      local block = contributionBlock(r)
      if size + #block + 1 > S.MAX_TEXT then break end
      blocks[#blocks + 1] = block
      size = size + #block + 1
      count = count + 1
    end
  end
  if count == 0 then return nil, "There are no contributed farming runs to export yet." end
  local text = table.concat(blocks, "\n")
  if count < self:ContributionCount(true) then
    return text, count, true
  end
  return text, count
end

function S:Status()
  local c = self:GetCommunityDB()
  local routes = 0
  for _ in pairs(c.catalog) do routes = routes + 1 end
  return {
    routes = routes,
    contributions = #c.contributions,
    contributing = self:ContributionCount(true),
    token = self:ClaimContributorToken(),
    lastImportAt = c.lastImportAt,
  }
end
