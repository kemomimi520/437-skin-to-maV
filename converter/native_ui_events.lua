-- One original Sprite/StateAnimator == one ordinary native Image, with
-- exclusive frames. Original Key supplies input, carriers and judgement.
local NativeUiEvents={items={},by_lane={},pressed={}}
local function eventFloat(v)
    if v==0 or v~=v then return v end
    local a=v<0 and -v or v
    if a<1e-37 or a>1e35 then local n=string.unpack('f',string.pack('f',v));return n end
    local p=v*536870913.0
    return p-(p-v)
end
local function realtimeNow()
    local U=CS and CS.UnityEngine
    local T=U and U.Time
    return T and T.realtimeSinceStartupAsDouble or nil
end
function NativeUiEvents.SystemTime()
    if Game and Game.SystemTime then return Game:SystemTime() end
    local rt=realtimeNow()
    if rt~=nil then return rt*1000 end
    return CS.UnityEngine.Time.time*1000
end
function NativeUiEvents.StaticPlan(start,time)
    local elapsed=math.modf(time)-start
    local p=eventFloat(math.min(1,math.max(0,elapsed/160)))
    local first=eventFloat(1.15)
    local scale=eventFloat(first+(1-first)*p)
    local alpha=255
    if elapsed>=160 then
        p=eventFloat(math.min(1,math.max(0,(elapsed-160)/160)))
        alpha=math.floor(eventFloat(255-255*p))
    end
    return scale,alpha,elapsed
end
function NativeUiEvents.DrawStatic(item,time)
    local elapsed=math.modf(time)-item.static_start
    if item._last_static_el==elapsed and item._last_static_bank==item.bank then return end
    item._last_static_el=elapsed;item._last_static_bank=item.bank
    local scale,alpha=NativeUiEvents.StaticPlan(item.static_start,time)
    local frame=item.config.banks[item.bank+1].frames[1]
    local cg,tr=item._static_cg,item._static_tr
    if cg and tr then
        local w=item.width*frame.width/item.reference.width
        local h=item.height*frame.height/item.reference.height
        if item._sw~=w then item.module.Width=w;item._sw=w;item.size_ver=(item.size_ver or 0)+1 end
        if item._sh~=h then item.module.Height=h;item._sh=h;item.size_ver=(item.size_ver or 0)+1 end
        if item._s_scale~=scale then
            local sv=item._static_sv
            sv.x=item._base_sx*scale;sv.y=item._base_sy*scale
            tr.localScale=sv
            item._s_scale=scale
        end
        if item._sa~=alpha then
            if not item._static_col_full then
                local color=item._static_color
                if not color then color=item.image.color;item._static_color=color end
                if color.a~=1 then color.a=1;item.image.color=color end
                item._static_col_full=true
            end
            cg.alpha=alpha/255
            item._sa=alpha
        end
    else
        local w=item.width*frame.width/item.reference.width*scale
        local h=item.height*frame.height/item.reference.height*scale
        if item._sw~=w then item.module.Width=w;item._sw=w;item.size_ver=(item.size_ver or 0)+1 end
        if item._sh~=h then item.module.Height=h;item._sh=h;item.size_ver=(item.size_ver or 0)+1 end
        if item._sa~=alpha then
            local color=item._static_color
            if not color then color=item.image.color;item._static_color=color end
            color.a=alpha/255;item.image.color=color
            item._sa=alpha
        end
    end
    item.elapsed=elapsed;item.active=elapsed<320
