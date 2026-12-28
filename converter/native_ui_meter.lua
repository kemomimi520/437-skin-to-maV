-- Original SkinRuntimeFill remains the native HP/progress value provider.
-- Only its display is adapted to 437 ProgressBarLine / ProgressBarDot.
local NativeUiMeter={items={}}
local function meterFloat(v)
    if v==0 or v~=v then return v end
    local a=v<0 and -v or v
    if a<1e-37 or a>1e35 then local n=string.unpack('f',string.pack('f',v));return n end
    local p=v*536870913.0
    return p-(p-v)
end
function NativeUiMeter.Step(current,target,dt)
    local step=meterFloat(meterFloat(meterFloat(dt)*1000)/2500)
    target=meterFloat(target)
    if current<target then return math.min(target,meterFloat(current+step)) end
    if current>target then return math.max(target,meterFloat(current-step)) end
    return current
end
function NativeUiMeter.Plan(config,value,reuse)
    local rows=reuse or {};local first=config.frames[1]
    if config.kind=='line' then
        local sx=meterFloat(config.size[1]/first.width)
        local sy=meterFloat(config.size[2]/first.height)
        local crop=meterFloat(first.trim[3]*value)
        local x=meterFloat(first.offset[1]-(config.reverse and crop or 0))
        local row=rows[1]
        if not row then row={uv={}};rows[1]=row end
        row.frame=1;row.left=meterFloat((config.reverse and config.size[1] or 0)+meterFloat(x*sx))
        row.bottom=meterFloat(first.offset[2]*sy);row.width=meterFloat(crop*sx)
        row.height=meterFloat(first.trim[4]*sy)
        local uv=row.uv
        uv[1]=(first.trim[1]+(config.reverse and first.trim[3]-crop or 0))/first.width
        uv[2]=(first.height-first.trim[2]-first.trim[4])/first.height
        uv[3]=crop/first.width;uv[4]=first.trim[4]/first.height
    else
        local scale=meterFloat(config.size[2]/first.trim[4])
        local spacing=config.spacing
        if spacing==nil or spacing<.0001 then spacing=meterFloat(scale*config.size[1]) end
        local step=meterFloat(scale*spacing);local x=0
        local lit=math.max(0,math.floor(meterFloat(config.count*value)))
        assert(lit<=config.count,'Native meter value exceeds source frame bank')
        for i=1,config.count do
            local frame=i>config.count-lit and 1 or 2
            local texture=config.frames[frame]
            local row=rows[i]
            if not row then row={uv={}};rows[i]=row end
            row.frame=frame;row.left=x;row.bottom=0
            row.width=meterFloat(texture.width*scale);row.height=meterFloat(texture.height*scale)
            row.uv[1],row.uv[2],row.uv[3],row.uv[4]=0,0,1,1
            x=meterFloat(x+step)
        end
    end
    local n=config.kind=='line' and 1 or config.count
    for i=#rows,n+1,-1 do rows[i]=nil end
    return rows
