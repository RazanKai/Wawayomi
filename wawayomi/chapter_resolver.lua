-- Chapter resolver for deterministic next-chapter selection.

local M = {}

local function to_number(value)
    if value == nil then
        return nil
    end
    if type(value) == "number" then
        return value
    end
    if type(value) == "string" then
        local n = tonumber(value)
        if n then
            return n
        end
    end
    return nil
end

local function chapter_id_of(chapter)
    if type(chapter) ~= "table" then
        return nil
    end
    return chapter.id or chapter.chapter_id
end

function M.resolve_next(chapters, current_chapter_id)
    if type(chapters) ~= "table" or #chapters == 0 then
        return nil, { message = "chapter list is empty", type = "no_chapters" }
    end
    if current_chapter_id == nil then
        return nil, { message = "current chapter id is missing", type = "invalid" }
    end

    local current_idx = nil
    local current = nil
    for i, chapter in ipairs(chapters) do
        if tostring(chapter_id_of(chapter)) == tostring(current_chapter_id) then
            current_idx = i
            current = chapter
            break
        end
    end

    if not current_idx or not current then
        return nil, { message = "current chapter not found in list", type = "not_found" }
    end


    local ok_cfg, config = pcall(require, "wawayomi.config")
    local sort_pref = "date_newest"
    if ok_cfg and config and type(config.get_chapter_sort) == "function" then
        sort_pref = config.get_chapter_sort() or "date_newest"
    end

    if sort_pref == "date_newest" then
        if current_idx > 1 then
            return chapters[current_idx - 1], nil
        end
    else
        if current_idx < #chapters then
            return chapters[current_idx + 1], nil
        end
    end

    return nil, nil

end

return M
