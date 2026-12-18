-- fx rack page: the rack in signal order with meters and CPU, scenes, and
-- the mod's two settings. Shown in SYSTEM > MODS > fx and as the RACK
-- page of the fx host script; each gets an instance of its own from
-- Page.new.
--
--   E2        select a row
--   E3        the row's value: dry/wet of an insert, a level, a setting
--   K3        bypass an effect; load or save a rack
--   K1 + E2   move the effect within its chain
--   K1 + E3   on a slot: scroll through the effects; releasing K1 loads the
--             one shown. On a level: fine adjustment
--   K1 + K3   open the row: an effect's params, a send's or the input's routing
--   K2        back
--
-- In an opened row E2 selects a param, E3 changes it (K1 + E3 finely), K3
-- toggles a switch and K2 goes back to the rack.
--
-- The page is a second view of the same state as the params menu. It reads
-- the core's model and changes it through the core and the params, so the
-- two views and SC stay in step. The rack itself, dry/wet and bypass
-- work with no script loaded; rows that are params need a running script.

local core = require 'fx/lib/core'
local presets = require 'fx/lib/presets'
local Meter = require 'fx/lib/meter'

local Page = {}

local VISIBLE = 6
local ROW_Y, ROW_H = 17, 9
local NAME_X, VALUE_X = 24, 100
local METER_X, METER_TOP, METER_BOTTOM = 106, 12, 54
local METER_FLOOR = -48 -- dB at the bottom of a meter
local FINE = 1 / 20 -- of a normal step, as in the stock params menu
local NEEDS_SCRIPT = "needs a script, e.g. fx"

----------------------------------------------------------------------------
-- rows, the same for every instance

local rows = {}

local function slot_rows(chain_id)
  for _, c in ipairs(core.chains) do
    if c.id == chain_id then
      local short = c.id == "insert" and "ins" or c.id
      for i = 1, c.size do
        table.insert(rows, { kind = "slot", chain = c.id, index = i, size = c.size, label = short .. " " .. i })
      end
    end
  end
end

table.insert(rows, { kind = "param", label = "input", id = "fx_input_level",
  ids = { "fx_input_level", "fx_input_mode", "fx_softcut" } })
slot_rows("insert")
for _, s in ipairs(core.sends) do
  local prefix = "fx_send_" .. s
  local ids = { prefix .. "_level", prefix .. "_tap", prefix .. "_return", prefix .. "_dest" }
  for _, other in ipairs(core.sends) do
    if other ~= s then table.insert(ids, prefix .. "_to_" .. other) end
  end
  table.insert(rows, { kind = "param", label = "send " .. s, id = prefix .. "_level", ids = ids })
  slot_rows(s)
end
table.insert(rows, { kind = "param", label = "sidechain", id = "fx_key_source",
  ids = { "fx_key_source", "fx_key_gain" } })
do
  local ids = {}
  for i = 1, core.mods do table.insert(ids, "fx_mod_" .. i) end
  table.insert(rows, { kind = "param", label = "mod 1", id = ids[1], ids = ids })
end
table.insert(rows, { kind = "scene", label = "scene" })
table.insert(rows, { kind = "save", label = "save scene..." })
table.insert(rows, {
  kind = "setting", label = "keep rack",
  value = function() return core.settings.persist and "on" or "off" end,
  delta = function(d) core.set_persist(d > 0) end,
})
table.insert(rows, {
  kind = "setting", label = "fade",
  value = function() return string.format("%.2f s", core.settings.fade) end,
  delta = function(d) core.set_fade(core.settings.fade + d * 0.01) end,
})

local function find_row(label)
  for i, row in ipairs(rows) do
    if row.label == label then return i end
  end
end

local function occupant(row)
  return row.kind == "slot" and core.rack[row.chain][row.index] or nil
end

local function label_of(name)
  return name and core.units[name].label or "-"
end

local function step(d) return d > 0 and 1 or -1 end

----------------------------------------------------------------------------
-- params, which exist only while a script runs

local function has(id)
  return core.active and params.lookup[id] ~= nil
end

local function is_switch(id)
  local p = params:lookup_param(id)
  return p.t == params.tBINARY and p.behavior == "toggle"
end

-- Only continuous params can move by part of a step: a number or an option
-- would be left holding a fraction.
local function is_continuous(id)
  local t = params:lookup_param(id).t
  return t == params.tCONTROL or t == params.tTAPER
end

