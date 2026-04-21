local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local ScrollTextWidget = require("ui/widget/scrolltextwidget")
local Size = require("ui/size")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local TitleBar = require("ui/widget/titlebar")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local _
local ok_gettext = pcall(function() _ = require("gettext") end)
if not ok_gettext then
    _ = function(s) return s end
end
local cover_cache = require("wawayomi.cover_cache")
local ok_api, api = pcall(require, "wawayomi.api")
if not ok_api then api = nil end
local ok_ui, ui = pcall(require, "wawayomi.ui")
if not ok_ui then ui = nil end

local Screen = Device.screen

local MangaInfoWidget = InputContainer:extend {}

local function strip_file_prefix(path)
    if type(path) ~= "string" then return nil end
    return (path:gsub("^file://", ""))
end

local function non_empty(value)
    return value ~= nil and tostring(value):match("%S") ~= nil
end

function MangaInfoWidget:init()
    self.manga = self.manga or {}
    self.title = self.title or self.manga.title or _("Manga")
    self.is_favorited = (self.manga.in_library == true)

    self.covers_fullscreen = true
    self.dimen = Geom:new { x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }

    if Device:isTouchDevice() then
        self.ges_events.Swipe = {
            GestureRange:new {
                ges = "swipe",
                range = self.dimen,
            },
        }
        self.ges_events.MultiSwipe = {
            GestureRange:new {
                ges = "multiswipe",
                range = self.dimen,
            },
        }
    end
    if Device:hasKeys() then
        self.key_events.Close = { { Device.input.group.Back } }
    end

    self[1] = FrameContainer:new {
        width = self.dimen.w,
        height = self.dimen.h,
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        self:_buildContent(),
    }
end

function MangaInfoWidget:_buildContent()
    local manga = self.manga
    local screen_w = self.dimen.w
    local screen_h = self.dimen.h

    local title_bar = TitleBar:new {
        width = screen_w,
        title = tostring(manga.title or _("Manga")),
        title_multilines = true,
        with_bottom_line = true,
        close_callback = function() UIManager:close(self) end,
        show_parent = self,
    }

    local source_id = self.source and self.source.id
    local cover_path = cover_cache:get_cover_path(source_id, manga.id)
    if not cover_path and manga.cover then
        cover_path = manga.cover
    end
    cover_path = strip_file_prefix(cover_path)

    -- Fixed fractions so buttons are always on screen regardless of layout pass order.
    local cover_height = math.floor(screen_h * 0.25)
    local cover_max_w = math.floor(screen_w * 0.38)
    local desc_height = math.floor(screen_h * 0.25)
    local cover_widget = self:_buildCover(cover_path, cover_max_w, cover_height)

    local meta_width = screen_w - cover_max_w - 3 * Size.padding.large
    local meta_group = self:_buildMetaGroup(manga, meta_width)

    local book_info_group = HorizontalGroup:new {
        align = "top",
        HorizontalSpan:new { width = Size.padding.large },
        cover_widget,
        HorizontalSpan:new { width = Size.padding.large },
        meta_group,
    }

    local buttons = {
        {
            {
                text = _("View chapters"),
                callback = function()
                    if self.on_view_chapters then self.on_view_chapters() end
                end,
            },
            {
                text = self.is_favorited and "♥" or "♡",
                callback = function()
                    if not api then
                        if ui then ui.alert(_("Library feature unavailable")) end
                        return
                    end
                    local updated_manga, err = api.update_manga_library(self.manga.id, not self.is_favorited)
                    if err then
                        if ui then ui.alert(err.message or _("Failed to update library")) end
                    else
                        self.is_favorited = not self.is_favorited
                        -- Sync manga state so _buildContent() picks up the new in_library value.
                        if updated_manga then
                            self.manga = updated_manga
                        else
                            self.manga.in_library = self.is_favorited
                        end
                        -- Rebuild widget content in-place so the heart symbol updates.
                        self[1] = FrameContainer:new {
                            width = self.dimen.w,
                            height = self.dimen.h,
                            background = Blitbuffer.COLOR_WHITE,
                            bordersize = 0,
                            padding = 0,
                            margin = 0,
                            self:_buildContent(),
                        }
                        UIManager:setDirty(self, function() return "ui", self.dimen end)
                    end
                end,
            },
            {
                text = _("Back"),
                callback = function() UIManager:close(self) end,
            },
        },
    }
    self.button_table = ButtonTable:new {
        width = screen_w - 2 * Size.padding.large,
        buttons = buttons,
        zero_sep = true,
        show_parent = self,
    }

    local description_group = self:_buildDescription(manga.description, screen_w - 2 * Size.padding.large, desc_height)

    -- Compute remaining vertical space so the button row anchors to the bottom.
    -- Fixed-height items: title bar, cover/meta group, description group.
    -- Three VerticalSpan separators: above book_info_group, above description_group,
    -- and the computed span inserted before the button row.
    local title_bar_h = title_bar:getSize().h
    local book_info_group_h = book_info_group:getSize().h
    local description_group_h = description_group:getSize().h
    local button_table_h = self.button_table:getSize().h
    local sep_h = 2 * Size.span.vertical_large   -- two fixed separators (before book_info and before description)
    local remaining_h = math.max(0,
        screen_h - title_bar_h - book_info_group_h - description_group_h - sep_h - button_table_h)

    return VerticalGroup:new {
        align = "left",
        title_bar,
        VerticalSpan:new { width = Size.span.vertical_large },
        book_info_group,
        VerticalSpan:new { width = Size.span.vertical_large },
        description_group,
        VerticalSpan:new { width = remaining_h },
        CenterContainer:new {
            dimen = Geom:new { w = screen_w, h = button_table_h },
            self.button_table,
        },
    }
