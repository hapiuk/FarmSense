-- FarmSense: small chart widgets drawn with plain textures and line objects.
local ADDON, ns = ...
local U, W = ns.Util, ns.Widgets
local Ch = ns:Module("Charts")

local function grid(f, n)
  f.grid = f.grid or {}
  for i = 1, n do
    local t = f.grid[i]
    if not t then t = f.plot:CreateTexture(nil, "BACKGROUND", nil, 1); W.Solid(t, { 1, 1, 1, 0.05 }); f.grid[i] = t end
    t:ClearAllPoints()
    t:SetPoint("LEFT", f.plot, "BOTTOMLEFT", 0, (i - 1) / (n - 1) * f.plot:GetHeight())
    t:SetPoint("RIGHT", f.plot, "BOTTOMRIGHT", 0, (i - 1) / (n - 1) * f.plot:GetHeight())
    t:SetHeight(1)
    t:Show()
  end
end

local function frame(parent, w, h, title)
  local f = W.Panel(parent, w, h, W.C.panel, W.C.border)
  f.title = W.Label(f, title or "", 11, W.C.dim, "title")
  f.title:SetPoint("TOPLEFT", 10, -8)
  f.note = W.Label(f, "", 11, W.C.muted)
  f.note:SetPoint("TOPRIGHT", -10, -8)
  f.note:SetJustifyH("RIGHT")
  f.plot = CreateFrame("Frame", nil, f)
  f.plot:SetPoint("TOPLEFT", 10, -28)
  f.plot:SetPoint("BOTTOMRIGHT", -10, 20)
  f.maxLabel = W.Label(f, "", 10, W.C.muted, "num")
  f.maxLabel:SetPoint("BOTTOMLEFT", f.plot, "TOPLEFT", 0, 1)
  f.xl = W.Label(f, "", 10, W.C.muted)
  f.xl:SetPoint("TOPLEFT", f.plot, "BOTTOMLEFT", 0, -4)
  f.xr = W.Label(f, "", 10, W.C.muted)
  f.xr:SetPoint("TOPRIGHT", f.plot, "BOTTOMRIGHT", 0, -4)
  f.xr:SetJustifyH("RIGHT")
  f.empty = W.Label(f, "No data for this period yet.", 12, W.C.muted)
  f.empty:SetPoint("CENTER", f.plot, "CENTER")
  return f
end

