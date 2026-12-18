-------------- Global variables ---------------------------------------
local BOOKMARK_EXT = ".bookmarksplus"
local mediaFile = {}
local input = nil
local Bookmarks = {}
local selectedBookmarkId = nil
local bookmarkFilePath = nil
local fallbackBookmarkFilePath = nil
local bookmarksDir = nil
local slash = "/"
-- UI
local dialog_UI = nil
local bookmarks_dialog = {}
local dialog_title = "VLC Permanents Bookmarks Plus"
------------------------------------------------------------------------

-- VLC defined callback functions --------------------------------------
-- Script descriptor, called when the extensions are scanned
function descriptor()
    return {
        title = dialog_title,
        version = "2.0.0",
        author = "Bucchio (forked & enhanced by trickstersec)",
        url = 'https://github.com/trickstersec/vlc-permanents-bookmarks-plus',
        shortdesc = "Bookmarks Plus",
        description = "Save bookmarks for your media files as portable sidecar files (.bookmarksplus) stored alongside each video.",
        capabilities = {"menu", "input-listener"}
    }
end

-- First function to be called when the extension is activated
function activate()
    vlc.msg.dbg("[Activate extension] Welcome! Start saving your bookmarks!")
    local ok, err = pcall(check_config)
    if not ok then
        vlc.msg.warn("Config warning: " .. tostring(err))
    end
    show_gui()
end

-- Called when the extension dialog is closed
function close()
    vlc.deactivate()
end

-- Called when the extension is deactivated
function deactivate()
    vlc.msg.dbg("[Deactivate extension] Bye bye!")
    if dialog_UI then
        dialog_UI:hide()
    end
end

-- Called on mouseover on the extension in View menu
function menu()
    return {"Show dialog"}
end

-- trigger function on menu() function call
function trigger_menu(dlg_id)
    show_gui()
end

-- related to capabilities={"input-listener"} in descriptor()
-- triggered by Start/Stop media input event
function input_changed() -- ~ !important: must remain fast
    vlc.msg.dbg("[Input changed]")
    if dialog_UI then
        dialog_UI:hide()
    end

    input = nil
    mediaFile = {}
    Bookmarks = {}
    selectedBookmarkId = nil
    bookmarkFilePath = nil
    fallbackBookmarkFilePath = nil
end

-- triggered by available media input meta data?
function meta_changed()
    -- return
end
-- End VLC defined callback functions ----------------------------------

-- // Cross-OS path and UTF-8 safe file helpers
function split_path(path)
    if not path then
        return nil, nil
    end
    local dir, filename = string.match(path, "^(.*[/\\])([^/\\]+)$")
    return dir, filename
end

function open_file(filePath, mode)
    if vlc and vlc.io and vlc.io.open then
        return vlc.io.open(filePath, mode)
    end
    return io.open(filePath, mode)
end

function file_exists(filePath)
    if not filePath then
        return false
    end
    local file = open_file(filePath, "rb")
    if file then
        file:close()
        return true
    end
    return false
end

function delete_file(filePath)
    if not filePath then
        return false
    end
    if vlc and vlc.io and vlc.io.unlink then
        local res = vlc.io.unlink(filePath)
        return res == 0
    end
    local ok = os.remove(filePath)
    return ok ~= nil
end

function read_file_content(filePath)
    local file, err = open_file(filePath, "rb")
    if not file then
        return nil, err or "Failed to open file"
    end
    local chunks = {}
    while true do
        local chunk = file:read(65536)
        if not chunk or chunk == "" then
            break
        end
        table.insert(chunks, chunk)
    end
    file:close()
    return table.concat(chunks)
end

function hashString(str)
    if not str or #str == 0 then
        return nil
    end
    local lo = #str
    local hi = 0
    local max_size = 4294967296
    for i = 1, #str do
        local b = str:byte(i)
        lo = (lo * 31 + b) % max_size
        hi = (hi * 37 + b + i) % max_size
    end
    return string.format("uri_%08x%08x", hi, lo)
end

