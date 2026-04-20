-- Reader bridge: abstracts KOReader reader open/switch/hook timing into events.

local ok_readerui, ReaderUI = pcall(require, "apps/reader/readerui")
local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_widgetcontainer, WidgetContainer = pcall(require, "ui/widget/container/widgetcontainer")
local ok_log, log = pcall(require, "wawayomi.log")
local ok_filemanager, FileManager = pcall(require, "apps/filemanager/filemanager")
local ok_config, config = pcall(require, "wawayomi.config")

local M = {}

local function err(message, type_name)
    return { message = tostring(message), type = type_name or "unknown" }
end

local ReaderBridge = {}
ReaderBridge.__index = ReaderBridge

function ReaderBridge:new(opts)
    local o = {
        on_event = opts and opts.on_event or nil,
        hook_retry_scheduled = false,
    }
    setmetatable(o, self)
    return o
end

function ReaderBridge:emit(event_name, payload)
    if type(self.on_event) == "function" then
        local ok, result = pcall(self.on_event, event_name, payload or {})
        if ok then
            return result
        end
    end
    return nil
end

function ReaderBridge:_install_on_instance(ui)
    if not ui or ui.__wawayomi_reader_bridge_hook then
        return
    end

    if not ok_widgetcontainer or not WidgetContainer then
        return
    end

    local event_listener = WidgetContainer:new{}
    event_listener.onEndOfBook = function()
        local handled = self:emit("end_of_book", {})
        return handled == true
    end
    event_listener.onCloseWidget = function()
        self:emit("reader_closed", {})
        return false
    end

    table.insert(ui, 2, event_listener)
    ui.__wawayomi_reader_bridge_hook = true

    self:_wire_return_actions(ui)

    if ok_log and log and type(log.info) == "function" then
        log.info("session_transition event=hook_install status=ok")
    end
end

function ReaderBridge:_wire_return_actions(ui)
    if not ui or not ui.menu or type(ui.menu) ~= "table" then
        return
    end

    if not ui.menu.__wawayomi_go_back_registered and type(ui.menu.registerToMainMenu) == "function" then
        local provider = {
            addToMainMenu = function(_, menu_items)
                menu_items.go_back_to_wawayomi = {
                    text = "Go back to Wawayomi...",
                    sorting_hint = "main",
                    callback = function()
                        local handled = self:emit("go_back_requested", {})
                        if handled ~= true then
                            local item = ui.menu.menu_items and ui.menu.menu_items.filemanager
                            if item and type(item.__wawayomi_original_callback) == "function" then
                                item.__wawayomi_original_callback()
                            end
                        end
                    end,
                }
            end,
        }
        ui.menu:registerToMainMenu(provider)
        ui.menu.__wawayomi_go_back_registered = true
    end

    local item = ui.menu.menu_items and ui.menu.menu_items.filemanager
    if item and type(item.callback) == "function" and not item.__wawayomi_overridden then
        item.__wawayomi_original_callback = item.callback
        item.callback = function()
            local hijack_enabled = true
            if ok_config and config and type(config.is_reader_filemanager_hijack_enabled) == "function" then
                hijack_enabled = config.is_reader_filemanager_hijack_enabled()
            end

            if not hijack_enabled then
                if type(item.__wawayomi_original_callback) == "function" then
                    item.__wawayomi_original_callback()
                end
                return
            end

            local handled = self:emit("go_back_requested", {})
            if handled ~= true and type(item.__wawayomi_original_callback) == "function" then
                item.__wawayomi_original_callback()
            end
        end
        item.__wawayomi_overridden = true
    end
end

function ReaderBridge:close_reader_ui(done_callback)
    if not ok_uimanager or not UIManager or type(UIManager.nextTick) ~= "function" then
        if type(done_callback) == "function" then
            done_callback()
        end
        return
    end

    UIManager:nextTick(function()
        if ReaderUI and ReaderUI.instance and type(ReaderUI.instance.onClose) == "function" then
            ReaderUI.instance:onClose()
        end

        if ok_filemanager and FileManager then
            if FileManager.instance and type(FileManager.instance.reinit) == "function" then
                FileManager.instance:reinit()
            elseif type(FileManager.showFiles) == "function" then
                FileManager:showFiles()
            end
        end

        if type(done_callback) == "function" then
            done_callback()
        end
    end)
end

function ReaderBridge:ensure_hooks()
    if not ok_readerui or not ReaderUI then
        return false, err("ReaderUI module unavailable", "dependency")
    end

    if ReaderUI.instance then
        self:_install_on_instance(ReaderUI.instance)
        return true, nil
    end

    if ok_uimanager and UIManager and type(UIManager.nextTick) == "function" and not self.hook_retry_scheduled then
        self.hook_retry_scheduled = true
        UIManager:nextTick(function()
            self.hook_retry_scheduled = false
            self:ensure_hooks()
        end)
        if ok_log and log and type(log.info) == "function" then
            log.info("session_transition event=hook_install status=deferred")
        end
    end

    return false, err("ReaderUI.instance unavailable", "deferred")
end

function ReaderBridge:open_or_switch(path)
    if not path or path == "" then
        return false, err("invalid path", "invalid")
    end
    if not ok_readerui or not ReaderUI then
        return false, err("ReaderUI module unavailable", "dependency")
    end

    local opened_mode = nil

    if ReaderUI.instance and type(ReaderUI.instance.switchDocument) == "function" then
        local ok_switch, switch_err = pcall(ReaderUI.instance.switchDocument, ReaderUI.instance, path)
        if ok_switch then
            opened_mode = "switch"
        else
            self:emit("switch_failed", { path = path, error = tostring(switch_err) })
            if ok_log and log and type(log.warn) == "function" then
                log.warn("session_transition event=open status=switch_failed path=", tostring(path), " reason=", tostring(switch_err))
            end
        end
    end

    if not opened_mode then
        if type(ReaderUI.showReader) ~= "function" then
            return false, err("no reader open API", "unsupported")
        end

        local ok_show, show_err = pcall(ReaderUI.showReader, ReaderUI, path, nil, nil, nil, function()
            self:ensure_hooks()
        end)
        if not ok_show then
            return false, err(show_err or "showReader failed", "open")
        end
        opened_mode = "open"
    end

    self:ensure_hooks()
    self:emit("reader_opened", { path = path, mode = opened_mode })

    if ok_log and log and type(log.info) == "function" then
        log.info("session_transition event=open status=ok mode=", tostring(opened_mode), " path=", tostring(path))
    end

    return true, nil
end

M.ReaderBridge = ReaderBridge

function M.new(opts)
    return ReaderBridge:new(opts)
end

return M
