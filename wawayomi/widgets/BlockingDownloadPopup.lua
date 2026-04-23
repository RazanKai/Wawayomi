local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Size = require("ui/size")
local Device = require("device")
local Font = require("ui/font")
local Blitbuffer = require("ffi/blitbuffer")

local Screen = Device.screen

local BlockingDownloadPopup = InputContainer:extend {}

function BlockingDownloadPopup:init()
    self.cancelled = self.cancelled or { flag = false }
    self.total_pages = self.total_pages or 0
    self.current_page = self.current_page or 0

    self.dimen = Geom:new {
        x = 0,
        y = 0,
        w = Screen:getWidth(),
        h = Screen:getHeight()
    }

    self[1] = CenterContainer:new {
        dimen = self.dimen,
        FrameContainer:new {
            width = self.dimen.w * 0.8,
            height = self.dimen.h * 0.3,
            background = Blitbuffer.COLOR_WHITE,
            bordersize = Size.border.window,
            padding = Size.padding.large,
            margin = Size.margin.small,
            VerticalGroup:new {
                align = "center",
                VerticalSpan:new { width = Size.span.vertical_large },
                TextWidget:new {
                    text = "Downloading Chapter...",
                    face = Font:getFace("infofont"),
                },
                VerticalSpan:new { width = Size.span.vertical_default },
                self:_buildProgressLabel(),
                VerticalSpan:new { width = Size.span.vertical_large },
                self:_buildCancelButton(),
                VerticalSpan:new { width = Size.span.vertical_large },
            },
        },
    }
end

function BlockingDownloadPopup:_buildProgressLabel()
    self.progress_label = TextWidget:new {
        text = string.format("Page %d of %d", self.current_page, self.total_pages),
        face = Font:getFace("smallinfofont"),
    }
    return self.progress_label
end

function BlockingDownloadPopup:_buildCancelButton()
    self.cancel_button = ButtonTable:new {
        width = self.dimen.w * 0.6,
        button_font_face = "cfont",
        button_font_size = 20,
        buttons = {
            {
                {
                    text = "Cancel",
                    callback = function()
                        self.cancelled.flag = true
                        UIManager:close(self)
                    end,
                },
            },
        },
        zero_sep = true,
        show_parent = self,
    }
    return self.cancel_button
end

function BlockingDownloadPopup:updateProgress(current, total)
    self.current_page = current
    self.total_pages = total
    if self.progress_label then
        self.progress_label:setText(string.format("Page %d of %d", current, total))
        UIManager:setDirty(self, "partial")
        UIManager:forceRePaint()

        if type(UIManager.processZMQs) == "function" then
            UIManager:processZMQs()
        end
        if Device.input and type(Device.input.waitEvent) == "function" then
            local time = require("ui/time")
            local now = time.now()
            local evs = Device.input:waitEvent(now, now)
            if type(evs) == "table" then
                for _, ev in ipairs(evs) do
                    if type(UIManager.handleInputEvent) == "function" then
                        UIManager:handleInputEvent(ev)
                    end
                end
            end
        end
    end
end

return BlockingDownloadPopup