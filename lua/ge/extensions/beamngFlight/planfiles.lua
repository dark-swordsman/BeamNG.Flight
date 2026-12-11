-- Flight plan files from other programs (#101: Little Navmap's .lnmpln, and GPX), read into our plan shape. A file the player saves in our plans folder
-- (nav.lua's PLANS_DIR) shows up in the PLANS catalog, the navigator's stored plans, next to our own JSON plans and
-- loads like one. The file itself is never changed. Its name must be lowercase (docs/QUIRKS.md, 2026-12-10).
--
-- What every reader returns (the shape a later source, like SimBrief #100, returns too):
--   { waypoints = { { kind, ident, name, lat, lon, elevFt (airports), altFt (planned altitude there) } },
--     cruiseFt = number or nil, notes = { 'what was left out, for the player' } }
-- kinds: 'airport', 'vor', 'ndb', 'fix' (a named waypoint / intersection), 'user'. Nothing reads altFt or cruiseFt
-- yet: they're kept for a vertical flight plan (#54).
--
-- Little Navmap (.lnmpln): XML, format and schema in docs/references/navigation.md ("Little Navmap"). Every waypoint
-- carries its own lat / lon, so no navigation database is needed. Procedures (SID, STAR, approach) are only named in
-- the file, their waypoints aren't in it ("procedure waypoints are never included"), and alternates aren't part of
-- the route: both are left out and listed in notes. LATER: load procedures once we have procedure data (#39).
--
-- GPX (.gpx), a stopgap (dark, 2026-12-10: an extra that may not stay once we have procedure data, #39): Little
-- Navmap's GPX export is the one format that includes the procedure waypoints, with positions (manual, "Flight Plan
-- Formats"), so a plan exported as GPX flies its SID / STAR / approach as plain waypoints: no altitude or speed
-- restrictions, holds, arcs or heading legs. Reads the first route (<rte> / <rtept lat lon><ele (m)><name><desc>)
-- of any GPX file; tracks (<trk>, a flown trail) aren't plans and are refused.

local M = {}

local slaxdom = require('libs/slaxml/slaxdom')   -- the game's own XML parser (lua/common/libs/slaxml)

local LNM_KIND = { AIRPORT = 'airport', VOR = 'vor', NDB = 'ndb', WAYPOINT = 'fix', USER = 'user', UNKNOWN = 'fix' }

-- the element children of an element named name (the DOM keeps text and comments in kids too)
local function children(el, name)
  local list = {}
  for _, k in ipairs(el and el.kids or {}) do
    if k.type == 'element' and (not name or k.name == name) then list[#list + 1] = k end
  end
  return list
end
local function child(el, name) return children(el, name)[1] end
local function text(el)
  if not el then return nil end
  local parts = {}
  for _, k in ipairs(el.kids or {}) do if k.type == 'text' then parts[#parts + 1] = k.value end end
  local s = table.concat(parts):gsub('^%s+', ''):gsub('%s+$', '')
  return s ~= '' and s or nil
end

local function parseLnm(xml)
  local ok, doc = pcall(slaxdom.dom, slaxdom, xml, { simple = false })
  if not ok or not doc or not doc.root then return nil, 'not readable as XML: ' .. tostring(doc) end
  if doc.root.name ~= 'LittleNavmap' then return nil, 'not a Little Navmap plan (root ' .. tostring(doc.root.name) .. ')' end
  local fp = child(doc.root, 'Flightplan')
  if not fp then return nil, 'no Flightplan in the file' end

  local out = { waypoints = {}, notes = {} }
  local header = child(fp, 'Header')
  out.cruiseFt = tonumber(text(child(header, 'CruisingAltF')) or text(child(header, 'CruisingAlt')))

  -- the schema allows more than one Waypoints block: take them in order
  for _, block in ipairs(children(fp, 'Waypoints')) do
    for _, w in ipairs(children(block, 'Waypoint')) do
      local ident, pos = text(child(w, 'Ident')), child(w, 'Pos')
      local lat, lon = pos and tonumber(pos.attr.Lat), pos and tonumber(pos.attr.Lon)
      if not (ident and lat and lon) or math.abs(lat) > 90 or math.abs(lon) > 180 then
        out.notes[#out.notes + 1] = 'skipped waypoint ' .. tostring(ident or #out.waypoints + 1) .. ' (no valid position)'
      else
        local kind = LNM_KIND[(text(child(w, 'Type')) or 'UNKNOWN'):upper()] or 'fix'
        local alt = pos and tonumber(pos.attr.Alt)
        out.waypoints[#out.waypoints + 1] = { kind = kind, ident = ident, name = text(child(w, 'Name')) or ident,
          lat = lat, lon = lon, elevFt = kind == 'airport' and alt or nil, altFt = kind ~= 'airport' and alt or nil }
      end
    end
  end

  -- (one short note each: they end up in the MFD's message line)
  local procs, left = child(fp, 'Procedures'), {}
  for _, tag in ipairs({ 'SID', 'STAR', 'Approach' }) do
    local p = child(procs, tag)
    if p then left[#left + 1] = (tag == 'Approach' and 'approach' or tag) .. ' ' .. (text(child(p, 'ARINC')) or text(child(p, 'Name')) or '?') end
  end
  if #left > 0 then out.notes[#out.notes + 1] = table.concat(left, ', ') .. ' not loaded (no procedure data yet)' end
  local alts = {}
  for _, block in ipairs(children(fp, 'Alternates')) do
    for _, a in ipairs(children(block, 'Alternate')) do alts[#alts + 1] = text(child(a, 'Ident')) or '?' end
  end
  if #alts > 0 then out.notes[#out.notes + 1] = 'alternates ' .. table.concat(alts, ' ') .. ' not loaded' end

  if #out.waypoints == 0 then return nil, 'no waypoints in the file' end
  return out
end

local GPX_KIND = { Airport = 'airport', VOR = 'vor', NDB = 'ndb', Intersection = 'fix', Waypoint = 'fix', User = 'user' }
local M_TO_FT = 1 / 0.3048

local function parseGpx(xml)
  local ok, doc = pcall(slaxdom.dom, slaxdom, xml, { simple = false })
  if not ok or not doc or not doc.root then return nil, 'not readable as XML: ' .. tostring(doc) end
  if doc.root.name ~= 'gpx' then return nil, 'not a GPX file (root ' .. tostring(doc.root.name) .. ')' end
  local rte = child(doc.root, 'rte')
  if not rte then return nil, 'no route in the file (a GPX track is a flown trail, not a plan)' end

  local out = { waypoints = {}, notes = {} }
  -- Little Navmap puts the cruise altitude in the route's description: "... at 32500 ft, IFR"
  out.cruiseFt = tonumber((text(child(rte, 'desc')) or ''):match(' at (%d+) ft'))
  for _, p in ipairs(children(rte, 'rtept')) do
    local lat, lon = tonumber(p.attr.lat), tonumber(p.attr.lon)
    local ident = text(child(p, 'name'))
    if not (lat and lon) or math.abs(lat) > 90 or math.abs(lon) > 180 then
      out.notes[#out.notes + 1] = 'skipped point ' .. tostring(ident or #out.waypoints + 1) .. ' (no valid position)'
    else
      local kind = GPX_KIND[text(child(p, 'desc')) or ''] or 'fix'
      local ele = tonumber(text(child(p, 'ele')))
      local ft = ele and ele * M_TO_FT
      ident = ident or string.format('WPT%02d', #out.waypoints + 1)
      out.waypoints[#out.waypoints + 1] = { kind = kind, ident = ident, name = ident, lat = lat, lon = lon,
        elevFt = kind == 'airport' and ft or nil, altFt = kind ~= 'airport' and ft or nil }
    end
  end
  if #out.waypoints == 0 then return nil, 'no route points in the file' end
  out.notes[#out.notes + 1] = 'procedures (if any) flown as plain waypoints, without restrictions'
  return out
end

-- the formats we read, by file extension (lowercase); each takes the file's text and returns the shape above, or
-- nil and why not
M.formats = {
  lnmpln = { label = 'LNM', parse = parseLnm },
  gpx = { label = 'GPX', parse = parseGpx },   -- (a stopgap: see the top)
}

-- a file's extension, if it's one we read
function M.formatOf(path)
  local ext = tostring(path):match('%.([%w]+)$')
  ext = ext and ext:lower()
  return M.formats[ext] and ext or nil
end

-- read and parse one plan file (a path in the game's file system): the shape above, or nil and why not
function M.read(path)
  local ext = M.formatOf(path)
  if not ext then return nil, 'not a plan file we read' end
  local ok, xml = pcall(readFile, path)
  if not ok or type(xml) ~= 'string' then return nil, 'could not read the file' end
  local pok, r, err = pcall(M.formats[ext].parse, xml)
  if not pok then return nil, 'parse error: ' .. tostring(r) end
  return r, err
end

return M
