-- Rack meters and CPU, shared by every view that shows them: the rack page
-- in the mods menu and the fx host script.
--
-- SC sends /fx/meter in a b out cpuAvg cpuPeak to matron while metering is
-- on (/fx/meter 1). It is on while anyone is subscribed. The readings arrive
-- through osc.event, which is one slot owned by the running script: the
-- meter puts its handler there while it has subscribers, passes everything
-- else to the handler it found, and gives the slot back at the end.

local core = require 'fx/lib/core'

local Meter = {
  level = { 0, 0, 0, 0 }, -- peak 0..1: rack input, send a, send b, rack output
  cpu = { 0, 0 },         -- SuperCollider's average and peak CPU, percent
}

local handlers = {}    -- other OSC paths a host view wants, path -> function(args)
local subscribers = {} -- function -> true, each called after a reading
local previous         -- the script's osc.event, if it has one

local function on_osc(path, args, from)
  if path == "/fx/meter" then
    for i = 1, 4 do Meter.level[i] = tonumber(args[i]) or 0 end
    Meter.cpu[1], Meter.cpu[2] = tonumber(args[5]) or 0, tonumber(args[6]) or 0
    for fn in pairs(subscribers) do fn() end
  elseif handlers[path] then
    handlers[path](args)
  elseif previous then
    previous(path, args, from)
  end
end

--- Pass messages on `path` to fn(args) while the meters have a subscriber;
-- nil takes it away. For the fx host script, whose tape reports from SC.
function Meter.handle(path, fn) handlers[path] = fn end

--- Make sure the handler is in osc.event: a script may have put its own
-- there since. Cheap; views call it on every input.
function Meter.listen()
  if next(subscribers) ~= nil and osc.event ~= on_osc then
    previous = osc.event
    osc.event = on_osc
  end
end

local function unlisten()
  if osc.event == on_osc then osc.event = previous end
  previous = nil
end

--- Call fn after each reading. The first subscriber starts the meters.
function Meter.subscribe(fn)
  local first = next(subscribers) == nil
  subscribers[fn] = true
  Meter.listen()
  if first then osc.send(core.SC, "/fx/meter", { 1 }) end
end

--- The last one to leave stops the meters and gives osc.event back.
function Meter.unsubscribe(fn)
  if not subscribers[fn] then return end
  subscribers[fn] = nil
  if next(subscribers) == nil then
    osc.send(core.SC, "/fx/meter", { 0 })
    unlisten()
    for i = 1, 4 do Meter.level[i] = 0 end
  end
end

--- A level in dB on a scale from `floor` to 0, as 0..1.
function Meter.scale(amp, floor)
  local db = amp > 0 and 20 * math.log(amp, 10) or floor
  return util.clamp((db - floor) / -floor, 0, 1)
end

return Meter