-- Stacked bar chart.
-- data = { { label = "12 Dec", stacks = { {value, color, name}, ... }, tip = {lines} }, ... }
-- opts = { fmt = fn(v) -> text }
function Ch:Bars(parent, w, h, title)
  local f = frame(parent, w, h, title)
  f.cols = {}
  function f:SetData(data, opts)
    opts = opts or {}
    local fmt = opts.fmt or function(v) return U.number(v) end
    local n = #data
    local max = 0
    for _, d in ipairs(data) do
      local s = 0
      for _, st in ipairs(d.stacks) do s = s + math.max(0, st[1] or 0) end
      d._sum = s
      max = math.max(max, s)
    end
    local pw, ph = self.plot:GetWidth() or (w - 20), self.plot:GetHeight() or (h - 48)
    grid(self, 4)
    self.empty:SetShown(max <= 0)
    self.maxLabel:SetText(max > 0 and fmt(max) or "")
    local gap = n > 40 and 1 or 2
    local bw = n > 0 and math.max(1, (pw - gap * (n - 1)) / n) or 0
    for i, d in ipairs(data) do
      local col = self.cols[i]
      if not col then
        col = CreateFrame("Frame", nil, self.plot)
        col.segs = {}
        col.hl = col:CreateTexture(nil, "BACKGROUND")
        col.hl:SetAllPoints(col)
        W.Solid(col.hl, { 1, 1, 1, 0.06 })
        col.hl:Hide()
        col:EnableMouse(true)
        col:SetScript("OnEnter", function(c)
          c.hl:Show()
          local lines = {}
          for _, st in ipairs(c.data.stacks) do
            if (st[1] or 0) ~= 0 then lines[#lines + 1] = { st[3] or "", c.fmt(st[1]) } end
          end
          if #c.data.stacks > 1 then lines[#lines + 1] = { "|cffffffffTotal|r", c.fmt(c.data._sum) } end
          for _, l in ipairs(c.data.tip or {}) do lines[#lines + 1] = l end
          W.Tip(c, c.data.label, lines)
        end)
        col:SetScript("OnLeave", function(c) c.hl:Hide(); W.HideTip() end)
        self.cols[i] = col
      end
      col.data, col.fmt = d, fmt
      col:ClearAllPoints()
      col:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", (i - 1) * (bw + gap), 0)
      col:SetSize(bw, ph)
      local y = 0
      for si, st in ipairs(d.stacks) do
        local t = col.segs[si]
        if not t then t = col:CreateTexture(nil, "ARTWORK"); col.segs[si] = t end
        local hh = max > 0 and math.max(0, st[1] or 0) / max * ph or 0
        t:ClearAllPoints()
        t:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 0, y)
        t:SetSize(bw, math.max(0.01, hh))
        W.Solid(t, st[2] or W.C.accent, 0.9)
        t:SetShown(hh > 0.5)
        y = y + hh
      end
      for si = #d.stacks + 1, #col.segs do col.segs[si]:Hide() end
      col:Show()
    end
    for i = n + 1, #self.cols do self.cols[i]:Hide() end
    self.xl:SetText(data[1] and data[1].label or "")
    self.xr:SetText(data[n] and n > 1 and data[n].label or "")
  end
  return f
end

-- Line chart. points = { {x, y, label}, ... } with x ascending.
function Ch:Line(parent, w, h, title)
  local f = frame(parent, w, h, title)
  f.segs, f.dots = {}, {}
  f.minLabel = W.Label(f, "", 10, W.C.muted, "num")
  f.minLabel:SetPoint("BOTTOMLEFT", f.plot, "BOTTOMLEFT", 2, 2)
  f.marker = f.plot:CreateTexture(nil, "OVERLAY")
  f.marker:SetSize(6, 6)
  W.Solid(f.marker, W.C.text)
  f.marker:Hide()
  f.plot:EnableMouse(true)
  local useLines = f.plot.CreateLine ~= nil
  function f:SetData(points, opts)
    opts = opts or {}
    self.points, self.opts = points, opts
    local fmt = opts.fmt or function(v) return U.number(v) end
    local color = opts.color or W.C.teal
    local n = #points
    local pw, ph = self.plot:GetWidth() or (w - 20), self.plot:GetHeight() or (h - 48)
    grid(self, 4)
    self.empty:SetShown(n < 2)
    for _, s in ipairs(self.segs) do s:Hide() end
    for _, d in ipairs(self.dots) do d:Hide() end
    if n < 2 then self.maxLabel:SetText(""); self.minLabel:SetText(""); self.xl:SetText(""); self.xr:SetText(""); return end
    local lo, hi = math.huge, -math.huge
    for _, p in ipairs(points) do lo, hi = math.min(lo, p[2]), math.max(hi, p[2]) end
    if opts.zero then lo = math.min(lo, 0) end
    if hi == lo then hi, lo = hi + 1, lo - 1 end
    local pad = (hi - lo) * 0.08
    hi, lo = hi + pad, opts.zero and lo or (lo - pad)
    local x0, x1 = points[1][1], points[n][1]
    if x1 == x0 then x1 = x0 + 1 end
    self.proj = function(p) return (p[1] - x0) / (x1 - x0) * pw, (p[2] - lo) / (hi - lo) * ph end
    self.maxLabel:SetText(fmt(hi))
    self.minLabel:SetText(fmt(lo))
    self.xl:SetText(points[1][3] or "")
    self.xr:SetText(points[n][3] or "")
    local prevx, prevy
    for i, p in ipairs(points) do
      local x, y = self.proj(p)
      if prevx then
        local s = self.segs[i - 1]
        if useLines then
          if not s then s = self.plot:CreateLine(nil, "ARTWORK"); s:SetThickness(2); self.segs[i - 1] = s end
          s:SetStartPoint("BOTTOMLEFT", self.plot, prevx, prevy)
          s:SetEndPoint("BOTTOMLEFT", self.plot, x, y)
          s:SetColorTexture(color[1], color[2], color[3], 0.95)
        else
          if not s then s = self.plot:CreateTexture(nil, "ARTWORK"); self.segs[i - 1] = s end
          s:ClearAllPoints()
          s:SetPoint("CENTER", self.plot, "BOTTOMLEFT", x, y)
          s:SetSize(2, 2)
          W.Solid(s, color)
        end
        s:Show()
      end
      if n <= 60 then
        local d = self.dots[i]
        if not d then d = self.plot:CreateTexture(nil, "OVERLAY"); d:SetSize(3, 3); self.dots[i] = d end
        d:ClearAllPoints()
        d:SetPoint("CENTER", self.plot, "BOTTOMLEFT", x, y)
        W.Solid(d, color)
        d:Show()
      end
      prevx, prevy = x, y
    end
  end
  f.plot:SetScript("OnUpdate", function(plot)
    if not plot:IsMouseOver() or not f.points or #f.points < 2 then
      if f.hovering then f.hovering = nil; f.marker:Hide(); W.HideTip() end
      return
    end
    local cx = GetCursorPosition() / (plot:GetEffectiveScale() or 1) - (plot:GetLeft() or 0)
    local best, bi = nil, nil
    for i, p in ipairs(f.points) do
      local x = f.proj(p)
      local d = math.abs(x - cx)
      if not best or d < best then best, bi = d, i end
    end
    if bi and bi ~= f.hovering then
      f.hovering = bi
      local p = f.points[bi]
      local x, y = f.proj(p)
      f.marker:ClearAllPoints()
      f.marker:SetPoint("CENTER", plot, "BOTTOMLEFT", x, y)
      f.marker:Show()
      local fmt = f.opts.fmt or function(v) return U.number(v) end
      local lines = { { f.opts.yName or "Value", fmt(p[2]) } }
      for _, l in ipairs(p[4] or {}) do lines[#lines + 1] = l end
      W.Tip(plot, p[3] or "", lines, "ANCHOR_CURSOR")
    end
  end)
  return f
end

-- Horizontal share bar: parts = { {value, color, name}, ... }
function Ch:ShareBar(parent, w, h)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h or 10)
  f.parts = {}
  W.Box(f, { 1, 1, 1, 0.05 })
  function f:SetData(parts, fmt)
    local total = 0
    for _, p in ipairs(parts) do total = total + math.max(0, p[1]) end
    local x = 0
    local width = self:GetWidth() or w
    for i, p in ipairs(parts) do
      local seg = self.parts[i]
      if not seg then
        seg = CreateFrame("Frame", nil, self)
        seg.tex = seg:CreateTexture(nil, "ARTWORK")
        seg.tex:SetAllPoints(seg)
        seg:EnableMouse(true)
        seg:SetScript("OnEnter", function(s)
          W.Tip(s, s.p[3] or "", { { "Amount", (s.fmt or U.money)(s.p[1]) }, { "Share", U.pct(s.share) } })
        end)
        seg:SetScript("OnLeave", W.HideTip)
        self.parts[i] = seg
      end
      local sw = total > 0 and math.max(0, p[1]) / total * width or 0
      seg:ClearAllPoints()
      seg:SetPoint("TOPLEFT", self, "TOPLEFT", x, 0)
      seg:SetSize(math.max(0.01, sw), h or 10)
      W.Solid(seg.tex, p[2] or W.C.accent)
      seg.p, seg.share, seg.fmt = p, total > 0 and p[1] / total or 0, fmt
      seg:SetShown(sw >= 1)
      x = x + sw
    end
    for i = #parts + 1, #self.parts do self.parts[i]:Hide() end
  end
  return f
end

-- Tiny sparkline (no axes), for table rows and cards.
function Ch:Spark(parent, w, h, color)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  f.segs = {}
  function f:SetData(values)
    for _, s in ipairs(self.segs) do s:Hide() end
    if #values < 2 or not f.CreateLine then return end
    local lo, hi = math.huge, -math.huge
    for _, v in ipairs(values) do lo, hi = math.min(lo, v), math.max(hi, v) end
    if hi == lo then hi = lo + 1 end
    local c = color or W.C.teal
    for i = 2, #values do
      local s = self.segs[i - 1]
      if not s then s = self:CreateLine(nil, "ARTWORK"); s:SetThickness(1.5); self.segs[i - 1] = s end
      s:SetStartPoint("BOTTOMLEFT", self, (i - 2) / (#values - 1) * w, (values[i - 1] - lo) / (hi - lo) * h)
      s:SetEndPoint("BOTTOMLEFT", self, (i - 1) / (#values - 1) * w, (values[i] - lo) / (hi - lo) * h)
      s:SetColorTexture(c[1], c[2], c[3], 0.9)
      s:Show()
    end
  end
  return f
end