function getLegacyBookmarkPath()
    if not bookmarksDir then
        return nil
    end
    if not mediaFile.hash then
        getFileHash()
    end
    if mediaFile.hash then
        return bookmarksDir .. slash .. mediaFile.hash
    end
    return nil
end

-- // Bookmarks init function
function load_bookmarks()
    local item = vlc.input.item()
    if not item then
        return
    end

    mediaFile = {}
    Bookmarks = {}
    bookmarkFilePath = nil
    fallbackBookmarkFilePath = nil
    input = vlc.object.input()

    mediaFile.uri = item:uri()
    if not mediaFile.uri then
        return
    end

    local filePath = vlc.strings.make_path(mediaFile.uri)
    if filePath then
        mediaFile.dir, mediaFile.filename = split_path(filePath)
        mediaFile.isLocal = (mediaFile.dir ~= nil and mediaFile.filename ~= nil)
    else
        mediaFile.isLocal = false
    end

    vlc.msg.dbg("Video URI: " .. tostring(mediaFile.uri))
    vlc.msg.dbg("Video filename: " .. tostring(mediaFile.filename))
    vlc.msg.dbg("Video dir: " .. tostring(mediaFile.dir))

    if mediaFile.isLocal then
        -- Resolve bookmark file relative to the video's current directory (portable across PCs/OS/external drives)
        bookmarkFilePath = mediaFile.dir .. mediaFile.filename .. BOOKMARK_EXT
        vlc.msg.dbg("Local bookmark file: " .. bookmarkFilePath)

        if file_exists(bookmarkFilePath) then
            Bookmarks = table_load(bookmarkFilePath)
        else
            -- Legacy migration: check old global bookmarks directory by media hash
            local legacyPath = getLegacyBookmarkPath()
            if legacyPath and file_exists(legacyPath) then
                fallbackBookmarkFilePath = legacyPath
                Bookmarks = table_load(legacyPath)
                vlc.msg.dbg("Loaded legacy bookmarks from: " .. legacyPath)
                if #Bookmarks > 0 then
                    local saveErr = table_save(Bookmarks, bookmarkFilePath)
                    if not saveErr then
                        vlc.msg.dbg("Migrated legacy bookmarks to: " .. bookmarkFilePath)
                    else
                        vlc.msg.warn("Could not migrate legacy bookmarks to local path (" .. tostring(saveErr) .. "); keeping global fallback.")
                    end
                end
            end
        end
    else
        -- Network streams or non-local media: fall back to global bookmarks directory
        local globalPath = getLegacyBookmarkPath()
        if not globalPath and bookmarksDir then
            local uriHash = hashString(mediaFile.uri)
            if uriHash then
                globalPath = bookmarksDir .. slash .. uriHash
            end
        end
        if globalPath then
            bookmarkFilePath = globalPath
            vlc.msg.dbg("Global fallback bookmark file: " .. bookmarkFilePath)
            if file_exists(bookmarkFilePath) then
                Bookmarks = table_load(bookmarkFilePath)
            end
        end
    end

    collectgarbage()
end

-- // Persist bookmarks with read-only fallback and empty-file cleanup
function save_bookmarks()
    if #Bookmarks == 0 then
        if bookmarkFilePath and file_exists(bookmarkFilePath) then
            delete_file(bookmarkFilePath)
        end
        if fallbackBookmarkFilePath and fallbackBookmarkFilePath ~= bookmarkFilePath and file_exists(fallbackBookmarkFilePath) then
            delete_file(fallbackBookmarkFilePath)
        end
        return true
    end

    if bookmarkFilePath then
        local err = table_save(Bookmarks, bookmarkFilePath)
        if not err then
            return true
        end
        vlc.msg.warn("Failed to write bookmark file " .. bookmarkFilePath .. ": " .. tostring(err))
    end

    -- Fallback to global bookmarks folder if the video's folder is read-only
    if mediaFile.isLocal then
        local fallbackPath = fallbackBookmarkFilePath or getLegacyBookmarkPath()
        if fallbackPath and fallbackPath ~= bookmarkFilePath then
            local err = table_save(Bookmarks, fallbackPath)
            if not err then
                fallbackBookmarkFilePath = fallbackPath
                vlc.msg.warn("Saved bookmarks to global fallback: " .. fallbackPath)
                return true, "Saved to global folder (video folder is read-only)"
            end
            vlc.msg.err("Failed to write fallback bookmark file " .. fallbackPath .. ": " .. tostring(err))
            return false, "Failed to save bookmarks"
        end
    end

    return false, "Failed to save bookmarks"
