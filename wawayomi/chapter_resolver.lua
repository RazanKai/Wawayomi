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

    -- Preferred path: choose the smallest chapter number greater than the current one.
    local current_number = to_number(current.number) or to_number(current.chapterNumber)
    local best_candidate = nil
    local best_number = nil

    if current_number ~= nil then
        for _, candidate in ipairs(chapters) do
            local candidate_number = to_number(candidate.number) or to_number(candidate.chapterNumber)
            if candidate_number ~= nil and candidate_number > current_number then
                if best_candidate == nil or candidate_number < best_number then
                    best_candidate = candidate
                    best_number = candidate_number
                end
            end
        end
    end

    if best_candidate then
        return best_candidate, nil
    end

    -- Fallback path for missing/ambiguous numbering: prefer source-order neighbor.
    if current_idx > 1 then
        return chapters[current_idx - 1], nil
    end
    if current_idx < #chapters then
        return chapters[current_idx + 1], nil
    end

    return nil, nil
end

return M