end

function MangaInfoWidget:_buildCover(cover_path, max_w, max_h)
    local border_size = Size.border.thin

    if cover_path then
        local probe = ImageWidget:new { file = cover_path }
        local ok = pcall(function() probe:_loadfile() end)
        if ok and probe._bb then
            local size = probe:getSize()
            local scale_factor = math.min(max_w / size.w, max_h / size.h)
            probe:free()
            local image = ImageWidget:new {
                file = cover_path,
                scale_factor = scale_factor,
            }
            local ok_render = pcall(function() image:_render() end)
            if ok_render and image._bb then
                local img_size = image:getSize()
                return CenterContainer:new {
                    dimen = Geom:new { w = max_w, h = max_h },
                    FrameContainer:new {
                        width = img_size.w + 2 * border_size,
                        height = img_size.h + 2 * border_size,
                        margin = 0,
                        padding = 0,
                        bordersize = border_size,
                        color = Blitbuffer.COLOR_GRAY_9,
                        image,
                    },
                }
            end
            logger.warn("[wawayomi] MangaInfoWidget cover render failed:", tostring(cover_path))
        else
            logger.warn("[wawayomi] MangaInfoWidget cover load failed:", tostring(cover_path))
            probe:free()
        end
    end

    local aspect = 2 / 3
    local fake_w = math.min(max_w, max_h * aspect)
    local fake_h = fake_w / aspect
    return CenterContainer:new {
        dimen = Geom:new { w = max_w, h = max_h },
        FrameContainer:new {
            width = fake_w + 2 * border_size,
            height = fake_h + 2 * border_size,
            margin = 0,
            padding = 0,
            bordersize = border_size,
            color = Blitbuffer.COLOR_GRAY_9,
            CenterContainer:new {
                dimen = Geom:new { w = fake_w, h = fake_h },
                TextWidget:new {
                    text = "⛶",
                    face = Font:getFace("cfont", 24),
                },
            },
        },
    }
end

function MangaInfoWidget:_buildMetaGroup(manga, width)
    local label_face = Font:getFace("smallinfofontbold")
    local value_face = Font:getFace("cfont", 18)
    local t = { align = "left" }

    local function add_row(label, value)
        if not non_empty(value) then return end
        table.insert(t, TextWidget:new { text = label, face = label_face })
        table.insert(t, TextBoxWidget:new {
            text = tostring(value),
            face = value_face,
            width = width,
            alignment = "left",
        })
        table.insert(t, VerticalSpan:new { width = Size.span.vertical_default })
    end

    add_row(_("Title"), manga.title)
    add_row(_("Author"), manga.author)
    add_row(_("Artist"), manga.artist)
    add_row(_("Genre"), manga.genre)
    local status = manga.status and tostring(manga.status) or ""
    if status ~= "" and status ~= "UNKNOWN" then
        add_row(_("Status"), status)
    end

    if #t == 0 then
        table.insert(t, TextWidget:new { text = _("No metadata available"), face = value_face })
    end
    -- Pass t directly to the constructor so init() → _recalculate() runs on the
    -- populated table, giving getSize().h the correct value for layout computation.
    return VerticalGroup:new(t)
end

function MangaInfoWidget:_buildDescription(description, width, height)
    local label_face = Font:getFace("smallinfofontbold")
    local content_widget
    if non_empty(description) then
        content_widget = ScrollTextWidget:new {
            text = tostring(description),
            face = Font:getFace("cfont", 17),
            width = width,
            height = height,
            dialog = self,
        }
    else
        content_widget = TextBoxWidget:new {
            text = _("(no description)"),
            face = Font:getFace("cfont", 17),
            width = width,
            alignment = "left",
        }
    end
    -- Constructor-style ensures VerticalGroup calls _recalculate() in init(),
    -- giving getSize().h the correct value for the spacer computation in _buildContent().
    return VerticalGroup:new {
        align = "left",
        TextWidget:new { text = _("Description"), face = label_face },
        VerticalSpan:new { width = Size.span.vertical_default },
        content_widget,
    }
end

function MangaInfoWidget:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

function MangaInfoWidget:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.dimen end)
    return true
end

function MangaInfoWidget:onClose()
    UIManager:close(self)
    return true
end

function MangaInfoWidget:onSwipe(_arg, ges)
    if ges.direction == "south" or ges.direction == "east" then
        UIManager:close(self)
        return true
    end
    return false
end

function MangaInfoWidget:onMultiSwipe(_arg, _ges)
    UIManager:close(self)
    return true
end

return MangaInfoWidget