end

function getFileHash()
    -- Calculate media hash (used for legacy migration and network/read-only fallback)
    local data_start = ""
    local data_end = ""
    local size
    local chunk_size = 65536
    local ok
    local err

    -- Get data for hash calculation
    vlc.msg.dbg("init read hash data from stream")
    local stream = vlc.stream(mediaFile.uri)
    if not stream then
        vlc.msg.warn("Failed to open stream for hashing")
        return false
    end

    data_start = stream:read(chunk_size)
    if not data_start then
        vlc.msg.warn("Failed to read start chunk from stream")
        return false
    end

    ok, size = pcall(stream.getsize, stream)
    if not ok or not size or size <= 0 then
        vlc.msg.warn("Failed to get stream size: " .. tostring(size))
        return false
    end
    mediaFile.bytesize = size
    vlc.msg.dbg("File bytesize: " .. mediaFile.bytesize)

    if size > chunk_size then
        ok, err = pcall(stream.seek, stream, size - chunk_size)
        if not ok then
            vlc.msg.warn("Failed to seek the stream: " .. tostring(err))
            return false
        end
        data_end = stream:read(chunk_size) or ""
    end
    vlc.msg.dbg("finish Read hash data from stream")

    -- Hash calculation
    local lo = size
    local hi = 0
    local a, b, c, d, e, f, g, h
    local hash_data = data_start .. data_end
    local max_size = 4294967296
    local overflow

    for i = 1, #hash_data, 8 do
        a, b, c, d, e, f, g, h = hash_data:byte(i, i + 7)
        lo = lo + (a or 0) + (b or 0) * 256 + (c or 0) * 65536 + (d or 0) * 16777216
        hi = hi + (e or 0) + (f or 0) * 256 + (g or 0) * 65536 + (h or 0) * 16777216

        if lo > max_size then
            overflow = math.floor(lo / max_size)
            lo = lo - (overflow * max_size)
            hi = hi + overflow
        end

        if hi > max_size then
            overflow = math.floor(hi / max_size)
            hi = hi - (overflow * max_size)
        end
    end

    mediaFile.hash = string.format("%08x%08x", hi, lo)
    vlc.msg.dbg("File hash: " .. mediaFile.hash)
    collectgarbage()
    return true
end

-- // system check and extension config (prepares global fallback/legacy directory)
function check_config()
    slash = package.config:sub(1, 1)

    local dirPath = vlc.config.userdatadir()
    if not dirPath then
        bookmarksDir = nil
        return false
    end

    local res, err = vlc.io.mkdir(dirPath, "0700")
    if res ~= 0 and err ~= vlc.errno.EEXIST then
        vlc.msg.warn("Failed to create " .. dirPath)
        bookmarksDir = nil
        return false
    end
    local subdirs = {"lua", "extensions", "userdata", "bookmarks"}
    for _, dir in ipairs(subdirs) do
        dirPath = dirPath .. slash .. dir
        res, err = vlc.io.mkdir(dirPath, "0700")
        if res ~= 0 and err ~= vlc.errno.EEXIST then
            vlc.msg.warn("Failed to create " .. dirPath)
            bookmarksDir = nil
            return false
        end
    end

    bookmarksDir = dirPath
    vlc.msg.dbg("Global fallback bookmarks directory: " .. bookmarksDir)

    collectgarbage()
    return true
end

