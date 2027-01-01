-- Save what the native home screen needs for its next start.
local export = package.loaded.inkleaf_export
if export then
    local ok, err = pcall(export)
    if not ok then print("InkLeaf state not saved", err) end
end
