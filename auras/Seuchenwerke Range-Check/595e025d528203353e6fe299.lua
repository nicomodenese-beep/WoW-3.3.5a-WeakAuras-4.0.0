function()
    local env = aura_env
    local now = GetTime()
    if now - (env.lastUpdate or 0) >= 0.2 then
        env.lastUpdate = now
        env.Update()
    end
    return env.active
end