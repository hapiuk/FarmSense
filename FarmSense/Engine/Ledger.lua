-- FarmSense: where every copper came from and went.
--
-- Each PLAYER_MONEY change is classified from what is open at the time
-- (merchant, mailbox, auction house, trainer, flight master, trade) or from a
-- coin pickup the loot tracker announced, then added to a per-character,
-- per-day ledger. Carried gold is sampled for the gold-over-time charts.
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local L = ns:Module("Ledger")

L.INCOME = {
  loot = "Looted coin", pickpocket = "Pickpocket coin", box = "Lockbox coin", quest = "Quest rewards", transfer = "Own-character transfers",
  vendor = "Vendor sales", auction = "Auction sales", mail = "Mail", trade = "Trade", other = "Other",
}
L.SPEND = {
  purchase = "Vendor purchases", repair = "Repairs", auction = "Auction house", training = "Training",
  flight = "Flights", mail = "Postage & COD", transfer = "Own-character transfers", trade = "Trade", other = "Other",
}
L.COLORS = {
  loot = { 0.95, 0.76, 0.30 }, pickpocket = { 0.62, 0.45, 0.95 }, box = { 0.75, 0.55, 0.95 },
  quest = { 0.95, 0.88, 0.45 }, vendor = { 0.40, 0.82, 0.55 }, auction = { 0.35, 0.70, 0.95 },
  mail = { 0.55, 0.62, 0.72 }, trade = { 0.80, 0.60, 0.40 }, other = { 0.50, 0.52, 0.58 },
  purchase = { 0.90, 0.45, 0.40 }, repair = { 0.85, 0.35, 0.35 }, training = { 0.85, 0.60, 0.30 },
  flight = { 0.60, 0.70, 0.85 },
}

L.open = {}      -- [context] = true while a frame is open
L.closedAt = {}  -- [context] = time it closed (late money events still count)
L.expect = {}    -- coin the loot tracker saw: { amount, source, at }
L.mailQ = {}     -- mail money being taken: { amount, kind, at } (Open All takes several)

-- Categories that move gold between your own characters: kept in the
-- ledger but left out of income and spending so they are not "earned".
L.NEUTRAL = { transfer = true }

local CONTEXTS = {
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
  MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
  AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
  TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
  TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
  QUEST_COMPLETE = { "quest", true }, QUEST_FINISHED = { "quest", false },
}

function L:Init()
  for ev, spec in pairs(CONTEXTS) do
    ns.Events:On(ev, function()
      L.open[spec[1]] = spec[2] or nil
      if not spec[2] then L.closedAt[spec[1]] = C.GetTime() end
    end)
  end
  ns.Events:On("QUEST_TURNED_IN", function() L.closedAt.quest = C.GetTime() end)
  ns.Events:On("PLAYER_MONEY", function() L:OnMoney() end)
  if hooksecurefunc then
    pcall(hooksecurefunc, "RepairAllItems", function() L.repairAt = C.GetTime() end)
    pcall(hooksecurefunc, "TakeTaxiNode", function() L.closedAt.taxi = C.GetTime() end)
    pcall(hooksecurefunc, "SendMail", function(to) L:OnSendMail(to) end)
  end
end

function L:OnLogin()
  self.last = C.Money()
  self:SampleGold(true)
  if not self.switchHooked then
    self.switchHooked = true
    ns.Events:Listen("CHAR_SWITCH", function() L:OnLogin() end)
  end
end

local function active(ctx)
  if L.open[ctx] then return true end
  local t = L.closedAt[ctx]
  return t and (C.GetTime() - t) <= 2
end

