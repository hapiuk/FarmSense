-- FarmSense: one-time conversion of 3.x saved data (schema <= 4) into the
-- 4.0 layout. The old data is kept under FarmSenseDB.v1 for 60 days so
-- nothing is lost if a conversion step misses something.
local ADDON, ns = ...
local U = ns.Util
local Mig = ns:Module("Migrate")

local function t(v) return type(v) == "table" and v or {} end
local function n(v) return tonumber(v) end

function Mig:FromV1(old)
  local new = ns.DB.Fresh()
  local realm = ns.Compat.Realm()
  local report = { sessions = 0, farms = 0, mobs = 0, nodes = 0, prices = 0, chars = 0 }

  -- Characters: 3.x keyed them "name-realm" lower-cased (realm was often
  -- empty on Forever). New keys are "Name-Realm".
  local keymap = {}
  for oldKey, c in pairs(t(old.characters)) do
    if type(c) == "table" and type(c.name) == "string" then
      local key = c.name .. "-" .. ((c.realm and c.realm ~= "") and c.realm or realm)
      keymap[oldKey] = key
      new.chars[key] = {
        key = key, name = c.name, realm = (c.realm and c.realm ~= "") and c.realm or realm,
        class = c.classToken, className = c.className, faction = c.faction,
        level = n(c.level), gold = n(c.gold), zone = c.zone,
        firstSeen = n(c.firstSeen), lastSeen = n(c.lastSeen),
        bags = {}, bank = {}, professions = {},
      }
      for _, p in ipairs(t(c.professions)) do
        if type(p) == "table" and p.name then
          table.insert(new.chars[key].professions, { name = p.name, rank = n(p.rank) or 0, max = n(p.maxRank) or 0 })
        end
      end
      report.chars = report.chars + 1
    end
  end
  local function key(oldKey) return keymap[oldKey] or (type(oldKey) == "string" and oldKey) or "Unknown-" .. realm end

  -- Saved farms (ids kept so session links survive).
  local favs = t(old.favoriteFarms)
  for id, f in pairs(t(old.savedFarms)) do
    if type(f) == "table" and type(f.route) == "table" and n(f.map) then
      local pts = {}
      for _, p in ipairs(f.route) do
        if n(p.x) and n(p.y) then
          local q = { x = U.round(p.x / 100, 4), y = U.round(p.y / 100, 4) }
          if n(p.map) and p.map ~= f.map then q.map = p.map end
          pts[#pts + 1] = q
        end
      end
      if #pts >= 2 then
        local share
        if type(f.community) == "table" and f.community.routeID then
          share = { id = tostring(f.community.routeID), version = n(f.community.version) or 1,
                    author = f.community.author, imported = true }
        end
        new.farms[id] = {
          id = id, name = tostring(f.name or "Farm"), kind = f.recorded and "recorded" or (share and "imported" or "built"),
          map = f.map, zone = f.zone, points = pts, loop = true, created = n(f.savedAt) or U.now(), updated = n(f.savedAt) or U.now(),
          notes = (type(f.notes) == "string" and f.notes ~= "Added from the Routes tab.") and f.notes or nil,
          fav = favs[id] and true or nil, levelMin = n(f.levelMin), levelMax = n(f.levelMax), share = share,
        }
        report.farms = report.farms + 1
      end
    end
  end

  -- Sessions.
  for _, h in ipairs(t(old.history)) do
    local sec = n(h.seconds) or 0
    if type(h) == "table" and sec > 0 and n(h.startedAt) then
      local items = {}
      for _, m in ipairs(t(h.materials)) do if n(m.id) and n(m.count) then items[m.id] = m.count end end
      new.sessions[#new.sessions + 1] = {
        id = tostring(h.id or U.id()), kind = "farm", char = key(h.charKey),
        farm = new.farms[h.farmID] and h.farmID or nil, name = h.farmName, map = n(h.map), zone = h.zone or "",
        start = h.startedAt, stop = n(h.endedAt) or (h.startedAt + sec), sec = sec,
        cLoot = n(h.coinLoot) or 0, cPP = 0, cBox = 0, items = items, src = {},
        value = n(h.best) or 0, vLoot = n(h.best) or 0, kills = n(h.kills) or 0, mobs = {},
        xp = n(h.xp) or 0, xpKill = 0, levels = n(h.levels) or 0, ppA = 0, ppS = 0, nodes = {},
        loots = n(h.loots) or 0, loops = n(h.completedLoops) or 0, migrated = true,
      }
      report.sessions = report.sessions + 1
    end
  end
  table.sort(new.sessions, function(a, b) return a.start < b.start end)

  -- Mobs: kills, loot windows, drops and kill places.
  local obs = t(old.observed)
  for id, m in pairs(t(obs.mobs)) do
    if type(m) == "table" and n(id) then
      local loots = n(m.loots) or 0
      local rec = { name = m.name, kills = n(m.kills) or 0, loots = loots, coin = 0, drops = {},
                    xp = n(m.xpTotal) or 0, xpN = n(m.xpSamples) or 0, lmin = n(m.levelMin), lmax = n(m.levelMax),
                    places = {}, last = n(m.lastAt) }
      for item, c in pairs(t(m.items)) do
        if n(item) and n(c) then rec.drops[n(item)] = { n = n(c), w = math.min(n(c), math.max(loots, 1)) } end
      end
      for map, list in pairs(t(m.points)) do
        local p = { n = 0, pts = {} }
        for _, pt in ipairs(t(list)) do
          if n(pt.x) and n(pt.y) and #p.pts < 40 then p.pts[#p.pts + 1] = { U.round(pt.x / 100, 4), U.round(pt.y / 100, 4) } end
          p.n = p.n + 1
        end
        if p.n > 0 then rec.places[n(map) or map] = p end
      end
      new.mobs[id] = rec
      report.mobs = report.mobs + 1
    end
  end

  -- Lifetime looted items.
  for id, l in pairs(t(obs.loot)) do
    if n(id) and type(l) == "table" and n(l.count) then
      new.items[id] = { n = l.count, src = { mob = l.count }, first = n(l.firstAt), last = n(l.lastAt), name = l.name }
    end
  end

  -- Gathering nodes (grouped by node name) and skinning (onto the mob).
  local g = t(old.gathering)
  for _, node in pairs(t(g.nodes)) do
    if type(node) == "table" and node.name and n(node.map) then
      local rec = new.nodes[node.name]
      if not rec then rec = { kind = node.kind, n = 0, drops = {}, places = {} }; new.nodes[node.name] = rec end
      local count = n(node.count) or 1
      rec.n = rec.n + count
      U.addAll(rec.drops, t(node.items))
      local p = rec.places[node.map] or { n = 0, pts = {} }
      p.n = p.n + count
      if #p.pts < 60 and n(node.x) then p.pts[#p.pts + 1] = { U.round(node.x / 100, 4), U.round(node.y / 100, 4) } end
      rec.places[node.map] = p
      rec.last = math.max(rec.last or 0, n(node.lastAt) or 0)
      report.nodes = report.nodes + 1
    end
  end
  for _, s in pairs(t(g.skins)) do
    if type(s) == "table" and n(s.npcID) then
      local m = new.mobs[s.npcID]
      if not m then m = { name = s.name, kills = 0, loots = 0, coin = 0, drops = {}, xp = 0, xpN = 0, places = {} }; new.mobs[s.npcID] = m end
      m.skin = m.skin or { n = 0, drops = {} }
      m.skin.n = m.skin.n + (n(s.count) or 1)
      for item, c in pairs(t(s.items)) do
        local id = n(item)
        if id and n(c) then
          local d = m.skin.drops[id] or { n = 0, w = 0 }
          d.n, d.w = d.n + n(c), d.w + 1
          m.skin.drops[id] = d
        end
      end
    end
  end

  -- Price history: one point per item per scan day.
  for id, list in pairs(t(old.priceHistory)) do
    if n(id) and type(list) == "table" then
      local p = { d = {} }
      for _, s in ipairs(list) do
        if n(s.at) and n(s.price) and s.price > 0 then
          local day = U.day(s.at) - math.floor(n(s.ageDays) or 0)
          p.d[day] = s.price
          if not p.lastDay or day >= p.lastDay then p.lastDay, p.last = day, s.price end
        end
      end
      if p.last then new.prices[id] = p; report.prices = report.prices + 1 end
    end
  end

  -- Gold samples and the mail/vendor ledger.
  for _, s in ipairs(t(old.purseHistory)) do
    if n(s.at) and n(s.gold) then
      local k = key(s.charKey)
      new.gold[k] = new.gold[k] or {}
      table.insert(new.gold[k], { s.at, s.gold })
    end
  end
  for _, list in pairs(new.gold) do table.sort(list, function(a, b) return a[1] < b[1] end) end
  local function ledger(k, cat, amount, at)
    local book = new.ledger[k] or {}
    new.ledger[k] = book
    local day = U.day(at)
    book[day] = book[day] or {}
    local slot = amount > 0 and cat or ("-" .. cat)
    book[day][slot] = (book[day][slot] or 0) + amount
  end
  for _, m in ipairs(t(old.mailGold)) do
    if n(m.at) and n(m.amount) and m.amount ~= 0 then ledger(key(m.charKey), "mail", m.amount, m.at) end
  end
  for _, v in ipairs(t(old.vendorGold)) do
    if n(v.at) and n(v.amount) and v.amount ~= 0 then ledger(key(v.charKey), v.amount > 0 and "vendor" or "purchase", v.amount, v.at) end
  end

  -- Settings worth keeping.
  local s = t(old.settings)
  if type(s.hudPos) == "table" and s.hudPos.point then new.settings.hudPos = s.hudPos end
  if s.showHUD == false then new.settings.hudShow = false end
  if s.hudCollapsed == true then new.settings.hudCompact = true end
  if n(s.ahCutPercent) then new.settings.ahCut = s.ahCutPercent end
  new.settings.minimap = { hide = s.minimapButton == false, minimapPos = n(s.minimapPos) or 200 }

  -- Backup of what matters from 3.x (debug paths, caches and generated
  -- suggestions are dropped).
  new.v1 = {
    migratedAt = U.now(), fromSchema = n(old.schema) or 0, report = report,
    settings = old.settings, characters = old.characters, savedFarms = old.savedFarms, history = old.history,
    observed = old.observed, gathering = old.gathering, priceHistory = old.priceHistory,
    purseHistory = old.purseHistory, mailGold = old.mailGold, vendorGold = old.vendorGold,
    favoriteFarms = old.favoriteFarms,
  }
  new.meta.migratedFrom = "3.x"
  new.meta.migrationReport = report
  ns.migrated = report
  return new
end
