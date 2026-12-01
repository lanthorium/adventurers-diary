local Report = {}

local function Line(text) io.write(text or "", "\n") end

local function Value(value)
    if type(value) == "string" then return ("%q"):format(value) end
    if type(value) ~= "table" then return tostring(value) end
    local fields = {}
    if #value > 0 then
        for _, item in ipairs(value) do fields[#fields + 1] = Value(item) end
    else
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do fields[#fields + 1] = key .. " = " .. Value(value[key]) end
    end
    return "{ " .. table.concat(fields, ", ") .. " }"
end

function Report.Evidence(corpus)
    Line("# Fictional deliveries / " .. corpus.name)
    Line()
    Line(("%d evidence and publication commands. Source bindings are attached to fixture-derived facts.")
        :format(#corpus.commands))
    Line()
    Line("~~~text")
    for _, command in ipairs(corpus.commands) do Line(os.date("!%Y-%m-%d %H:%M:%S", command.at) .. "  " .. Value(command)) end
    Line("~~~")
end

return Report
