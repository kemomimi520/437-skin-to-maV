-- One ordinary native Image is the parent of all three source strip parts.
-- Normalized child anchors preserve the original factory layout when the
-- parent moves, rotates or changes scale. No source art is pre-resampled.
local NativeUiStrip={items={}}
LegacyStrip.Float=function(v)
    if v==0 or v~=v then return v end
    local a=v<0 and -v or v
    if a<1e-37 or a>1e35 then local n=string.unpack('f',string.pack('f',v));return n end
    local p=v*536870913.0
    return p-(p-v)
end
function NativeUiStrip.Bind(module,entry)
    local config=entry.source_strip
    local U=CS.UnityEngine
    local aspect
    if Game and Game.Width and Game.Height then
        local gw,gh=Game:Width(),Game:Height()
        if type(gw)=='number' and type(gh)=='number' and gh>0 then aspect=gw/gh end
    end
    if not aspect and U and U.Screen then
        local sw,sh=U.Screen.width,U.Screen.height
        if type(sw)=='number' and type(sh)=='number' and sh>0 then aspect=sw/sh end
    end
    if aspect then
        if config.size_pct_x then
            local w=config.size_pct_x*aspect+config.size_px_x
            config.size[1]=w
            if config.size_auto_h then config.size[2]=w*config.height/config.width end
        end
        if config.secondary_pct_x then
            config.secondary=config.secondary_pct_x*aspect+config.secondary_px_x
        end
    end
    local original=NativeUiSampling.Image(module)
    original.sprite=NativeUiSampling.Sprite(config.file)
    local surface={graphics={Length=1,[0]=original}}
    LegacyStrip.Prepare(module,config,{width=config.width,height=config.height},
        config.size[1],config.size[2],config.secondary,surface)
    local hasInline=(not entry.source_motion) and entry.motions~=nil and #entry.motions>0
    local item={original=original,graphics=surface.graphics,has_inline_motion=hasInline}
    entry.strip_state=item
    NativeUiStrip.items[#NativeUiStrip.items+1]=item
end
function NativeUiStrip.Update(fc)
    local items=NativeUiStrip.items
    if #items==0 then return end
    if fc==nil then local U=CS and CS.UnityEngine;fc=U and U.Time and U.Time.frameCount end
    for _,item in ipairs(items) do
        local ms=item.motion_state
        if not (fc~=nil and item.has_color and (not ms or ms.all_done) and not item.has_inline_motion and item._period==fc//30) then
            item._period=fc and fc//30
            if item.original.enabled~=false then item.original.enabled=false end
            local c=item.original.color
            if (not item.has_color) or item.cr~=c.r or item.cg~=c.g or item.cb~=c.b or item.ca~=c.a then
                for i=0,item.graphics.Length-1 do
                    -- Native public Alpha/SetColor setters address the provider.
                    -- Scale3Sprite's overrides explicitly copy both to its children.
                    item.graphics[i].color=c
                end
                item.cr=c.r;item.cg=c.g;item.cb=c.b;item.ca=c.a;item.has_color=true
            end
        end
    end
end