end
-- 437 JudgeFactory (004fc500 ScoreSprite / 004fcda0 ScoreAnimation) pins
-- its child sprite/StateAnimator at local (0,0) with anchorPoint=(0,0)
-- inside a parent whose contentSize stays frozen to bank 0 frame 0.
-- Adjusting pivot=(ax*refW/w, ay*refH/h) keeps the bottom-left pinned at
-- (-ax*W_ref, -ay*H_ref) across different-sized grade frames, rotation,
-- projection and DrawStatic scale animations.
local function syncJudgeChildPivot(item,frame)
    if item.config.kind~='judge' or not item.rect or item.base_pivot_x==nil then return end
    local ref=item.reference
    if not (ref and ref.width>0 and ref.height>0 and frame.width>0 and frame.height>0) then return end
    local px=item.base_pivot_x*ref.width/frame.width
    local py=item.base_pivot_y*ref.height/frame.height
    if item._px~=px or item._py~=py then
        local U=CS and CS.UnityEngine
        if U and U.Vector2 then
            item.rect.pivot=U.Vector2(px,py)
            item._px=px;item._py=py
        end
    end
end
local function drawEvent(item,frame)
    local before=item.drawn
    if frame.width~=before.width then item.module.Width=item.module.Width*frame.width/before.width;item.size_ver=(item.size_ver or 0)+1 end
    if frame.height~=before.height then item.module.Height=item.module.Height*frame.height/before.height;item.size_ver=(item.size_ver or 0)+1 end
    syncJudgeChildPivot(item,frame)
    if item.drawn~=frame then
        local sprites=item._sprites
        local sp=sprites and sprites[frame.file]
        if not sp then
            sp=NativeUiSampling.Sprite(frame.file)
            if sprites then sprites[frame.file]=sp end
        end
        item.image.sprite=sp
        item.drawn=frame
    end