end
function NativeUiMeter.Bind(module,entry)
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UI') end
    local U=CS.UnityEngine;local image=NativeUiSampling.Image(module)
    local cfg=entry.source_meter
    if cfg then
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
            if cfg.size_pct_x then cfg.size[1]=cfg.size_pct_x*aspect+cfg.size_px_x end
            if cfg.spacing_pct_x then cfg.spacing=cfg.spacing_pct_x*aspect+cfg.spacing_px_x end
        end
    end
    local item={config=cfg,image=image,children={},rects={},sprite_meta={},current=0,last_frame=nil}
    for i=1,item.config.kind=='line' and 1 or item.config.count do
        local go=U.GameObject('437-meter-'..i,typeof(U.RectTransform))
        go.layer=image.gameObject.layer
        local raw=go:AddComponent(typeof(U.UI.RawImage));local rect=raw.rectTransform
        rect:SetParent(image.rectTransform,false)
        rect.anchorMin=U.Vector2(0,0);rect.anchorMax=U.Vector2(0,0);rect.pivot=U.Vector2(0,0)
        raw.raycastTarget=false
        item.children[i]=raw;item.rects[i]=rect
    end
    image.enabled=false
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    if U and U.Canvas and typeof and typeof(U.Canvas)~=nil then
        pcall(function()
            local go=image.gameObject
            if go and go.GetComponent and go.AddComponent and not go:GetComponent(typeof(U.Canvas)) then
                local c=go:AddComponent(typeof(U.Canvas))
                c.overrideSorting=false
            end
        end)
    end
    NativeUiMeter._dirty=true
    NativeUiMeter.items[#NativeUiMeter.items+1]=item
end
function NativeUiMeter.Draw(item,settling)
    local visible=item.config.visible~=false
    if item.drawn_current==item.current and item.drawn_visible==visible then return end
    local cfg=item.config
    if cfg.kind~='line' then
        local lit=math.max(0,math.floor(meterFloat(cfg.count*item.current)))
        if item.drawn_lit==lit and item.drawn_visible==visible then
            item.drawn_current=item.current
            return
        end
        item.drawn_lit=lit
    elseif settling then
        local first=cfg.frames[1]
        local crop=meterFloat(first.trim[3]*item.current)
        if item.drawn_crop~=nil and item.drawn_visible==visible and math.abs(crop-item.drawn_crop)<0.05 then
            return
        end
        item.drawn_crop=crop
    else
        local first=cfg.frames[1]
        item.drawn_crop=meterFloat(first.trim[3]*item.current)
    end
    local U=CS.UnityEngine;local factor=cfg.units_per_pixel
    local plan=NativeUiMeter.Plan(cfg,item.current,item.plan)
    item.plan=plan
    local metaCache=item.sprite_meta
    if not metaCache then metaCache={};item.sprite_meta=metaCache end
    -- These are adapter-owned children. A one-dot change does not need to
    -- dirty every RawImage and RectTransform. A retry forces a full redraw.
    local force=item.drawn_current==nil
    for i,row in ipairs(plan) do
        local raw=item.children[i];local frame=cfg.frames[row.frame]
        if not force and cfg.kind~='line' and row.sent_frame==row.frame and
                visible==item.drawn_visible then goto drawn end
        local meta=metaCache[frame.file]
        if not meta then
            local sprite=NativeUiSampling.Sprite(frame.file);local rect=sprite.rect;local texture=sprite.texture
            meta={texture=texture,rx=rect.x,ry=rect.y,rw=rect.width,rh=rect.height,tw=texture.width,th=texture.height}
            metaCache[frame.file]=meta
        end
        if force or row.sent_tex~=meta.texture then raw.texture=meta.texture;row.sent_tex=meta.texture end
        raw.uvRect=U.Rect((meta.rx+meta.rw*row.uv[1])/meta.tw,
            (meta.ry+meta.rh*row.uv[2])/meta.th,
            meta.rw*row.uv[3]/meta.tw,meta.rh*row.uv[4]/meta.th)
        if force then raw.color=U.Color(1,1,1,1) end
        -- 437 show=0 hides the whole Node, independently of opacity. These
        -- children deliberately ignore parent tint/alpha, so an alpha-zero
        -- native provider alone must not leave them visible.
        local wantEn=visible and row.width>0 and row.height>0
        if raw.enabled~=wantEn then raw.enabled=wantEn end
        local rt=(item.rects and item.rects[i]) or raw.rectTransform
        if force or row.sent_left~=row.left or row.sent_bottom~=row.bottom then
            rt.anchoredPosition=U.Vector2(row.left*factor,row.bottom*factor)
            row.sent_left=row.left;row.sent_bottom=row.bottom
        end
        if force or row.sent_width~=row.width or row.sent_height~=row.height then
            rt.sizeDelta=U.Vector2(row.width*factor,row.height*factor)
            row.sent_width=row.width;row.sent_height=row.height
        end
        row.sent_frame=row.frame
        ::drawn::
    end
    item.drawn_current=item.current;item.drawn_visible=visible
end
function NativeUiMeter.Reset()
    NativeUiMeter._dirty=true
    for _,item in ipairs(NativeUiMeter.items) do
        item.current=0;item.last_frame=nil;item._last_rt=nil;item._last_fc=nil;item.drawn_current=nil;item.drawn_lit=nil;item.drawn_crop=nil;item._settling=true;NativeUiMeter.Draw(item)
    end
end
function NativeUiMeter.Update(fc,dt)
    local items=NativeUiMeter.items
    if #items==0 then return end
    local time
    if fc==nil then time=CS.UnityEngine.Time;fc=time and time.frameCount end
    local dirty=NativeUiMeter._dirty==true
    NativeUiMeter._dirty=false
    local rt,rtRead,frameDt=nil,false,nil
    for _,item in ipairs(items) do
        local settling=item._settling==true
        local polls=item._polls or 0
        -- The native frame driver can skip every multiple of 16 at high FPS.
        local needPoll=dirty or settling or polls<=10 or fc==nil or item.last_frame==nil or fc//16~=item.last_frame//16
        if needPoll then
            if polls<=10 then item._polls=polls+1 end
            local image=item.image
            local stepSettling=false
            if fc==nil or item.last_frame~=fc then
                local target=image.fillAmount
                if target~=item.current then
                    local stepDt=dt
                    if stepDt==nil then
                        if not rtRead then
                            time=time or CS.UnityEngine.Time
                            rt=time and time.realtimeSinceStartupAsDouble or nil
                            rtRead=true
                        end
                        if settling and rt~=nil and item._last_rt~=nil then
                            local rawDt=rt-item._last_rt
                            local frameGap=(fc~=nil and item._last_fc~=nil) and (fc-item._last_fc) or 1
                            if rawDt<=0 then
                                stepDt=0
                            elseif frameGap>5 and rawDt>0.05 then
                                if frameDt==nil then frameDt=time.deltaTime end
                                stepDt=(rawDt>frameDt*2) and frameDt or rawDt
                            else
                                stepDt=rawDt
                            end
                        else
                            if frameDt==nil then time=time or CS.UnityEngine.Time;frameDt=time.deltaTime end
                            stepDt=frameDt
                        end
                        if rt~=nil and (not item._last_rt or rt>item._last_rt) then
                            item._last_rt=rt;item._last_fc=fc
                        end
                    end
                    item.current=NativeUiMeter.Step(item.current,target,stepDt)
                    stepSettling=item.current~=target
                    item._settling=stepSettling
                    if not stepSettling then item._last_rt=nil;item._last_fc=nil end
                else
                    item._settling=false
                    item._last_rt=nil;item._last_fc=nil
                end
                item.last_frame=fc
            end
            if (not item._img_off) or fc==nil or item._image_period~=fc//60 then
                if image.enabled~=false then image.enabled=false end
                item._img_off=true
                item._image_period=fc and fc//60
            end
            NativeUiMeter.Draw(item,stepSettling)
        end
    end
end