-- // The Save Function
function table_save(t, filePath)
    local function exportstring(s)
        return string.format("%q", s)
    end

    local charS, charE = "   ", "\n"
    local file, err = open_file(filePath, "wb")
    if not file then
        return err or "Unable to open file for writing"
    end

    -- initiate variables for save procedure
    local tables, lookup = {t}, {
        [t] = 1
    }
    file:write("return {" .. charE)

    for idx, tbl in ipairs(tables) do
        file:write("-- Table: {" .. idx .. "}" .. charE)
        file:write("{" .. charE)
        local thandled = {}

        for i, v in ipairs(tbl) do
            thandled[i] = true
            local stype = type(v)
            -- only handle value
            if stype == "table" then
                if not lookup[v] then
                    table.insert(tables, v)
                    lookup[v] = #tables
                end
                file:write(charS .. "{" .. lookup[v] .. "}," .. charE)
            elseif stype == "string" then
                file:write(charS .. exportstring(v) .. "," .. charE)
            elseif stype == "number" then
                file:write(charS .. tostring(v) .. "," .. charE)
            end
        end

        for i, v in pairs(tbl) do
            -- escape handled values
            if (not thandled[i]) then

                local str = ""
                local stype = type(i)
                -- handle index
                if stype == "table" then
                    if not lookup[i] then
                        table.insert(tables, i)
                        lookup[i] = #tables
                    end
                    str = charS .. "[{" .. lookup[i] .. "}]="
                elseif stype == "string" then
                    str = charS .. "[" .. exportstring(i) .. "]="
                elseif stype == "number" then
                    str = charS .. "[" .. tostring(i) .. "]="
                end

                if str ~= "" then
                    stype = type(v)
                    -- handle value
                    if stype == "table" then
                        if not lookup[v] then
                            table.insert(tables, v)
                            lookup[v] = #tables
                        end
                        file:write(str .. "{" .. lookup[v] .. "}," .. charE)
                    elseif stype == "string" then
                        file:write(str .. exportstring(v) .. "," .. charE)
                    elseif stype == "number" then
                        file:write(str .. tostring(v) .. "," .. charE)
                    end
                end
            end
        end
        file:write("}," .. charE)
    end
    file:write("}")
    file:close()
    return nil
end

-- // The Load Function (UTF-8 safe & sandboxed)
function table_load(filePath)
    local content, readErr = read_file_content(filePath)
    if not content then
        return {}, readErr
    end

    local ftables, loadErr
    if setfenv and loadstring then
        ftables, loadErr = loadstring(content)
        if ftables then
            setfenv(ftables, {})
        end
    else
        ftables, loadErr = load(content, "bookmarks", "t", {})
    end

    if not ftables then
        return {}, loadErr
    end

    local ok, tables = pcall(ftables)
    if not ok or type(tables) ~= "table" or type(tables[1]) ~= "table" then
        return {}, "Invalid bookmark file format"
    end

    for idx = 1, #tables do
        local tolinki = {}
        for i, v in pairs(tables[idx]) do
            if type(v) == "table" then
                tables[idx][i] = tables[v[1]]
            end
            if type(i) == "table" and tables[i[1]] then
                table.insert(tolinki, {i, tables[i[1]]})
            end
        end
        -- link indices
        for _, v in ipairs(tolinki) do
            tables[idx][v[2]], tables[idx][v[1]] = tables[idx][v[1]], nil
        end
    end
    return tables[1]
end

-- // The Binary Insert Function
function table_binInsert(t, value, fcomp)
    local fcomp_default = function(a, b)
        return a < b
    end
    -- Initialise compare function
    local fcomp = fcomp or fcomp_default
    -- Initialise numbers
    local iStart, iEnd, iMid, iState = 1, #t, 1, 0
    -- Get insert position
    while iStart <= iEnd do
        -- calculate middle
        iMid = math.floor((iStart + iEnd) / 2)
        -- compare
        if fcomp(value, t[iMid]) then
            iEnd, iState = iMid - 1, 0
        else
            iStart, iState = iMid + 1, 1
        end
    end
    return (iMid + iState)
end