-- fine: show more digits. A control without a formatter is rounded to two
-- decimals, which hides most fine steps.
local function value_text(id, fine)
  if not has(id) then return "-" end
  if is_switch(id) then return params:get(id) > 0 and "on" or "off" end
  local p = params:lookup_param(id)
  if fine and p.t == params.tCONTROL and not p.formatter then
    return string.format("%.5g", p:get()) .. " " .. p.controlspec.units
  end
  return tostring(params:string(id))
end

-- The menu passes a long K1 press on only after a delay, but treats K1 as
-- held from the moment it goes down. _menu.alt is that state; it is not a
-- documented interface, so the page works without it, just less promptly.
local function menu_alt()
  return _menu ~= nil and _menu.alt == true
end

local function scene_index(list, name)
  for i, v in ipairs(list) do
    if v == name then return i end
  end
  return nil
end

--- A page instance.
-- @param host { redraw = function, exit = function (K2 on the rack list),
--   draw_title = function drawing the title line when nothing else is shown
--   there, or nil for the default "FX RACK" }
function Page.new(host)
  local P = {}
  local redraw_host = host.redraw
  local exit_host = host.exit or function() end

  local selected = find_row("ins 1")
  local alt = false     -- K1 held
  local candidate = nil -- index into choices while scrolling with K1 + E3
  local choices = {}    -- false (none), then unit names
  local detail = nil    -- the opened row: { title, ids, selected }; an entry of
                        -- ids is a param id or a { name, value(), delta(d), press() } row
  local scene = nil     -- the rack last loaded or saved here
  local scene_pick = nil
  local note = nil      -- a message in the title line until the next press or turn
  local modal = false   -- textentry has the screen
  local open = false

  local function held() return alt or menu_alt() end

  local function change(id, d, fine)
    if not has(id) then
      note = NEEDS_SCRIPT
    elseif is_switch(id) then
      params:set(id, d > 0 and 1 or 0)
    else
      params:delta(id, fine and is_continuous(id) and d * FINE or d)
    end
  end

  local function ask(heading, initial, callback)
    modal = true
    require('textentry').enter(function(text)
      modal = false
      if text and text ~= "" then callback(text) end
      redraw_host()
    end, initial or "", heading)
  end

  local function build_choices()
    choices = { false }
    local names = {}
    for _, name in ipairs(core.names) do table.insert(names, name) end
    table.sort(names, function(a, b) return core.units[a].label < core.units[b].label end)
    for _, name in ipairs(names) do table.insert(choices, name) end
  end

  local function choice_index(name)
    for i, v in ipairs(choices) do
      if v == (name or false) then return i end
    end
    return 1
  end

  -- how many copies of an effect the rack offers, as a row of an opened
  -- effect. A new copy can be placed at once; its params come with the next
  -- script start.
  local function copies_row(name)
    return {
      name = "copies",
      value = function() return tostring(core.instances(name)) end,
      delta = function(d)
        local before = core.instances(name)
        core.set_instances(name, before + step(d))
        if core.instances(name) ~= before then
          build_choices()
          note = "params at next script"
        end
      end,
    }
  end

  -- the effect's presets: E3 picks one, K3 loads it
  local function preset_rows(unit)
    local list = presets.list(unit)
    local loaded, pick = nil, nil
    local function shown() return pick and list[pick] or loaded end
    return {
      name = "preset",
      value = function()
        local name = shown()
        return (name or "-") .. ((pick and name ~= loaded) and " ?" or "")
      end,
      delta = function(d)
        if #list > 0 then
          pick = util.clamp((pick or scene_index(list, loaded) or 0) + step(d), 1, #list)
        end
      end,
      press = function()
        local name = shown()
        if name and presets.load(unit, name) then
          loaded, pick = name, nil
          note = "loaded " .. name
        end
      end,
    }, {
      name = "save preset...",
      value = function() return "" end,
      delta = function() end,
      press = function()
        ask("preset name", shown() or "", function(text)
          local name = presets.save(unit, text)
          if name then
            list = presets.list(unit)
            loaded, pick = name, nil
            note = "saved " .. name
          end
        end)
      end,
    }
  end

  --- Open a row: the list of its params that exist and are shown.
  local function open_detail(row)
    local title, ids = row.label, row.ids
    local extra = {}
    if row.kind == "slot" then
      local name = occupant(row)
      if not name then
        note = "empty slot"
        return
      end
      local unit = core.units[name]
      title = row.label .. " " .. unit.label
      ids = { unit.bypass_id }
      for _, id in ipairs(unit.param_ids or {}) do table.insert(ids, id) end
      local load_row, save_row = preset_rows(unit)
      extra = { load_row, save_row }
      if not unit.legacy and not unit.base then table.insert(extra, copies_row(name)) end
    end
    if not ids then return end
    local shown = {}
    for _, id in ipairs(ids) do
      if has(id) and params:visible(id) then table.insert(shown, id) end
    end
    if #shown == 0 then
      note = NEEDS_SCRIPT
    else
      for _, r in ipairs(extra) do table.insert(shown, r) end
      detail = { title = title, ids = shown, selected = 1 }
    end
  end

  --------------------------------------------------------------------------
  -- scenes. A scene holds every fx param: slots, order, sends, input and
  -- each effect's own values.

  local function scene_shown()
    local list = presets.scenes()
    return scene_pick and list[scene_pick] or scene
  end

  local function load_scene()
    local name = scene_shown()
    if not core.active then
      note = NEEDS_SCRIPT
    elseif name and presets.load_scene(name) then
      scene, scene_pick = name, nil
      note = "loaded " .. name
    end
  end

  local function save_scene()
    if not core.active then
      note = NEEDS_SCRIPT
      return
    end
    ask("scene name", scene_shown(), function(text)
      local name = presets.save_scene(text)
      if name then
        scene, scene_pick = name, nil
        note = "saved " .. name
        -- the scene row of the fx scenes params group
        if core.refresh_scenes then core.refresh_scenes(name) end
      end
    end)
  end

  --------------------------------------------------------------------------
  -- callbacks

  local function on_meter()
    if open and not modal then redraw_host() end
  end

  local function apply_candidate()
    local row = rows[selected]
    if candidate and row.kind == "slot" then
      local name = choices[candidate] or nil
      if name ~= occupant(row) then core.set_row(row.chain, row.index, name) end
    end
    candidate = nil
  end

  function P.init()
    open = true
    core.load_units_file()
    alt, candidate, detail, scene_pick, note, modal = false, nil, nil, nil, nil, false
    build_choices()
    Meter.subscribe(on_meter)
  end

  function P.deinit()
    open = false
    alt, candidate, detail = false, nil, nil
    Meter.unsubscribe(on_meter)
    core.save_settings()
  end

  --- Put the cursor on a row by its label. For scripts and tests.
  function P.select(label)
    selected = assert(find_row(label), "no row " .. label)
    candidate, scene_pick = nil, nil
  end

  local function detail_key(n, z)
    if z ~= 1 then return end
    if n == 2 then
      detail = nil
    elseif n == 3 then
      if held() then
        detail = nil
      else
        local id = detail.ids[detail.selected]
        if type(id) == "table" then
          if id.press then id.press() end
        elseif has(id) and is_switch(id) then
          params:set(id, 1 - params:get(id))
        end
      end
    end
  end

  function P.key(n, z)
    Meter.listen()
    -- not on release: the release of the very press that set the note would
    -- wipe it before it could be read
    if z == 1 then note = nil end
    if n == 1 then
      alt = z == 1
      if z == 0 then apply_candidate() end
    elseif detail then
      detail_key(n, z)
      if modal then return end
    elseif n == 2 and z == 1 then
      exit_host()
      return
    elseif n == 3 and z == 1 then
      local row = rows[selected]
      if held() then
        candidate = nil
        open_detail(row)
      elseif row.kind == "slot" then
        local name = occupant(row)
        if name then core.set_bypass(name, core.units[name].bypass == 0) end
      elseif row.kind == "scene" then
        load_scene()
      elseif row.kind == "save" then
        save_scene()
        return
      end
    end
    redraw_host()
  end

  local function list_enc(n, d)
    local row = rows[selected]
    if held() and row.kind == "slot" then
      if n == 2 and occupant(row) then
        local to = util.clamp(row.index + step(d), 1, row.size)
        if to ~= row.index then
          candidate = nil
          core.swap(row.chain, row.index, to)
          selected = selected + (to - row.index)
        end
      elseif n == 3 then
        candidate = candidate or choice_index(occupant(row))
        candidate = util.clamp(candidate + step(d), 1, #choices)
      end
    elseif n == 2 then
      candidate, scene_pick = nil, nil
      selected = util.clamp(selected + step(d), 1, #rows)
    elseif n == 3 then
      if row.kind == "setting" then
        row.delta(d)
      elseif row.kind == "param" then
        change(row.id, d, held())
      elseif row.kind == "scene" then
        local list = presets.scenes()
        if #list > 0 then
          scene_pick = util.clamp((scene_pick or scene_index(list, scene) or 0) + step(d), 1, #list)
        end
      elseif row.chain == "insert" and occupant(row) then
        local name = occupant(row)
        core.set_mix(name, core.units[name].mix + d * 0.01)
      end
    end
  end

  function P.enc(n, d)
    Meter.listen()
    note = nil
    if detail then
      if n == 2 then
        detail.selected = util.clamp(detail.selected + step(d), 1, #detail.ids)
      elseif n == 3 then
        local id = detail.ids[detail.selected]
        if type(id) == "table" then id.delta(d) else change(id, d, held()) end
      end
    else
      list_enc(n, d)
    end
    redraw_host()
  end

  --------------------------------------------------------------------------
  -- drawing

  local function draw_meters()
    local height = METER_BOTTOM - METER_TOP
    for i = 1, 4 do
      local x = METER_X + (i - 1) * 6
      local amp = Meter.level[i]
      local h = util.round(Meter.scale(amp, METER_FLOOR) * height)
      screen.level(1)
      screen.rect(x, METER_TOP, 3, height)
      screen.fill()
      if h > 0 then
        screen.level(amp >= 1 and 15 or 6)
        screen.rect(x, METER_BOTTOM - h, 3, h)
        screen.fill()
      end
      screen.level(3)
      screen.move(x + 2, 62)
      screen.text_center(({ "i", "a", "b", "o" })[i])
    end
  end

  local function window(count, cursor)
    return util.clamp(cursor - 2, 1, math.max(1, count - VISIBLE + 1))
  end

  local function draw_row(line, here, label, value, dim)
    local y = ROW_Y + (line - 1) * ROW_H
    screen.level(dim and (here and 6 or 2) or (here and 15 or 4))
    screen.move(0, y)
    screen.text(label)
    if value then
      screen.move(VALUE_X, y)
      screen.text_right(value)
    end
  end

  local function draw_slot(line, here, row)
    local y = ROW_Y + (line - 1) * ROW_H
    local name = occupant(row)
    local unit = name and core.units[name]
    local bypassed = unit and unit.bypass ~= 0
    screen.level(here and 15 or 4)
    screen.move(0, y)
    screen.text(row.label)
    local text = label_of(name)
    if here and candidate and (choices[candidate] or nil) ~= name then
      text = label_of(choices[candidate] or nil) .. " ?"
    end
    screen.level(bypassed and (here and 6 or 2) or (here and 15 or 4))
    screen.move(NAME_X, y)
    screen.text(string.sub(text, 1, 14))
    screen.move(VALUE_X, y)
    if bypassed then
      screen.text_right("byp")
    elseif unit and row.chain == "insert" then
      screen.text_right(util.round(unit.mix * 100))
    end
  end

  local function draw_list()
    local top = window(#rows, selected)
    for line = 1, math.min(VISIBLE, #rows) do
      local i = top + line - 1
      local row = rows[i]
      local here = i == selected
      if row.kind == "slot" then
        draw_slot(line, here, row)
      elseif row.kind == "param" then
        draw_row(line, here, row.label, value_text(row.id, here and held()), not has(row.id))
      elseif row.kind == "scene" then
        local name = scene_shown()
        local pending = here and scene_pick and name ~= scene
        draw_row(line, here, row.label, (name or "-") .. (pending and " ?" or ""), not core.active)
      elseif row.kind == "save" then
        draw_row(line, here, row.label, nil, not core.active)
      else
        draw_row(line, here, row.label, row.value())
      end
    end
  end

  local function draw_detail()
    local top = window(#detail.ids, detail.selected)
    for line = 1, math.min(VISIBLE, #detail.ids) do
      local i = top + line - 1
      local id = detail.ids[i]
      if type(id) == "table" then
        draw_row(line, i == detail.selected, id.name, string.sub(id.value(), 1, 12))
      else
        local name = has(id) and params:lookup_param(id).name or id
        local here = i == detail.selected
        draw_row(line, here, string.sub(name, 1, 13), string.sub(value_text(id, here and held()), 1, 9))
      end
    end
  end

  function P.redraw()
    screen.clear()
    local title, bright = "FX RACK", false
    if note then
      title, bright = note, true
    elseif detail then
      title, bright = held() and "E3 fine K3 back" or detail.title, true
    elseif held() then
      local kind = rows[selected].kind
      if kind == "slot" then
        title, bright = "E2 move E3 load K3 open", true
      elseif kind == "param" then
        title, bright = "E3 fine K3 open", true
      end
    end
    if bright or not host.draw_title then
      screen.level(bright and 15 or 4)
      screen.move(0, 7)
      screen.text(title)
    else
      host.draw_title()
    end
    if not bright then
      screen.level(4)
      screen.move(127, 7)
      screen.text_right(string.format("cpu %d/%d%%", util.round(Meter.cpu[1]), util.round(Meter.cpu[2])))
    end
    if detail then draw_detail() else draw_list() end
    draw_meters()
    screen.update()
  end

  return P
end

return Page
