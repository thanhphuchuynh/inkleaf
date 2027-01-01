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
function M.title(name)
    local t = name:gsub("&_039_", "'"):gsub("%-cdeKey_%w+$", "")
    if #t > 4 and t:sub(-4):lower() == ".pdf" then t = t:sub(1, -5) end
    t = t:gsub("^%[[^%]]*%]%s*", ""):gsub("^([^{]+){.*$", "%1"):gsub("%s*%(%d%d?%)$", "")
    t = t:gsub("[_%c]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if not t:find(" ", 1, true) and t:find("-", 1, true) then
        t = t:gsub("%-", " "):gsub("^%l", string.upper)
    end
    return t ~= "" and t or name
end
function M.shelf(path)
    return path:match("^/mnt/us/documents/([^/]+)/") or "Other"
end
return M
