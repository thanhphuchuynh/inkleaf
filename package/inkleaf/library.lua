-- Readable titles, shelves (top-level folders) and accent-free search.
-- library.h does the same for the native screen; `make test` compares them.
local M = {}
local plain = {}
for base, letters in pairs{
    a="àáảãạăằắẳẵặâầấẩẫậÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ", e="èéẻẽẹêềếểễệÈÉẺẼẸÊỀẾỂỄỆ", i="ìíỉĩịÌÍỈĨỊ",
    o="òóỏõọôồốổỗộơờớởỡợÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ", u="ùúủũụưừứửữựÙÚỦŨỤƯỪỨỬỮỰ", y="ỳýỷỹỵỲÝỶỸỴ", d="đĐ"} do
    for c in letters:gmatch("[\192-\255][\128-\191]*") do plain[c] = base end
end
function M.fold(s)
    return (s:gsub("[\192-\255][\128-\191]*", function(c)
        if c >= "\204\128" and c <= "\205\175" then return "" end  -- combining accents
        return plain[c]
    end):lower())
end
-- Also for titles saved inside books.
function M.tidy(t)
    -- "Atomic Habits by James Clear (James Clear) (books-here.com)" is "Atomic Habits".
    t = t:gsub(" %[[^%[%]]*%]$", ""):gsub(" %([^%s()]*%.[^%s()]*%)$", ""):gsub(" PDF$", "")
    local rest, name2 = t:match("^(.+) %(([^()]+)%)$")
    if rest and M.fold(rest):find(M.fold(name2), 1, true) then
        t = rest
        local by = " by "..M.fold(name2)
        if #M.fold(t) > #by and M.fold(t):sub(-#by) == by and #t > #name2 + 4 then t = t:sub(1, #t - #name2 - 4) end
    end
    return t
end
function M.title(name)
    local t = name:gsub("&_039_", "'"):gsub("%-cdeKey_%w+$", "")
    if #t > 4 and t:sub(-4):lower() == ".pdf" then t = t:sub(1, -5) end
    t = t:gsub("^%[[^%]]*%]%s*", ""):gsub("^([^{]+){.*$", "%1"):gsub("%s*%(%d%d?%)$", "")
    t = t:gsub("[_%c]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    t = M.tidy(t)
    if not t:find(" ", 1, true) and t:find("-", 1, true) then
        t = t:gsub("%-", " "):gsub("^%l", string.upper)
    end
    return t ~= "" and t or name
end
function M.shelf(path)
    local name = path:match("^/mnt/us/documents/([^/]+)/")
    if not name then return "Other" end
    if name == "tiengviet" then return "Tiếng Việt" elseif name == "truyen" then return "Truyện" end
    return (name:gsub("[_%c]", " "):gsub("^%l", string.upper))
end
-- Put \3 and \4 around the first part of a title that matches, for the underline.
function M.mark(title, query)
    local word = M.fold(query):match("%S+")
    if not word then return title end
    local at = {}
    for i in title:gmatch("()[^\128-\191]") do at[#at + 1] = i end
    at[#at + 1] = #title + 1
    for i = 1, #at - 1 do
        if M.fold(title:sub(at[i])):sub(1, #word) == word and M.fold(title:sub(at[i], at[i + 1] - 1)) ~= "" then
            local j = i + 1
            while j < #at and #M.fold(title:sub(at[i], at[j] - 1)) < #word do j = j + 1 end
            return title:sub(1, at[i] - 1).."\3"..title:sub(at[i], at[j] - 1).."\4"..title:sub(at[j])
        end
    end
    return title
end
return M
