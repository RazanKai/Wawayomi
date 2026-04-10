-- Suwayomi UI helpers for KOReader plugin.
-- Provides a lightweight abstraction over KOReader dialog APIs while retaining a safe fallback.

local M = {}

local ok_uimanager, UIManager = pcall(require, "ui/uimanager")
local ok_infomessage, InfoMessage = pcall(require, "ui/widget/infomessage")
local ok_inputdialog, InputDialog = pcall(require, "ui/widget/inputdialog")

M.supports_select = false

local function safe_alert(message)
    if ok_infomessage and UIManager then
        local dialog = InfoMessage:new({ text = tostring(message) })
        UIManager:show(dialog)
        return true
    end

    -- Fallback: print to stdout.
    print("[Suwayomi] " .. tostring(message))
    return false
end

function M.alert(message)
    return safe_alert(message)
end

function M.input(prompt, default, callback)
    if not ok_inputdialog or not UIManager then
        safe_alert((prompt or "") .. "\n(Unable to prompt for input on this device. Use Settings to configure.)")
        if callback then
            callback(nil)
        end
        return
    end

    local dialog
    dialog = InputDialog:new {
        title = prompt or "",
        input = default or "",
        input_hint = default or "",
        buttons = {
            {
                {
                    text = "OK",
                    is_enter_default = true,
                    callback = function()
                        local value
                        if dialog and type(dialog.getInputText) == "function" then
                            value = dialog:getInputText()
                        end
                        if dialog and UIManager and type(UIManager.close) == "function" then
                            UIManager:close(dialog)
                        end
                        if callback then
                            callback(value)
                        end
                    end,
                },
                {
                    text = "Cancel",
                    id = "close",
                    callback = function()
                        if dialog and UIManager and type(UIManager.close) == "function" then
                            UIManager:close(dialog)
                        end
                        if callback then
                            callback(nil)
                        end
                    end,
                },
            },
        },
    }

    UIManager:show(dialog)
    if dialog.onShowKeyboard then
        dialog:onShowKeyboard()
    end
end

function M.select(title, message, choices)
    -- Synchronous selection API is not available in this KOReader UI shim.
    -- Return nil so callers can fail gracefully instead of crashing.
    local summary = tostring(title or "Select")
    if message and message ~= "" then
        summary = summary .. "\n" .. tostring(message)
    end
    if type(choices) == "table" and #choices > 0 then
        summary = summary .. "\n\nSelection UI unavailable on this build."
    end
    safe_alert(summary)
    return nil
end

return M
