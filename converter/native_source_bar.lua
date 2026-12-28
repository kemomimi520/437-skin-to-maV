-- 437 BarFactory -> NoteSprite (0x4f29f0 kind=0, 0x4f1120 move).
-- Read original Key bar carriers; adapt appearance only. No queue, input,
-- judge, Replay, score eligibility or clock writes and no Free APIs.
local NativeSourceBars={}
local function _barAllocRows(state,count)
    local rows=state._rows
    if not rows then rows={};state._rows=rows end
    for i=#rows,count+1,-1 do rows[i]=nil end
    return rows
end
function NativeSourceBars.Assign(state,active,create,hide)
    local present=state._present
    if not present then present={};state._present=present
    else for k in pairs(present) do present[k]=nil end end
    local pool=state._row_pool
    if not pool then pool={};state._row_pool=pool end
    local rows=_barAllocRows(state,#active)
    -- BarFactoryCreate (0x4f3390) selects the LAST unused object in its
    -- creation vector. New admissions precede this frame's FIFO retirement.
    for idx=1,#active do
        local bar=active[idx]
        present[bar]=true
        local part=state.owners[bar]
        if not part then
            local parts=state.parts
            for i=1,#parts do if not parts[i].owner then part=parts[i] end end
            if not part then part=create(#parts+1);parts[#parts+1]=part end
            part.owner=bar;state.owners[bar]=part
        end
        local entry=pool[idx]
        if not entry then entry={};pool[idx]=entry end
        entry.bar=bar;entry.part=part
        rows[idx]=entry
    end
    for bar,part in pairs(state.owners) do
        if not present[bar] then hide(part);part.owner=nil;state.owners[bar]=nil end
    end
    return rows
end
local function barGeometryInto(recipe,barY,current,distance,out)
    local f=scale3float
    local ratio=barY>current+distance and 1 or f((barY-current)/distance)
    local x=NativeSourceGeometry.Position(recipe.start[1],recipe.finish[1],ratio)
    local y=NativeSourceGeometry.Position(recipe.start[2],recipe.finish[2],ratio)
    local w,h=recipe.size[1],recipe.size[2]
    if recipe.end_size and barY<=current+distance then
        w=NativeSourceGeometry.Position(w,recipe.end_size[1],ratio)
        h=NativeSourceGeometry.Position(h,recipe.end_size[2],ratio)
    end
    local cx,cy=NativeSourceGeometry.Center(x,y,w,h,recipe.anchor,recipe.rotate)
    local hw,hh=f(w*.5),f(h*.5)
    local r=f(-recipe.rotate*math.pi/180)
    local c,s=f(math.cos(r)),f(math.sin(r))
    local hwc,hws,hhc,hhs=hw*c,hw*s,hh*c,hh*s
    if out then
        out[1][1]=f(cx-hwc-hhs);out[1][2]=f(cy-hws+hhc)
        out[2][1]=f(cx+hwc-hhs);out[2][2]=f(cy+hws+hhc)
        out[3][1]=f(cx-hwc+hhs);out[3][2]=f(cy-hws-hhc)
        out[4][1]=f(cx+hwc+hhs);out[4][2]=f(cy+hws-hhc)
        return out
    end
    return {
        {f(cx-hwc-hhs),f(cy-hws+hhc)},
        {f(cx+hwc-hhs),f(cy+hws+hhc)},
        {f(cx-hwc+hhs),f(cy-hws-hhc)},
        {f(cx+hwc+hhs),f(cy+hws-hhc)},
    }
end
function NativeSourceBars.Geometry(recipe,barY,current,distance)
    return barGeometryInto(recipe,barY,current,distance,nil)
end
function NativeSourceBars.Reset()
    local state=NativeSourceBars.state
    if state then
        for _,part in ipairs(state.parts) do NativeSourcePart3Mesh.DisposeSprite(part) end
        for _,row in pairs(state.masked) do
            if not row.renderer:Equals(nil) then row.renderer.enabled=row.enabled end
        end
        if state.saved_bar_window then
            local sw=state.saved_bar_window
            if sw.layer and not (sw.layer.Equals and sw.layer:Equals(nil)) then
                pcall(function()
                    sw.layer.judgeWindowUp=sw.judgeUp
                    sw.layer.judgeWindowDown=sw.judgeDown
                    sw.layer.displayWindowUpY=sw.dispUp
                    sw.layer.displayWindowDownY=sw.dispDown
                end)
            end
        end
    end
    NativeSourceBars.state=nil
end
local function resolveBarVersionReader(layer,state)
    if state.ver_checked then return end
    state.ver_checked=true
    pcall(function()
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic, DeclaredOnly')
        local kind=layer:GetType()
        while kind do
            local fields=kind:GetFields(flags)
            for i=0,fields.Length-1 do
                local f=fields[i]
                if f.FieldType.IsGenericType and f.FieldType:GetGenericTypeDefinition().FullName=='System.Collections.Generic.List`1' then
                    local list=f:GetValue(layer)
                    if list then
                        local vf=list:GetType():GetField('_version',CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, NonPublic'))
                        if vf then
                            state.list_field=f;state.ver_field=vf
                            return
                        end
                    end
                end
            end
            kind=kind.BaseType
        end
    end)
end
local function maskNativeBars(state,U)
    local layer=state.bar_layer
    if not layer and not state.layer_searched and CS.Malody and CS.Malody.Play and CS.Malody.Play.BarLayer then
        layer=U.Object.FindObjectOfType(typeof(CS.Malody.Play.BarLayer))
        state.bar_layer=layer
        state.bar_transform=layer and layer.transform or nil
        state.bar_child_count=nil
        state.layer_searched=layer~=nil
        if layer then
            resolveBarVersionReader(layer,state)
            pcall(function()
                if type(layer.judgeWindowUp)=='number' and type(layer.displayWindowUpY)=='number' then
                    state.saved_bar_window={
                        layer=layer,
                        judgeUp=layer.judgeWindowUp,
                        judgeDown=layer.judgeWindowDown,
                        dispUp=layer.displayWindowUpY,
                        dispDown=layer.displayWindowDownY,
                    }
                    layer.judgeWindowUp=-1e9
                    layer.judgeWindowDown=1e9
                    layer.displayWindowUpY=-1e9
                    layer.displayWindowDownY=1e9
                end
            end)
        end
    end
    if state.saved_bar_window and state.bar_empty_settled then
        local tick=(state.recheck_tick or 0)+1;state.recheck_tick=tick
        if (tick%30)~=0 then return end
        local bl=state.saved_bar_window.layer
        if bl and not (bl.Equals and bl:Equals(nil)) and (bl.displayWindowUpY~=-1e9 or bl.judgeWindowUp~=-1e9) then
            pcall(function()
                bl.judgeWindowUp=-1e9
                bl.judgeWindowDown=1e9
                bl.displayWindowUpY=-1e9
                bl.displayWindowDownY=1e9
            end)
            state.bar_empty_settled=false;state.bar_zero_frames=0
        else
            return
        end
    end
    local renderers=state.native_renderers
    local usedFallback=true
    if layer and state.bar_transform then
        usedFallback=false
        if state.list_field and state.ver_field and renderers then
            local list=state.bar_list
            if not list then
                list=state.list_field:GetValue(layer)
                state.bar_list=list
            end
            if list then
                local tick=(state.ver_tick or 0)+1;state.ver_tick=tick
                local cnt=list.Count
                if cnt==0 and state.saved_bar_window then
                    state.bar_zero_frames=(state.bar_zero_frames or 0)+1
                    if state.bar_zero_frames>=2 then state.bar_empty_settled=true;return end
                else
                    state.bar_zero_frames=0
                end
                local tail=cnt>0 and list[cnt-1] or nil
                if state.last_list_cnt==cnt and state.last_list_tail==tail and (tick%30)~=0 then
                    return
                end
                local ver=state.ver_field:GetValue(list)
                state.last_list_cnt=cnt;state.last_list_tail=tail
                if ver==state.last_list_ver then return end
                state.last_list_ver=ver
            end
        end
        local transform=state.bar_transform
        local count=transform.childCount
        if state.bar_child_count~=count or not renderers then
            renderers={}
            for i=0,count-1 do
                local child=transform:GetChild(i)
                local renderer=child and child.gameObject:GetComponent(typeof(U.SpriteRenderer))
                if renderer then
                    renderers[#renderers+1]=renderer
                    local id=renderer:GetInstanceID()
                    if not state.masked[id] then state.masked[id]={renderer=renderer,enabled=renderer.enabled} end
                end
            end
            state.native_renderers=renderers
            state.bar_child_count=count
        end
    else
        local tick=(state.fallback_tick or 0)+1
        state.fallback_tick=tick
        if not renderers or (#renderers==0 and tick%30==1) then
            renderers={}
            local native=U.Object.FindObjectsOfType(typeof(CS.Malody.Scene.Play.Note.PlayBarKey),false)
            for i=0,native.Length-1 do
                local renderer=native[i].gameObject:GetComponent(typeof(U.SpriteRenderer))
                if renderer then
                    renderers[#renderers+1]=renderer
                    local id=renderer:GetInstanceID()
                    if not state.masked[id] then state.masked[id]={renderer=renderer,enabled=renderer.enabled} end
                end
            end
            state.native_renderers=renderers
        end
    end
    for i=1,#renderers do
        local renderer=renderers[i]
        if renderer and (not usedFallback or not renderer:Equals(nil)) and renderer.enabled then
            local id=renderer:GetInstanceID()
            if not state.masked[id] then state.masked[id]={renderer=renderer,enabled=true} end
            renderer.enabled=false
        end
    end
end
local function hideBarPart(part)
    if part.last_active~=false then part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false end
end
function NativeSourceBars.Update(pool,recipe,suppress)
    if not recipe and not suppress then return end
    local U=CS.UnityEngine
    local state=NativeSourceBars.state
    if not recipe then
        if not state then
            state={parts={},owners={},masked={}}
            NativeSourceBars.state=state
        end
        maskNativeBars(state,U)
        return
    end
    if not pool or not pool.frame then return end
    if not state then
        local bars,begin=NativeSourceInput.Bars(pool.input,pool.scroll)
        state={lifetime=LegacyLifetime.NewBars(bars),parts={},owners={},masked={},begin=begin,
            pts={{0,0},{0,0},{0,0},{0,0}}}
        NativeSourceBars.state=state
    end
    -- Native bar checkout restores its renderer. Mask the real provider each
    -- post-layer frame using cached BarLayer children instead of scanning the scene.
    maskNativeBars(state,U)
    local frame=pool.frame
    local active=LegacyLifetime.StepBars(state.lifetime,frame and NATIVE_SOURCE_POOL.judge_time or 0,
        frame.display_y,pool.config.distance)
    local createFn=state._createFn
    if not createFn or state._createPool~=pool or state._createRecipe~=recipe then
        createFn=function(index)
            local order=(recipe.before_notes and -32768 or pool.config.base+pool.config.capacity*5)+index-1
            assert(order<=32767 and (not recipe.before_notes or order<pool.config.base),
                'Source bar painter order exceeds the native range')
            return NativeSourcePart3Mesh.NewSprite(pool.root,'legacy-source-bar-slot-'..index,
                NativeUiSampling.Sprite(recipe.file),order)
        end
        state._createFn=createFn;state._createPool=pool;state._createRecipe=recipe
    end
    local rows=NativeSourceBars.Assign(state,active,createFn,hideBarPart)
    if #rows==0 then return end
    local rootT=pool.rootTransform or pool.root.transform
    local plane=pool.config.motion.legacy_play_plane
    local cam=pool.noteCamera
    -- The verified hardware path submits four source-space points and
    -- returns before using a depth mapper. Build it only on the fallback.
    local mesh=NativeSourcePart3Mesh
    local hw=mesh.EnsureHwPlane and mesh.EnsureHwPlane(cam,plane,rootT)
    local depth
    if not hw then
        if mesh.EnsureFrameMapper then depth=mesh.EnsureFrameMapper(cam,rootT)
        else depth=cam:WorldToScreenPoint(rootT.position).z end
    end
    local barTint=recipe.color or state._defaultTint
    if not barTint then barTint={255,255,255};state._defaultTint=barTint end
    local ptsBuf=state.pts
    local dist=pool.config.distance
    local dispY=frame.display_y
    for i=1,#rows do
        local row=rows[i]
        local part,bar=row.part,row.bar
        if part._named_offset~=bar.offset then
            part.object.name='legacy-source-bar-'..string.format('%.17g',bar.offset)
            part._named_offset=bar.offset
        end
        local points=barGeometryInto(recipe,bar.displayY,dispY,dist,ptsBuf)
        mesh.UpdateSprite(part,points,plane,cam,rootT,depth,barTint,nil,hw)
    end
end
