-- The ORIGINAL UIDynamicNumber still resolves and owns score/combo/accuracy.
-- Restore the 437 NumberSprite layout and the default combo feedback.
-- No replacement values, judgement, score, replay, or Free callbacks.
local NativeUiNumber={items={},by_handle={}}
local function numberFloat(v)
    if v==0 or v~=v then return v end
    local a=v<0 and -v or v
    if a<1e-37 or a>1e35 then local n=string.unpack('f',string.pack('f',v));return n end
    local p=v*536870913.0
    return p-(p-v)
end
local numberGlyphs={['%']=10,['.']=11,['-']=12,['+']=13,['x']=14,[':']=15}
local numberChars={[0]='0','1','2','3','4','5','6','7','8','9',[10]='%',[11]='.'}
function NativeUiNumber.Plan(config,text,reuse)
    local zero=config.glyphs['0']
    local scale=zero and numberFloat(config.height/zero.frame_height) or 1
    local advance=numberFloat((zero and zero.width or 0)*scale)
    -- The renderer consumes each plan synchronously. A caller that needs
    -- independent snapshots can omit the item-owned output buffer.
    local result=reuse or {rows={}}
    local pen,last,rows,slots,used=0,advance,result.rows,0,0
    for i=1,math.min(30,#text) do
        local c=text:sub(i,i);local id=tonumber(c) or numberGlyphs[c]
        -- UIDynamicNumber's native HUD formatter emits digits, '%' and '.'.
        -- These all have provider slots, including transparent placeholders
        -- for glyphs absent from a permissive old NumberSprite bank.
        if id and id<=11 then slots=slots+1 end
        local glyph=id and config.glyphs[tostring(id)]
        if glyph then
            if config.proportional then advance=numberFloat(glyph.width*scale) end
            used=used+1
            local row=rows[used]
            if not row then row={};rows[used]=row end
            row.glyph=id;row.slot=slots;row.left=pen
            row.width=numberFloat(glyph.width*scale);row.height=numberFloat(glyph.height*scale)
            pen=numberFloat(numberFloat(config.spacing*advance)+pen);last=advance
        end
    end
    local width=numberFloat(numberFloat(numberFloat(1-config.spacing)*last)+pen)
    for i=#rows,used+1,-1 do rows[i]=nil end
    result.width=width;result.height=config.height;result.scale=scale;result.slots=slots
    return result
end
function NativeUiNumber.Bind(module,entry)
    xlua.load_assembly('Assembly-CSharp');xlua.load_assembly('UnityEngine.UI')
    local U=CS.UnityEngine;local number
    local function visit(transform)
        local candidate=transform.gameObject:GetComponent(typeof(CS.Malody.UI.UIDynamicNumber))
        if candidate then assert(not number,'Ambiguous original Number provider');number=candidate end
        for i=0,transform.childCount-1 do visit(transform:GetChild(i)) end
    end
    visit(module.transform)
    assert(number,'Original native Number provider missing')
    local rect=number.gameObject:GetComponent(typeof(U.RectTransform))
    assert(rect,'Original Number RectTransform missing')
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    if U and U.Canvas and typeof and typeof(U.Canvas)~=nil then
        pcall(function()
            local go=number.gameObject
            if go and go.GetComponent and go.AddComponent and not go:GetComponent(typeof(U.Canvas)) then
                local c=go:AddComponent(typeof(U.Canvas))
                c.overrideSorting=false
            end
        end)
    end
    local item={module=module,handle=entry.handle,number=number,transform=number.transform,rect=rect,
        config=assert(entry.source_number,'Original Number provider config missing'),
        -- JudgeFactory type=2 writes Text from its own per-grade counter. The
        -- native provider refreshes its child pool on a later Unity pass, so
        -- inferring text from the pool can observe stale glyphs.
        managed_by_judge=entry.managed_by_judge==true,text='0',layout_ver=0}
    if item.config.combo_effect and not item.managed_by_judge then
        item.combo={target=0,scale=1,base_color=entry.color}
    end
    entry.number_state=item
    NativeUiNumber.items[#NativeUiNumber.items+1]=item
    NativeUiNumber.by_handle[item.handle]=item
end
-- 005a08c0 reacts to changes of the combo, including a break to zero.
-- Read the resolved native glyphs. The module's Text is a format token,
-- and a hit callback need not correspond to a change of the counter.
local comboTop=numberFloat(1.1)
local function comboTime(U)
    if Game and Game.SystemTime then return math.floor(Game:SystemTime()) end
    local t=U.Time
    return math.floor((t.realtimeSinceStartupAsDouble or t.unscaledTime or t.time)*1000)
end
local function animateCombo(item,c,U)
    local now
    if c.text~=item.last_key then
        c.text=item.last_key
        local target=tonumber(c.text)
        -- A retained provider may still show the previous attempt during
        -- retry, even on the first OnHit. Wait for a real glyph change.
        if target and target~=c.retry_target then
            c.retry_target=nil
            if target~=c.target then
                now=comboTime(U)
                c.target=target;c.start=now
                if target>0 and target%100==0 then c.flash=now end
            end
        end
    end
    if not c.start and not c.flash then return false end
    now=now or comboTime(U)
    local changed=false
    if c.start then
        local elapsed=math.max(0,now-c.start)
        local sy=1
        if elapsed>=160 then c.start=nil
        else sy=numberFloat(comboTop+(1-comboTop)*numberFloat(elapsed/160)) end
        if sy~=c.scale then
            -- Use the module pivot and its unpulsed scale. Never resize
            -- each digit, or compound the previous frame on rapid hits.
            c.base_y=c.base_y or item.module.ScaleY or 1
            item.module.ScaleY=c.base_y*sy
            c.scale=sy;changed=true
        end
    end
    if c.flash then
        local elapsed=math.max(0,now-c.flash)
        local p=numberFloat(math.min(1,elapsed/800))
        local r,g=math.floor(239+16*p),math.floor(102+153*p)
        if r~=c.r or g~=c.g then
            -- SkinRuntimeNumber.SetColor preserves each Image's alpha,
            -- including inactive slots hidden by UIDynamicNumber.
            item.module:SetColor(r,g,g)
            c.r=r;c.g=g;changed=true
        end
        if elapsed>=800 then c.flash=nil end
    end
    -- The projected 3D UI also caches geometry and tint by this revision.
    if changed then item.layout_ver=item.layout_ver+1 end
    return c.start~=nil or c.flash~=nil
end
function NativeUiNumber.SetManagedText(handle,text)
    local item=NativeUiNumber.by_handle[handle]
    if item then
        local s=tostring(text)
        if item.text~=s then item.text=s;NativeUiNumber._dirty=2 end
    end
end
function NativeUiNumber.Reset()
    NativeUiNumber._dirty=10
    NativeUiNumber._period=nil
    NativeUiNumber._animating=false
    for _,item in ipairs(NativeUiNumber.items) do
        local c=item.combo
        if c then
            if c.scale~=1 then item.module.ScaleY=c.base_y end
            if c.r then
                local rgb=c.base_color
                if rgb then item.module:SetColor(rgb[1],rgb[2],rgb[3])
                else item.module:SetColor(255,255,255) end
            end
            item.combo={target=0,scale=1,base_color=c.base_color,retry_target=c.retry_target or c.target}
        end
        item.pool_count=nil;item.last_key=nil;item.last_managed_text=nil
        item.last_pw=nil;item.last_ph=nil;item.last_count=nil;item.last_mask=nil
    end
end
local cachedZeroVec2
local function changedRect(v,x,y)
    return not v or x==nil or math.abs(v.x-x)>1e-3 or math.abs(v.y-y)>1e-3
end
local function movementSignal(image)
    local renderer=image.canvasRenderer
    if renderer and type(renderer.hasMoved)=='boolean' then return renderer end
end
local function layoutOverwritten(item,images,count,checkAll)
    -- UIDynamicNumber can write the same formatted value again. Inspect the
    -- actual transforms, including sparse slots and changes to just one digit.
    if changedRect(item.rect.sizeDelta,item.last_pw,item.last_ph) then return true end
    for i=1,count do
        local slot=images[i]
        local rect=slot.rect
        if item.managed_by_judge and slot.image.enabled~=slot.last_en then return true end
        -- Reading both Vector2 properties boxes two new values in xLua.
        -- hasMoved is a read-only hint. Never clear Transform.hasChanged,
        -- which belongs to the native UI and may have other consumers.
        if checkAll or not slot.renderer or slot.renderer.hasMoved~=false then
            if changedRect(rect.anchoredPosition,slot.last_x,0) or changedRect(rect.sizeDelta,slot.last_w,slot.last_h) then
                return true
            end
        end
    end
    return false
end
local function updateNumber(item,U,force,fc)
    -- A type=2 chord can cross a digit boundary during the same Unity pass.
    if force and item.managed_by_judge then return end
    local parent=item.transform or item.number.transform
    local childCount=parent.childCount
    if item.pool_count~=childCount then
        local pool={}
        for i=0,childCount-1 do
            local go=parent:GetChild(i).gameObject
            local image=go:GetComponent(typeof(U.UI.Image))
            if image then
                local ok,renderer=pcall(movementSignal,image)
                pool[#pool+1]={go=go,image=image,rect=image.rectTransform,renderer=ok and renderer or nil}
            end
        end
        item.pool=pool;item.pool_count=childCount;item.last_key=nil
        item.sprite_ids=item.sprite_ids or {}
    end
    if item.managed_by_judge and #item.pool<#item.text then
        -- The provider can take several callbacks to grow. Keep the old
        -- layout until it is ready and continue updating the other numbers.
        -- Synchronous validation has no frame driver to retry a missing pool.
        assert(fc~=nil,'Original judge Number glyph pool incomplete')
        item.wait_frame=item.wait_frame or fc
        if fc-item.wait_frame<16 then NativeUiNumber._dirty=math.max(2,NativeUiNumber._dirty or 0) end
        return
    end
    item.wait_frame=nil
    local images=item.images_buf;if not images then images={};item.images_buf=images end
    local chars=item.chars_buf;if not chars then chars={};item.chars_buf=chars end
    local count,activeMask=0,0
    local changed=item.last_key==nil or (item.managed_by_judge and item.last_managed_text~=item.text)
    for idx,slot in ipairs(item.pool) do
        local image=slot.image
        if item.managed_by_judge then
            count=count+1;images[count]=slot
        elseif slot.go.activeSelf~=false and image.enabled and image.color.a>0 then
            local sprite=image.sprite
            local id
            if sprite and sprite==slot.last_sprite then
                id=slot.last_id
            else
                local sname=sprite and sprite.name
                id=sname and item.sprite_ids[sname]
                if id==nil and sname then
                    id=tonumber(sname:match('%-(%d+)%.png$')) or false
                    item.sprite_ids[sname]=id
                end
                slot.last_sprite=sprite;slot.last_id=id
            end
            assert(id and id<=11,'Original Number selected Sprite has no glyph identity')
            count=count+1;images[count]=slot
            local ch=numberChars[id]
            if chars[count]~=ch then chars[count]=ch;changed=true end
            activeMask=activeMask+(1<<(idx-1))
        end
    end
    for i=count+1,#images do images[i]=nil;chars[i]=nil end
    assert(count<=30,'Original Number text exceeds source layout bound')
    changed=changed or count~=item.last_count or activeMask~=item.last_mask
    -- The provider rewrites the parent even for the same value. Always
    -- inspect it. Also verify every child on hits, text changes and a
    -- periodic sweep, including any late size-only write without movement.
    local sweep=fc and fc//64
    local checkAll=force or changed or not sweep or item.sweep~=sweep
    if sweep then item.sweep=sweep end
    local overwritten=item.last_key==nil or layoutOverwritten(item,images,count,checkAll)
    if not changed and not overwritten then return end
    local rendered=item.managed_by_judge and item.text or table.concat(chars,'',1,count)
    local plan=NativeUiNumber.Plan(item.config,rendered,item.plan)
    item.plan=plan
    assert(item.managed_by_judge or count==plan.slots,'Original Number glyph pool incomplete')
    local factor=item.config.units_per_pixel
    local pw,ph=plan.width*factor,plan.height*factor
    if overwritten or pw~=item.last_pw or ph~=item.last_ph then
        if not item.size_vec or pw~=item.last_pw or ph~=item.last_ph then
            item.size_vec=U.Vector2(pw,ph)
        end
        item.rect.sizeDelta=item.size_vec
        item.last_pw=pw;item.last_ph=ph
    end
    local rows=item.rows_buf
    if not rows then rows={};item.rows_buf=rows else for k in pairs(rows) do rows[k]=nil end end
    for _,row in ipairs(plan.rows) do rows[row.slot]=row end
    local zero=cachedZeroVec2;if not zero then zero=U.Vector2(0,0);cachedZeroVec2=zero end
    for i=1,count do
        local slot=images[i];local rect=slot.rect;local row=rows[i]
        if not slot.anchored then
            rect.anchorMin=zero;rect.anchorMax=zero;rect.pivot=zero
            slot.anchored=true
        end
        local visible=row~=nil
        if item.managed_by_judge and (overwritten or slot.last_en~=visible) then
            slot.image.enabled=visible;slot.last_en=visible
        end
        local x,w,h=0,0,0
        if row then x,w,h=row.left*factor,row.width*factor,row.height*factor end
        -- The provider may rewrite the original rects on every hit, even
        -- when the formatted digits have identical geometry. Unity copies
        -- these values, so restore from each slot's immutable vectors.
        if overwritten or slot.last_x~=x then
            if not slot.pos_vec or slot.last_x~=x then
                slot.pos_vec=x==0 and zero or U.Vector2(x,0)
            end
            rect.anchoredPosition=slot.pos_vec
            slot.last_x=x
        end
        if overwritten or slot.last_w~=w or slot.last_h~=h then
            if not slot.size_vec or slot.last_w~=w or slot.last_h~=h then
                slot.size_vec=(w==0 and h==0) and zero or U.Vector2(w,h)
            end
            rect.sizeDelta=slot.size_vec
            slot.last_w=w;slot.last_h=h
        end
    end
    item.last_key=rendered
    item.last_count=count;item.last_mask=activeMask
    item.layout_ver=(item.layout_ver or 0)+1
    if item.managed_by_judge then item.last_managed_text=item.text end
end
function NativeUiNumber.Update(fc,force)
    local items=NativeUiNumber.items
    if #items==0 then return end
    local U=CS.UnityEngine
    local scan=true
    if not force then
        if fc==nil then local time=U.Time;fc=time and time.frameCount end
        local dirty=NativeUiNumber._dirty or 0
        local period=fc and fc//16
        if period and dirty<=0 and NativeUiNumber._period==period then
            if not NativeUiNumber._animating then return end
            scan=false
        end
        NativeUiNumber._period=period
        if dirty>0 then NativeUiNumber._dirty=dirty-1 end
    end
    -- Only the expensive native layout scan is throttled. Sample a live
    -- pulse on every delivered frame, including the exact terminal state.
    local active=false
    for _,item in ipairs(items) do
        if scan then updateNumber(item,U,force,fc) end
        if item.combo and animateCombo(item,item.combo,U) then active=true end
    end
    NativeUiNumber._animating=active
end