function table_length(t)
    local count = 0
    for _ in pairs(t) do
        count = count + 1
    end
    return count
end

-- // get number representing time in microseconds and return a string with formatted time hh:mm:ss.millis
function getFormattedTime(micros)
    local millis = math.floor(micros / 1000)
    local seconds = math.floor((millis / 1000) % 60)
    local minutes = math.floor((millis / 60000) % 60)
    local hours = math.floor((millis / 3600000) % 24)
    millis = math.floor(millis % 1000)
    return string.format("%02d:%02d:%02d.%03d", hours, minutes, seconds, millis)
end

-- GUI Setup and buttons callbacks ----------------------------------------
-- Create the main bookmarks dialog
function main_dialog()
    vlc.msg.dbg("Creating main dialog")
    -- Gui positional args: col, row, col_span, row_span, width, height
    dialog_UI = vlc.dialog(dialog_title)

    -- ~ !important: Add button must be the first item that is created
    dialog_UI:add_button("Add", addBookmark, 1, 1, 1, 1)
    -- bookmarks labels input box
    bookmarks_dialog['text_input'] = dialog_UI:add_text_input('Bookmark (' .. (#Bookmarks + 1) .. ')', 2, 1, 1, 1)

    -- buttons
    dialog_UI:add_button("Go", goToBookmark, 1, 2, 1, 1)
    dialog_UI:add_button("Rename", editBookmark, 1, 3, 1, 1)
    dialog_UI:add_button("Remove", removeBookmark, 1, 4, 1, 1)
    dialog_UI:add_button("Close", vlc.deactivate, 1, 5, 1, 1)

    -- bookmarks list
    -- ~ !important: invisible_label must be created before bookmarks_list
    bookmarks_dialog['invisible_label'] = dialog_UI:add_label('', 2, 2, 0, 0)
    bookmarks_dialog['bookmarks_list'] = dialog_UI:add_list(2, 2, 1, 14)

    -- footer message_label
    bookmarks_dialog['footer_message'] = dialog_UI:add_label('', 2, 16, 1, 1)

    showBookmarks()
    dialog_UI:show()
end

function showBookmarks()
    if bookmarks_dialog['bookmarks_list'] then
        bookmarks_dialog['bookmarks_list']:clear()
        local maxText = ''
        local count = 0
        for idx, b in ipairs(Bookmarks) do
            local text = '#' .. idx .. ' - ' .. b.formattedTime .. 'ㅤ-ㅤ' .. b.label
            bookmarks_dialog['bookmarks_list']:add_value(text, idx)

            -- for dialog width autofit
            if #text > #maxText then
                maxText = text
            end
            text = idx .. b.label
            if #text > count then
                count = #text
            end
        end
        -- max dialog width = 480px
        count = math.floor(count * 8.5) + 140
        if count < 480 then
            bookmarks_dialog['invisible_label']:set_text("<p style='font-size: 15px; margin-left: 24px;'>" .. maxText ..
                                                             "</p>")
        else
            bookmarks_dialog['invisible_label']:set_text("<p style='font-size: 15px; margin-left: 480px;'>.</p>")
        end
    end
end

-- Buttons callbacks -------------------------------------------------------------
function addBookmark()
    dlt_footer()
    if not input then
        input = vlc.object.input()
    end
    if not input then
        bookmarks_dialog['footer_message']:set_text(setMessageStyle("No active media input"))
        return
    end
    if bookmarks_dialog['text_input'] then
        local label = bookmarks_dialog['text_input']:get_text()
        if string.len(label) > 0 then
            if selectedBookmarkId ~= nil then
                -- rename an existing bookmark
                Bookmarks[selectedBookmarkId].label = label
                selectedBookmarkId = nil
            else
                -- add a new bookmark
                local b = {}
                b.time = vlc.var.get(input, "time")
                b.label = label
                b.formattedTime = getFormattedTime(b.time)
                local i = table_binInsert(Bookmarks, b, function(a, b)
                    return a.time <= b.time
                end)
                -- bookmark with same time already present
                if Bookmarks[i] then
                    if Bookmarks[i].formattedTime == b.formattedTime then
                        bookmarks_dialog['footer_message']:set_text(setMessageStyle("Bookmark already added"))
                        return
                    end
                end
                table.insert(Bookmarks, i, b)
            end
            local _, msg = save_bookmarks()
            showBookmarks()
            bookmarks_dialog['text_input']:set_text('Bookmark (' .. (#Bookmarks + 1) .. ')')
            if msg then
                bookmarks_dialog['footer_message']:set_text(setMessageStyle(msg))
            end
        else
            bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please enter your bookmark title"))
        end
    end
end

function goToBookmark()
    dlt_footer()
    if not input then
        input = vlc.object.input()
    end
    if not input then
        bookmarks_dialog['footer_message']:set_text(setMessageStyle("No active media input"))
        return
    end
    if bookmarks_dialog['bookmarks_list'] then
        local selection = bookmarks_dialog['bookmarks_list']:get_selection()
        selectedBookmarkId = nil
        if next(selection) then
            if table_length(selection) == 1 then
                for idx, _ in pairs(selection) do
                    vlc.var.set(input, "time", Bookmarks[idx].time)
                    break
                end
            else
                bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please select only one item"))
            end
        else
            bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please select a item"))
        end
    end
end

function editBookmark()
    dlt_footer()
    if bookmarks_dialog['bookmarks_list'] then
        local selection = bookmarks_dialog['bookmarks_list']:get_selection()
        selectedBookmarkId = nil
        if next(selection) then
            if table_length(selection) == 1 then
                for idx, _ in pairs(selection) do
                    bookmarks_dialog['text_input']:set_text(Bookmarks[idx].label)
                    selectedBookmarkId = idx
                    return
                end
            else
                bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please select only one item"))
            end
        else
            bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please select a item"))
        end
    end
end

function removeBookmark()
    dlt_footer()
    if bookmarks_dialog['bookmarks_list'] then
        local selection = bookmarks_dialog['bookmarks_list']:get_selection()
        selectedBookmarkId = nil
        if next(selection) then
            local count = 0
            -- sort selection by ids
            local selectionSorted = {}
            for id in pairs(selection) do
                table.insert(selectionSorted, id)
            end
            table.sort(selectionSorted)

            for _, idx in ipairs(selectionSorted) do
                table.remove(Bookmarks, idx - count)
                count = count + 1
            end
            local _, msg = save_bookmarks()
            showBookmarks()
            if bookmarks_dialog['text_input'] then
                bookmarks_dialog['text_input']:set_text('Bookmark (' .. (#Bookmarks + 1) .. ')')
            end
            if msg then
                bookmarks_dialog['footer_message']:set_text(setMessageStyle(msg))
            end
        else
            bookmarks_dialog['footer_message']:set_text(setMessageStyle("Please select items you want remove"))
        end
    end
end
-- End buttons callbacks -------------------------------------------------

function setMessageStyle(str)
    return "<p style='font-size: 12px; margin-left: 4px;'>" .. str .. "</p>"
end

function dlt_footer()
    if bookmarks_dialog['footer_message'] then
        bookmarks_dialog['footer_message']:set_text('')
    end
end

function close_dlg()
    vlc.msg.dbg("Closing dialog")
    if dialog_UI ~= nil then
        -- dialog_UI:delete() -- Throw an error
        dialog_UI:hide()
    end
    dialog_UI = nil
    bookmarks_dialog = {}
    collectgarbage() -- ~ !important
end

function show_gui()
    close_dlg()
    if vlc.input.item() then
        if not input then
            load_bookmarks()
        end
        main_dialog()
    else
        noinput_dialog()
    end
    collectgarbage() -- ~ !important
end

function noinput_dialog()
    vlc.msg.dbg("Creating noinput dialog")
    dialog_UI = vlc.dialog(dialog_title)
    dialog_UI:add_label(
        "<p style='font-size: 12px; text-align: center;'>Please open a media file before running this extension</p>")
end
