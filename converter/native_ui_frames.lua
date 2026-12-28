-- GenericElementFactory type=3 starts StateAnimator bank zero and forces it
-- to repeat forever. Its clock accumulates float(dt*1000) into a double;
-- changing frames retains the factory's scale rather than its pixel size.
-- This adapts one ordinary Image; gameplay and its native carrier are separate.
local NativeUiFrames={items={}}
local function frameFloat(v)
    if v==0 or v~=v then return v end
    local a=v<0 and -v or v
    if a<1e-37 or a>1e35 then local n=string.unpack('f',string.pack('f',v));return n end
    local p=v*536870913.0
    return p-(p-v)
end
local function selectFrame(item,index)
    local before=item.config.frames[item.index]
    local after=item.config.frames[index]
    if after.width~=before.width then item.module.Width=item.module.Width*after.width/before.width;item.size_ver=(item.size_ver or 0)+1 end
    if after.height~=before.height then item.module.Height=item.module.Height*after.height/before.height;item.size_ver=(item.size_ver or 0)+1 end
    local sprites=item.sprites
    local sp=sprites and sprites[index]
    if not sp then
        sp=NativeUiSampling.Sprite(after.file)
        if sprites then sprites[index]=sp end
    end
    item.image.sprite=sp
    item.index=index
end
function NativeUiFrames.Bind(module,entry)
    local config=entry.source_frames
    assert(config.interval>0 and #config.frames>0,'Invalid original StateAnimator bank')
    local img=NativeUiSampling.Image(module)
    local firstSp=NativeUiSampling.Sprite(config.frames[1].file)
    local sprites={[1]=firstSp}
    if CS and CS.Malody and CS.Malody.Scene then
        for i=2,#config.frames do
            local okSp,sp=pcall(NativeUiSampling.Sprite,config.frames[i].file)
            if okSp and sp then sprites[i]=sp end
        end
    end
    local item={module=module,config=config,image=img,sprites=sprites,
        elapsed=0,index=1,width=module.Width,height=module.Height,size_ver=0}
    img.sprite=firstSp
    local U=CS and CS.UnityEngine
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    if U and U.Canvas and typeof and typeof(U.Canvas)~=nil then
        pcall(function()
            local go=img.gameObject
            if go and go.GetComponent and go.AddComponent and not go:GetComponent(typeof(U.Canvas)) then
                local c=go:AddComponent(typeof(U.Canvas))
                c.overrideSorting=false
            end
        end)
    end
    entry.frame_state=item
    NativeUiFrames.items[#NativeUiFrames.items+1]=item
end
function NativeUiFrames.Ratio(item,axis)
    if not item then return 1 end
    if item.reference then return item.drawn[axis]/item.reference[axis] end
    return item.config.frames[item.index][axis]/item.config.frames[1][axis]
end
function NativeUiFrames.Reset()
    NativeUiFrames.last_frame=nil
    NativeUiFrames._last_rt=nil
    NativeUiFrames._last_fc=nil
    for _,item in ipairs(NativeUiFrames.items) do
        item.elapsed=0;item.index=1
        item.module.Width=item.width;item.module.Height=item.height
        item.size_ver=(item.size_ver or 0)+1
        item.image.sprite=NativeUiSampling.Sprite(item.config.frames[1].file)
    end
end
function NativeUiFrames.Advance(dt)
    local delta=frameFloat(frameFloat(dt)*1000)
    for _,item in ipairs(NativeUiFrames.items) do
        if item.config.enabled~=false then
            item.elapsed=item.elapsed+delta
            local index=math.floor(item.elapsed/item.config.interval)%#item.config.frames+1
            if item.index~=index then selectFrame(item,index) end
        end
    end
end
function NativeUiFrames.Update(fc,dt)
    if #NativeUiFrames.items==0 then return end
    local time
    if fc==nil then time=CS.UnityEngine.Time;fc=time.frameCount end
    if NativeUiFrames.last_frame==fc then return end
    NativeUiFrames.last_frame=fc
    if dt==nil then
        time=time or CS.UnityEngine.Time
        local rt=time and time.realtimeSinceStartupAsDouble or nil
        if rt~=nil and NativeUiFrames._last_rt~=nil then
            local rawDt=rt-NativeUiFrames._last_rt
            local frameGap=(fc~=nil and NativeUiFrames._last_fc~=nil) and (fc-NativeUiFrames._last_fc) or 1
            if rawDt<=0 then
                dt=0
            elseif frameGap>5 and rawDt>0.05 then
                local frameDt=time.deltaTime
                dt=(rawDt>frameDt*2) and frameDt or rawDt
            else
                dt=rawDt
            end
            if rawDt>0 then NativeUiFrames._last_rt=rt;NativeUiFrames._last_fc=fc end
        else
            dt=time.deltaTime
            if rt~=nil then NativeUiFrames._last_rt=rt;NativeUiFrames._last_fc=fc end
        end
    end
    NativeUiFrames.Advance(dt)
end