-- Called by the loot tracker when it sees a coin pickup.
function L:ExpectCoin(amount, source)
  self.expect[#self.expect + 1] = { amount = amount, source = source or "loot", at = C.GetTime() }
end

-- Called by Mail when money is taken from a mail ("auction", "transfer"
-- or "mail"). Queued: Open All takes several mails before the money lands.
function L:ExpectMail(amount, kind)
  self.mailQ[#self.mailQ + 1] = { amount = amount, kind = kind, at = C.GetTime() }
end

-- Gold sent to one of your own characters is a transfer, not spending.
function L:OnSendMail(to)
  local money = C.Num(C.Safe(GetSendMailMoney)) or 0
  if money > 0 and ns.Mail and ns.Mail:IsOwnChar(C.Plain(to, "string")) then
    self.sendTransfer = { amount = money, at = C.GetTime() }
  end
end

local function takeMail(delta, now)
  local q = L.mailQ
  for i = #q, 1, -1 do if now - q[i].at > 10 then table.remove(q, i) end end
  if delta <= 0 or #q == 0 then return nil end
  for i, m in ipairs(q) do
    if m.amount == delta then table.remove(q, i); return m.kind end
  end
  -- Several mails can land as one money change.
  local sum, kind = 0, q[1].kind
  for _, m in ipairs(q) do sum = sum + m.amount; if m.kind ~= kind then kind = nil end end
  if sum == delta then L.mailQ = {}; return kind or "mail" end
  return nil
end

function L:Classify(delta)
  local now = C.GetTime()
  -- Coin pickups first: they can land while a merchant is open (looting a
  -- corpse next to a vendor) and must still count as loot.
  for i = #self.expect, 1, -1 do
    local e = self.expect[i]
    if now - e.at > 3 then table.remove(self.expect, i)
    elseif delta > 0 and e.amount == delta then table.remove(self.expect, i); return e.source end
  end
  if delta > 0 and #self.expect > 0 and not (self.open.merchant or self.open.mail) then
    -- Several coin lines can merge into one money event (group split, AoE loot).
    local sum, src = 0, nil
    for _, e in ipairs(self.expect) do sum = sum + e.amount; src = src or e.source end
    if sum == delta then self.expect = {}; return src end
  end
  local mk = takeMail(delta, now)
  if mk then return mk end
  if active("mail") then
    local st = self.sendTransfer
    if st and delta < 0 and now - st.at <= 10 and -delta >= st.amount then self.sendTransfer = nil; return "transfer" end
    return "mail"
  end
  if active("merchant") then
    if delta > 0 then return "vendor" end
    if self.repairAt and now - self.repairAt <= 3 then return "repair" end
    return "purchase"
  end
  if active("auction") then return "auction" end
  if active("trainer") then return "training" end
  if active("taxi") then return "flight" end
  if active("trade") then return "trade" end
  if active("quest") and delta > 0 then return "quest" end
  return "other"
end

function L:OnMoney()
  local money = C.Money()
  local delta = money - (self.last or money)
  self.last = money
  if delta == 0 then return end
  local cat = self:Classify(delta)
  self:Add(ns.DB.key, cat, delta)
  self:SampleGold()
  ns.Events:Emit("MONEY", delta, cat)
end

function L:Add(key, cat, delta, t)
  local book = ns.db.ledger[key]
  if not book then book = {}; ns.db.ledger[key] = book end
  local day = U.day(t)
  local d = book[day]
  if not d then d = {}; book[day] = d end
  -- Income and spending are kept apart even within one category.
  local k = delta > 0 and cat or ("-" .. cat)
  d[k] = (d[k] or 0) + delta
end

function L:SampleGold(force)
  local key = ns.DB.key
  local list = ns.db.gold[key]
  if not list then list = {}; ns.db.gold[key] = list end
  local money, now = C.Money(), U.now()
  local last = list[#list]
  if not force and last and now - last[1] < 900 and math.abs(money - last[2]) < math.max(10000, last[2] * 0.02) then
    last[2] = money -- keep the newest value inside the 15 minute bucket
    return
  end
  if last and last[2] == money and now - last[1] < 6 * 3600 then return end
  list[#list + 1] = { now, money }
end

-- Sum the ledger: returns income[cat], spend[cat], byDay[day] = {in, out}.
function L:Summary(keys, from, to)
  local income, spend, byDay = {}, {}, {}
  local d0, d1 = U.day(from or 0), U.day(to or U.now())
  for key, book in pairs(ns.db.ledger) do
    if not keys or keys[key] then
      for day, cats in pairs(book) do
        if day >= d0 and day <= d1 then
          local row = byDay[day] or { inc = 0, out = 0, cats = {} }
          byDay[day] = row
          for k, v in pairs(cats) do
            -- Gold moved between your own characters is neither income nor spending.
            if not L.NEUTRAL[v > 0 and k or k:sub(2)] then
              if v > 0 then income[k] = (income[k] or 0) + v; row.inc = row.inc + v
              else local c = k:sub(2); spend[c] = (spend[c] or 0) - v; row.out = row.out - v end
              row.cats[k] = (row.cats[k] or 0) + v
            end
          end
        end
      end
    end
  end
  return income, spend, byDay
end
