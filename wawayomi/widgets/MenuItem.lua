local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local FrameContainer = require("ui/widget/container/framecontainer")
local UIManager = require("ui/uimanager")
local ffiUtil = require("ffi/util")
local Font = require("ui/font")
local Screen = Device.screen

local MenuItem = InputContainer:extend {
  font = "smallinfofont",
  infont = "infont",
  linesize = Size.line.medium,
  single_line = true,
  multilines_forced = false,
  multilines_show_more_text = false,
  align_baselines = false,
  with_dots = false,
}

function MenuItem:init()
  local text = tostring(self.text or "")
  local face = Font:getFace(self.font, self.font_size or 14)
  local text_widget = TextWidget:new {
    text = text,
    face = face,
    padding = 0,
    fgcolor = self.dim and Blitbuffer.COLOR_DARK_GRAY or nil,
    max_width = self.dimen and self.dimen.w or 0,
  }

  self._underline_container = FrameContainer:new {
    width = self.dimen and self.dimen.w or 0,
    height = self.dimen and self.dimen.h or 0,
    padding = 0,
    margin = 0,
    bordersize = 0,
    color = self.line_color or Blitbuffer.COLOR_BLACK,
    text_widget,
  }

  self.ges_events = {
    TapSelect = {
      GestureRange:new {
        ges = "tap",
        range = self.dimen,
      },
    },
    HoldSelect = {
      GestureRange:new {
        ges = self.handle_hold_on_hold_release and "hold_release" or "hold",
        range = self.dimen,
      },
    },
  }

  self[1] = self._underline_container
end

local _dots_cached_info
function MenuItem:getDotsText(face)
  local screen_w = Screen:getWidth()
  if not _dots_cached_info or _dots_cached_info.screen_width ~= screen_w
      or _dots_cached_info.face ~= face then
    local unit = "."
    local tmp = TextWidget:new {
      text = unit,
      face = face,
    }
    local unit_w = tmp:getSize().w
    tmp:free()
    local nb_units = math.ceil(screen_w / unit_w)
    local min_width = unit_w * 3
    _dots_cached_info = {
      text = unit:rep(nb_units),
      min_width = min_width,
      screen_width = screen_w,
      face = face,
    }
  end
  return _dots_cached_info.text, _dots_cached_info.min_width
end

function MenuItem:onFocus()
  if self._underline_container then
    self._underline_container.color = Blitbuffer.COLOR_BLACK
  end
  return true
end

function MenuItem:onUnfocus()
  if self._underline_container then
    self._underline_container.color = self.line_color
  end
  return true
end

function MenuItem:getGesPosition(ges)
  local dimen = self[1].dimen
  return {
    x = (ges.pos.x - dimen.x) / dimen.w,
    y = (ges.pos.y - dimen.y) / dimen.h,
  }
end

function MenuItem:onTapSelect(arg, ges)
  if not self[1].dimen then return end

  local pos = self:getGesPosition(ges)
  if G_reader_settings:isFalse("flash_ui") then
    self.menu:onMenuSelect(self.entry, pos)
  else
    self[1].invert = true
    UIManager:widgetInvert(self[1], self[1].dimen.x, self[1].dimen.y)
    UIManager:setDirty(nil, "fast", self[1].dimen)
    UIManager:forceRePaint()
    UIManager:yieldToEPDC()
    self[1].invert = false
    UIManager:widgetInvert(self[1], self[1].dimen.x, self[1].dimen.y)
    UIManager:setDirty(nil, "ui", self[1].dimen)
    self.menu:onMenuSelect(self.entry, pos)
    UIManager:forceRePaint()
  end
  return true
end

function MenuItem:onHoldSelect(arg, ges)
  if not self[1].dimen then return end

  local pos = self:getGesPosition(ges)
  if G_reader_settings:isFalse("flash_ui") then
    self.menu:onMenuHold(self.entry, pos)
  else
    self[1].invert = true
    UIManager:widgetInvert(self[1], self[1].dimen.x, self[1].dimen.y)
    UIManager:setDirty(nil, "fast", self[1].dimen)
    UIManager:forceRePaint()
    UIManager:yieldToEPDC()
    self[1].invert = false
    UIManager:widgetInvert(self[1], self[1].dimen.x, self[1].dimen.y)
    UIManager:setDirty(nil, "ui", self[1].dimen)
    self.menu:onMenuHold(self.entry, pos)
    UIManager:forceRePaint()
  end
  return true
end

return MenuItem