end
local function selectEvent(item)
    if not item.active then return end
    local bank=item.config.banks[item.bank+1]
    local index=item.absolute
    if index>=#bank.frames then
        if bank.repeat_count~=-1 and (bank.repeat_count<=1 or index>=#bank.frames*bank.repeat_count) then
            item.active=false;item.displayed=nil
            item.visible=bank.keep_last==true
            item.image.enabled=item.visible
            return
        end
        index=index%#bank.frames
    end
    if index<0 then return end
    drawEvent(item,bank.frames[index+1]);item.displayed=index
end
function NativeUiEvents.Start(item,bank)
    if not item.config.banks[bank+1] then return end
    NativeUiEvents._idle=false
    item.bank=bank;item.elapsed=0;item.absolute=0;item.active=true;item.visible=true
    local U=CS and CS.UnityEngine
    local T=U and U.Time
    local rt=T and T.realtimeSinceStartupAsDouble or nil
    item._last_rt=rt
    item._last_fc=rt~=nil and T.frameCount or nil
    if item.image.enabled~=true then item.image.enabled=true end
    selectEvent(item)
    if item.config.static_effect then
        if NativeUiMotion and NativeUiMotion.Stop then NativeUiMotion.Stop(item.module) end
        item._last_static_el=nil;item._last_static_bank=nil
        local now=NativeUiEvents.SystemTime()
        item.static_start=math.modf(now)
        NativeUiEvents.DrawStatic(item,now)
    end
end
function NativeUiEvents.Bind(module,entry)
    NativeUiEvents._idle=false
    local config=entry.source_events
    assert(config.interval>0 and #config.banks>0,'Invalid original EventFactory bank')
    local reference=config.banks[1].frames[1]
    local item={module=module,config=config,image=NativeUiSampling.Image(module),
        reference=reference,drawn=reference,width=module.Width,height=module.Height,
        elapsed=0,absolute=0,bank=0,active=false,visible=false}
    if config.kind=='judge' then
        local rect=(module.transform and module.transform.pivot~=nil and module.transform)
            or (item.image and item.image.rectTransform)
        if rect and rect.pivot then
            item.rect=rect
            item.base_pivot_x=rect.pivot.x
            item.base_pivot_y=rect.pivot.y
            item._px=item.base_pivot_x
            item._py=item.base_pivot_y
        end
    end
    if config.static_effect then
        local col=item.image.color
        item.initial_alpha=col.a
        item._static_color=col
    end
    local U=CS and CS.UnityEngine
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    if U and U.Canvas and typeof and typeof(U.Canvas)~=nil and (config.static_effect or (not entry.source_plane_ui and not entry.source_sorting)) then
        pcall(function()
            local go=(module.transform and module.transform.gameObject) or (item.image and item.image.gameObject)
            if go and go.GetComponent and go.AddComponent then
                if not go:GetComponent(typeof(U.Canvas)) then
                    local c=go:AddComponent(typeof(U.Canvas))
                    c.overrideSorting=false
                end
                if config.static_effect and not entry.source_plane_ui and U.CanvasGroup and U.Vector3 and module.transform and module.transform.localScale then
                    local cg=go:GetComponent(typeof(U.CanvasGroup)) or go:AddComponent(typeof(U.CanvasGroup))
                    if cg then
                        local ls=module.transform.localScale
                        item._static_cg=cg
                        item._static_tr=module.transform
                        item._base_sx=ls.x;item._base_sy=ls.y;item._base_sz=ls.z
                        item._static_sv=U.Vector3(ls.x,ls.y,ls.z)
                    end
                end
            end
        end)
    end
    local refSp=NativeUiSampling.Sprite(reference.file)
    item._sprites={[reference.file]=refSp}
    -- Preload all bank frame textures during Init so first-hit/Cool/Good/Miss/Fast/Slow
    -- never stall gameplay with synchronous disk PNG reads & Texture2D.LoadImage decodes.
    if CS and CS.Malody and CS.Malody.Scene then
        for _,bank in ipairs(config.banks) do
            for _,fr in ipairs(bank.frames) do
                if fr.file and not item._sprites[fr.file] then
                    local okSp,sp=pcall(NativeUiSampling.Sprite,fr.file)
                    if okSp and sp then item._sprites[fr.file]=sp end
                end
            end
        end
    end
    item.image.sprite=refSp;item.image.enabled=false
    entry.frame_state=item;NativeUiEvents.items[#NativeUiEvents.items+1]=item
    if config.kind~='key' then
        local dyn=NativeUiEvents._dynamic_items
        if not dyn then dyn={};NativeUiEvents._dynamic_items=dyn end
        dyn[#dyn+1]=item
    end
    if config.kind=='judge' or config.kind=='hit' or config.kind=='timing' then
        local hits=NativeUiEvents._hit_items
        if not hits then hits={};NativeUiEvents._hit_items=hits end
        hits[#hits+1]=item
    end
    if config.lane then
        local byLane=NativeUiEvents.by_lane
        if not byLane then byLane={};NativeUiEvents.by_lane=byLane end
        local bucket=byLane[config.lane]
        if not bucket then bucket={};byLane[config.lane]=bucket end
        bucket[#bucket+1]=item
    end
    if config.kind=='press' and #config.banks>1 then NativeUiEvents.Start(item,1) end
    if config.kind=='key' then NativeUiEvents.Start(item,0) end
end
local EVENT_ORDER={'key','press','hit'}
function NativeUiEvents.Input(lane,kind,clock)
    if kind~=1 and kind~=3 then return end
    local pressed=kind==1
    if pressed==(NativeUiEvents.pressed[lane]==true) then return end
    NativeUiEvents.pressed[lane]=pressed
    local byLane=NativeUiEvents.by_lane
    local list=(byLane and byLane[lane]) or NativeUiEvents.items
    -- KeyUIS always switches its press vector before its hit vector,
    -- independently of the MUI definition / native module creation order.
    for _,eventKind in ipairs(EVENT_ORDER) do
    for _,item in ipairs(list) do
        if item.config.lane==lane and item.config.kind==eventKind then
            if item.config.kind=='key' then NativeUiEvents.Start(item,pressed and 1 or 0)
            elseif item.config.kind=='press' then
                if pressed then NativeUiEvents.Start(item,0)
                elseif item.bank==0 and #item.config.banks>1 then NativeUiEvents.Start(item,1)
                else item.visible=false;item.image.enabled=false end
            elseif item.config.kind=='hit' then
                if not pressed and item.bank==1 then NativeUiEvents.Start(item,2)
                elseif pressed and item.hold_end and clock and clock<item.hold_end then
                    -- Original 005ad7f0: re-press a previously hit, unfinished
                    -- hold before asking its judge; restore the held bank.
                    NativeUiEvents.Start(item,1)
                end
            end
        end
    end
    end
end
function NativeUiEvents.Hit(event)
    -- Auto's physical key transitions are internal to the original native
    -- processor and do not invoke SkinScriptRuntime.OnInput. Reflect its
    -- actual hit/tail results only when the source readout confirms Auto.
    local kind,grade=event:NoteType(),event:JudgeResult()
    if kind~=1 and kind~=2 then return end
    local lane=event:HitX()
    if grade==8 then
        local list=NativeUiEvents._hit_items or NativeUiEvents.items
        for i=1,#list do
            local item=list[i]
            if item.config.kind=='hit' and item.config.lane==lane then
                if item.bank==1 then NativeUiEvents.Start(item,2) end
                item.hold_end=nil
            end
        end
        return
    end
    if grade<1 or grade>4 then return end
    local clock=event:Time()
    -- uqk/sih stores Offset = target note tick - actual event Time.
    -- A late short-LN HEAD may occur after EndOffset; an early TAIL can
    -- occur before it. Classify the judged endpoint, never wall timing.
    local offset=event:Offset()
    local targetTime=clock+offset
    local ending
    if kind==2 then
        local carrier=scale3HitCarrier(event,true)
        assert(carrier,'Original hit animation requires its native hold carrier')
        ending=scale3Getter(carrier,'get_EndOffset')
    end
    -- Native beat Int truncates fractional ticks, while EndOffset is double.
    local endingTick=ending and math.modf(ending)
    local tail=endingTick and targetTime>=endingTick
    local auto=(sourcePool and sourcePool.input and sourcePool.input.native_mods&1~=0)
        or (Game and Game.PlayMeta and ((Game:PlayMeta('mod') or 0)&1~=0))
    if auto and grade<=3 then NativeUiEvents.Input(lane,tail and 3 or 1,clock) end
    local list=NativeUiEvents._hit_items or NativeUiEvents.items
    for i=1,#list do
        local item=list[i]
        -- KeyUIS routes ScoreAnimation at the note HEAD. Native Key also
        -- emits hold-tail results; those must not restart the old judge bank.
        -- 437 ScoreBase maps best/cool/good/miss to banks 0/1/2/3.
        local cfg=item.config
        if cfg.kind=='judge' and (cfg.all_lanes or cfg.lane==lane) and
                not tail then
            NativeUiEvents.Start(item,grade-1)
        elseif cfg.kind=='hit' and cfg.lane==lane then
            if tail then
                if item.bank==1 then NativeUiEvents.Start(item,2) end
                item.hold_end=nil
            elseif grade<=3 then
                item.hold_end=ending
                NativeUiEvents.Start(item,ending and 1 or 0)
            end
        elseif cfg.kind=='timing' and not tail and (grade==2 or grade==3) and
                ((offset>0)==(cfg.fast==true)) then
            NativeUiEvents.Start(item,0)
        end
    end
    if auto and kind==1 and grade<=3 then NativeUiEvents.Input(lane,3,clock) end
end
function NativeUiEvents.Reset()
    NativeUiEvents.last_frame=nil;NativeUiEvents.pressed={};NativeUiEvents._idle=false
    for _,item in ipairs(NativeUiEvents.items) do
        item.module.Width=item.width;item.module.Height=item.height
        item.size_ver=(item.size_ver or 0)+1
        item._sw=nil;item._sh=nil;item._sa=nil;item._s_scale=nil;item._static_col_full=nil;item._last_static_el=nil;item._last_static_bank=nil
        if item._static_tr and item._static_sv then
            item._static_sv.x=item._base_sx;item._static_sv.y=item._base_sy;item._static_sv.z=item._base_sz
            item._static_tr.localScale=item._static_sv
        end
        if item._static_cg then item._static_cg.alpha=1 end
        item.drawn=item.reference
        local refSp=NativeUiSampling.Sprite(item.reference.file)
        item._sprites={[item.reference.file]=refSp}
        item.image.sprite=refSp
        syncJudgeChildPivot(item,item.reference)
        item.bank=0;item.elapsed=0;item.absolute=0;item.active=false;item.visible=false;item.hold_end=nil
        item._last_rt=nil;item._last_fc=nil
        item.image.enabled=false
        item.static_start=nil
        if item.initial_alpha then
            local color=item.image.color;color.a=item.initial_alpha;item.image.color=color
        end
        if item.config.kind=='press' and #item.config.banks>1 then NativeUiEvents.Start(item,1) end
        if item.config.kind=='key' then NativeUiEvents.Start(item,0) end
    end
end
function NativeUiEvents.Advance(dt)
    local delta=eventFloat(eventFloat(dt)*1000)
    for _,item in ipairs(NativeUiEvents.items) do
        if item.visible and item.config.kind~='key' and not item.config.static_effect then
            item.elapsed=item.elapsed+delta;item.absolute=math.floor(item.elapsed/item.config.interval)
            if item.active then selectEvent(item) end
        end
    end
end
function NativeUiEvents.Update(fc,dt,judgeTime)
    if NativeUiEvents._idle then return end
    local time
    if fc==nil then time=CS.UnityEngine.Time;fc=time.frameCount end
    if NativeUiEvents.last_frame==fc then return end
    NativeUiEvents.last_frame=fc
    local list=NativeUiEvents._dynamic_items or NativeUiEvents.items
    local anyWork=false
    local clock,delta,sysTime=judgeTime,nil,nil
    local rt,rtRead,frameDt=nil,false,nil
    for i=1,#list do
        local item=list[i]
        local cfg=item.config
        if cfg.kind=='hit' and item.hold_end then
            anyWork=true
            if clock==nil then clock=Game:Time() end
            if clock>=item.hold_end then
                if item.bank==1 then NativeUiEvents.Start(item,2) end
                item.hold_end=nil
            end
        end
        if item.active and item.visible and cfg.kind~='key' and not cfg.static_effect then
            anyWork=true
            local stepMs
            if dt~=nil then
                if delta==nil then delta=eventFloat(eventFloat(dt)*1000) end
                stepMs=delta
            else
                if not rtRead then
                    time=time or CS.UnityEngine.Time
                    rt=time and time.realtimeSinceStartupAsDouble or nil
                    rtRead=true
                end
                if rt~=nil and item._last_rt~=nil then
                    local rawDt=rt-item._last_rt
                    local frameGap=(fc~=nil and item._last_fc~=nil) and (fc-item._last_fc) or 1
                    local itemDt
                    if rawDt<=0 then
                        itemDt=0
                    else
                        if frameGap>5 and rawDt>0.05 then
                            if frameDt==nil then frameDt=time.deltaTime end
                            itemDt=(rawDt>frameDt*2) and frameDt or rawDt
                        else
                            itemDt=rawDt
                        end
                        item._last_rt=rt;item._last_fc=fc
                    end
                    stepMs=eventFloat(eventFloat(itemDt)*1000)
                else
                    if delta==nil then
                        if frameDt==nil then time=time or CS.UnityEngine.Time;frameDt=time.deltaTime end
                        delta=eventFloat(eventFloat(frameDt)*1000)
                    end
                    if rt~=nil then item._last_rt=rt;item._last_fc=fc end
                    stepMs=delta
                end
            end
            item.elapsed=item.elapsed+stepMs
            local index=math.floor(item.elapsed/cfg.interval)
            -- Start already submitted frame zero, including a bank switch
            -- at the same index. Keep full timing precision between images.
            if item.absolute~=index or item.displayed==nil then
                item.absolute=index
                selectEvent(item)
            end
        elseif item.static_start then
            anyWork=true
            if sysTime==nil then sysTime=NativeUiEvents.SystemTime() end
            NativeUiEvents.DrawStatic(item,sysTime)
            if not item.active then item.static_start=nil end
        end
    end
    if not anyWork then NativeUiEvents._idle=true end
end
