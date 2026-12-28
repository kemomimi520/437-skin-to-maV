-- Ordinary Key UI only. The game owns chart parsing, note motion, input,
-- judgement, score, replay and submission. No Free API or note callback.
local active={}
local inputActive={}
local nativeChartPlayer
local nativeIsPlayingGetter
local function liveChartPlaying()
    if not nativeChartPlayer then
        nativeIsPlayingGetter=nil
        local ok,players=pcall(function()
            if xlua and xlua.load_assembly then
                pcall(xlua.load_assembly,'UnityEngine.CoreModule')
                pcall(xlua.load_assembly,'Assembly-CSharp')
            end
            local U=CS and CS.UnityEngine
            local CP=CS and CS.Malody and CS.Malody.Play and CS.Malody.Play.ChartPlayer
            if U and U.Object and CP and typeof(CP)~=nil then
                return U.Object.FindObjectsOfType(typeof(CP),false)
            end
            return nil
        end)
        if ok and players and players.Length and players.Length>0 then
            nativeChartPlayer=players[0]
        else
            return nil
        end
    end
    if not nativeIsPlayingGetter then
        -- xLua C# proxies raise errors when indexing obfuscated/absent members,
        -- so probe each getter strategy in an isolated pcall.
        local ok1,val1=pcall(function() return nativeChartPlayer.IsPlaying end)
        if ok1 and type(val1)=='boolean' then
            nativeIsPlayingGetter=function(p) return p.IsPlaying end
            return val1
        end
        local ok2,val2=pcall(function() return nativeChartPlayer:get_IsPlaying() end)
        if ok2 and type(val2)=='boolean' then
            nativeIsPlayingGetter=function(p) return p:get_IsPlaying() end
            return val2
        end
        local ok3,val3=pcall(function()
            local props=nativeChartPlayer:GetType():GetProperties(20)
            for i=0,props.Length-1 do
                local m=props[i]:GetGetMethod()
                if m and m.Name=='get_IsPlaying' then
                    local pName=props[i].Name
                    if pName then
                        local okP,vP=pcall(function() return nativeChartPlayer[pName] end)
                        if okP and type(vP)=='boolean' then
                            nativeIsPlayingGetter=function(p) return p[pName] end
                            return vP
                        end
                    end
                    local okDel,del=pcall(function()
                        local open=CS.System.Type.GetType('System.Func`1')
                        local closed=open and open:MakeGenericType(typeof(CS.System.Boolean))
                        return closed and CS.System.Delegate.CreateDelegate(closed,nativeChartPlayer,m)
                    end)
                    if okDel and del then
                        nativeIsPlayingGetter=function() return del() end
                        return del()
                    end
                    local prop=props[i]
                    nativeIsPlayingGetter=function(p) return prop:GetValue(p,nil) end
                    return prop:GetValue(nativeChartPlayer,nil)
                end
            end
            return nil
        end)
        if ok3 and type(val3)=='boolean' then return val3 end
        nativeChartPlayer=nil
        nativeIsPlayingGetter=nil
        return nil
    end
    local ok,playing=pcall(nativeIsPlayingGetter,nativeChartPlayer)
    if ok and type(playing)=='boolean' then return playing end
    nativeChartPlayer=nil
    nativeIsPlayingGetter=nil
    return nil
end
local nativeScriptRuntime
local nativePhaseGetter
local nativeSceneLoadedOnce=false
local function liveSceneLoaded()
    if nativeSceneLoadedOnce then return true end
    if not nativeScriptRuntime then
        nativePhaseGetter=nil
        local ok,inst=pcall(function()
            if xlua and xlua.load_assembly then
                pcall(xlua.load_assembly,'Assembly-CSharp')
                pcall(xlua.load_assembly,'UnityEngine.CoreModule')
            end
            local U=CS and CS.UnityEngine
            local SR=CS and CS.Malody and CS.Malody.Scene and CS.Malody.Scene.Play and CS.Malody.Scene.Play.Skin and CS.Malody.Scene.Play.Skin.SkinScriptRuntime
            if U and U.Object and SR and typeof(SR)~=nil then
                local runtimes=U.Object.FindObjectsOfType(typeof(SR),true)
                if runtimes and runtimes.Length and runtimes.Length>0 then
                    for i=0,runtimes.Length-1 do
                        if runtimes[i].gameObject.activeInHierarchy then return runtimes[i] end
                    end
                    return runtimes[0]
                end
            end
            return nil
        end)
        if ok and inst then
            nativeScriptRuntime=inst
        else
            return nil
        end
    end
    if not nativePhaseGetter then
        local ok1,v1=pcall(function() return nativeScriptRuntime:get_Phase() end)
        if ok1 and v1~=nil then
            nativePhaseGetter=function(r) return CS.System.Convert.ToInt32(r:get_Phase())>=2 end
            return CS.System.Convert.ToInt32(v1)>=2
        end
        local ok2,v2=pcall(function() return nativeScriptRuntime.Phase end)
        if ok2 and v2~=nil then
            nativePhaseGetter=function(r) return CS.System.Convert.ToInt32(r.Phase)>=2 end
            return CS.System.Convert.ToInt32(v2)>=2
        end
        local ok3,v3=pcall(function()
            local props=nativeScriptRuntime:GetType():GetProperties(20)
            for i=0,props.Length-1 do
                local m=props[i]:GetGetMethod()
                if m and m.Name=='get_Phase' then
                    local prop=props[i]
                    nativePhaseGetter=function(r) return CS.System.Convert.ToInt32(prop:GetValue(r,nil))>=2 end
                    return CS.System.Convert.ToInt32(prop:GetValue(nativeScriptRuntime,nil))>=2
                end
            end
            return nil
        end)
        if ok3 and type(v3)=='boolean' then return v3 end
        nativeScriptRuntime=nil
        nativePhaseGetter=nil
        return nil
    end
    local ok,loaded=pcall(nativePhaseGetter,nativeScriptRuntime)
    if ok and type(loaded)=='boolean' then
        if loaded then nativeSceneLoadedOnce=true end
        return loaded
    end
    nativeScriptRuntime=nil
    nativePhaseGetter=nil
    return nil
end
local function liveScreenAspect()
    if Game and Game.Width and Game.Height then
        local gw,gh=Game:Width(),Game:Height()
        if type(gw)=='number' and type(gh)=='number' and gh>0 then return gw/gh end
    end
    local S=CS and CS.UnityEngine and CS.UnityEngine.Screen
    if S then
        local sw,sh=S.width,S.height
        if type(sw)=='number' and type(sh)=='number' and sh>0 then return sw/sh end
    end
    return nil
end
local function evalAffineX(aff,aspect)
    return aff[1]*aspect+aff[2]
end
local function findNativeModule(name)
    -- Malody.Scene.Play.Skin.bet.Find returns SkinRuntimeDummy instead of nil
    -- when SkinRuntime.throwError is false (normal gameplay outside probes).
    local module=Module:Find(name)
    if not module then return nil end
    local tp=module.GetType and module:GetType()
    if tp and tp.FullName=='Malody.Scene.Play.Skin.Module.SkinRuntimeDummy' then return nil end
    return module
end
local function nativePrepareRuntimeData(data)
    if data._skip_next_prepare then data._skip_next_prepare=nil;return end
    for _,config in ipairs(data.configs or {}) do
        if config.branch_config and findNativeModule(config.marker) then
            -- A missing optional field in the active configuration means
            -- absent. Never inherit it from the default branch or a retry.
            for _,other in ipairs(data.configs) do
                for k in pairs(other.branch_config or {}) do data[k]=nil end
            end
            for k,v in pairs(config.branch_config) do data[k]=v end
            break
        end
    end
    local aspect=liveScreenAspect()
    if not aspect then return end
    if data.source_visual_pool then
        local pool=data.source_visual_pool
        if pool.motion and pool.motion.legacy_play_plane and pool.motion.legacy_play_plane.source_projection then
            local p=pool.motion.legacy_play_plane.source_projection
            p[1]=p[6]/aspect
        end
        if pool.x_affine then
            local xa=pool.x_affine
            local centers={}
            for i,c in ipairs(xa.lane_centers_x) do centers[i]=evalAffineX(c,aspect) end
            local keys=xa.keys
            local spacing=keys>1 and ((centers[keys]-centers[1])/(keys-1)) or math.max(evalAffineX(xa.note1_size_x,aspect),100)
            local width=spacing*keys
            local live_scale=width/(720*14/9)
            local field_offset_x=(centers[1]+centers[keys])*.5-aspect*360
            pool.field_offset_x=field_offset_x*1.5/live_scale
            xa.live_scale=live_scale
            xa.live_judge=math.floor(xa.judge_line_720*1.5/live_scale-160+0.5)
        end
    end
    for _,recipe in ipairs(data.scale3_recipes or {}) do
        local rx=recipe.x_affine
        if rx then
            if recipe.factory=='scale3' then
                local w=evalAffineX(rx.size_x,aspect)
                if data.source_visual_pool and data.source_visual_pool.x_affine and data.source_visual_pool.x_affine.lane_centers_x then
                    local xa=data.source_visual_pool.x_affine;local c={}
                    for i,p in ipairs(xa.lane_centers_x) do c[i]=evalAffineX(p,aspect) end
                    recipe.lane_width_720=xa.keys>1 and ((c[xa.keys]-c[1])/(xa.keys-1)) or math.max(w,100)
                end
                if recipe.layout and recipe.layout.size then recipe.layout.size[1]=w end
            else
                local sx=evalAffineX(rx.start_x,aspect);local ex=evalAffineX(rx.end_x,aspect)
                local w=evalAffineX(rx.size_x,aspect)
                local final_w=rx.size2_x and evalAffineX(rx.size2_x,aspect) or w
                recipe.start_x=sx;recipe.end_x=ex
                if data.source_visual_pool and data.source_visual_pool.x_affine then
                    local xa=data.source_visual_pool.x_affine;local c={}
                    for i,p in ipairs(xa.lane_centers_x) do c[i]=evalAffineX(p,aspect) end
                    recipe.lane_width_720=xa.keys>1 and ((c[xa.keys]-c[1])/(xa.keys-1)) or math.max(w,100)
                end
                recipe.tap_head_size[1]=w;if rx.size_auto_h then recipe.tap_head_size[2]=w*rx.tap_aspect end
                recipe.head_size[1]=w;if rx.size_auto_h then recipe.head_size[2]=w*rx.head_aspect end
                local width_end=(rx.size2_x and final_w>0 and math.abs(final_w-w)>=0.0001) and final_w or w
                recipe.tail_size[1]=width_end;if rx.size_auto_h then recipe.tail_size[2]=width_end*rx.tail_aspect end
                if recipe.legacy_size_end then recipe.legacy_size_end[1]=w end
                if recipe.legacy_size_start then recipe.legacy_size_start[1]=final_w end
                recipe.tile_width=rx.size2_x and final_w or w
            end
        end
    end
    if data.source_bar and data.source_bar.x_affine then
        local bx=data.source_bar.x_affine;local b=data.source_bar
        b.start[1]=evalAffineX(bx.start,aspect)
        b.finish[1]=evalAffineX(bx.finish,aspect)
        local w=evalAffineX(bx.size,aspect);b.size[1]=w
        if bx.auto_h then b.size[2]=w*bx.aspect end
        if bx.end_size and b.end_size then
            local w2=evalAffineX(bx.end_size,aspect);b.end_size[1]=w2
            if bx.auto_h then b.end_size[2]=w2*bx.aspect end
        end
    end
end
local syncHitsoundVolume,resetHitsoundState
local function hasConfiguredHitsounds()
    if #(DATA.hitsounds or {})>0 then return true end
    for _,cfg in ipairs(DATA.configs or {}) do
        if cfg.branch_config and #(cfg.branch_config.hitsounds or {})>0 then return true end
    end
    return false
end
if DATA.source_visual_pool then
    -- Original SkinScriptRuntime.OnStart(true) invokes its OWN OnRetry
    -- action. Init is not repeated on retry. Do not infer a new attempt from
    -- a backwards clock adjustment, or keep carriers from the previous load.
    function OnRetry()
        if NativeSourcePlaneUI then NativeSourcePlaneUI.Reset() end
        if NativeSourceBars then NativeSourceBars.Reset() end
        if NativeUiFrames then NativeUiFrames.Reset() end
        if NativeUiEvents then NativeUiEvents.Reset() end
        if NativeUiJudge then NativeUiJudge.Reset() end
        if NativeUiMotion then NativeUiMotion.Reset() end
        if NativeUiMeter then NativeUiMeter.Reset() end
        if NativeUiNumber then
            if NativeUiNumber.Reset then NativeUiNumber.Reset() else NativeUiNumber._dirty=10 end
        end
        nativePrepareRuntimeData(DATA)
        initScale3Admission(DATA)
        initNoteAdmission(DATA)
        initNativeSourcePool(DATA)
        if syncHitsoundVolume then syncHitsoundVolume(true,true) end
    end
elseif NativeUiNumber then
    function OnRetry() NativeUiNumber.Reset() end
end
if DATA.scale3_recipes or DATA.hold_policy or DATA.hold_policies or NativeUiEvents or NativeUiJudge or NativeUiNumber or hasConfiguredHitsounds() then
    function OnHit()
        if syncHitsoundVolume then syncHitsoundVolume(false,false) end
        if NATIVE_FRAME_DRIVER then NATIVE_FRAME_DRIVER.hits=NATIVE_FRAME_DRIVER.hits+1 end
        if NativeUiNumber then
            NativeUiNumber._dirty=2
            if NativeUiNumber.items and #NativeUiNumber.items>0 and NativeUiNumber.Update then
                NativeUiNumber.Update(nil,true)
            end
        end
        if NativeUiMeter then NativeUiMeter._dirty=true end
        local event=(NativeUiMusicbar and NativeUiMusicbar._hit_event) or Game:HitEvent()
        if NativeUiEvents then NativeUiEvents.Hit(event) end
        if NativeUiJudge then NativeUiJudge.Hit(event) end
        if DATA.source_visual_pool then nativeSourcePoolHit(event)
        else
            if holdVisualHit then holdVisualHit() end
            if scale3VisualHit then scale3VisualHit() end
        end
    end
end
local syncIdleDefaultCover,resetIdleCoverState
do
local idleCoverState={checked=false,empty=false,targets=nil,track=nil,lastActive=nil,getHas=nil,getRatio=nil,missTick=0}
function resetIdleCoverState()
    idleCoverState={checked=false,empty=false,hidden=false,targets=nil,track=nil,lastActive=nil,getHas=nil,getRatio=nil,missTick=0}
end
local function buildTrackPropGetter(track,prop,getter)
    local ok1,val1=pcall(function() return track[prop] end)
    if ok1 and val1~=nil then
        return function(t) return t[prop] end,true,val1
    end
    local ok2,val2=pcall(function() return track[getter](track) end)
    if ok2 and val2~=nil then
        return function(t) return t[getter](t) end,true,val2
    end
    return nil,false,nil
end
local function collectRenderComps(go,kinds,out)
    local seen={}
    local function visit(tr)
        if not tr then return end
        local g=tr.gameObject
        if g then
            for _,k in ipairs(kinds) do
                local ok,comp=pcall(g.GetComponent,g,typeof(k))
                if ok and comp and not (comp.Equals and comp:Equals(nil)) and not seen[comp] then
                    seen[comp]=true
                    out[#out+1]={comp=comp,enabled=comp.enabled}
                end
            end
        end
        for i=0,tr.childCount-1 do visit(tr:GetChild(i)) end
    end
    visit(go.transform)
end
function syncIdleDefaultCover(force,fc)
    if not force and idleCoverState.empty then return end
    if not (CS and CS.UnityEngine and CS.UnityEngine.Object and CS.Malody and CS.Malody.Scene and CS.Malody.Scene.Play) then return end
    local U=CS.UnityEngine
    if not force and idleCoverState.checked then
        local frame=fc~=nil and fc or (U.Time and U.Time.frameCount)
        if frame~=nil and idleCoverState.period==frame//60 then return end
        idleCoverState.period=frame and frame//60
    end
    local W=CS.Malody.Scene.Play.Widget and CS.Malody.Scene.Play.Widget.WidgetKeyTrack3D
    if not (W and typeof(W)~=nil) then return end
    local track=idleCoverState.track
    if not track or (track.Equals and track:Equals(nil)) then
        if not force then
            idleCoverState.missTick=(idleCoverState.missTick or 0)+1
            if idleCoverState.missTick>1 and (idleCoverState.missTick%60)~=0 then return end
        end
        local ok,found=pcall(U.Object.FindObjectOfType,typeof(W))
        if not ok or not found then return end
        track=found;idleCoverState.track=track
        idleCoverState.getHas=nil;idleCoverState.getRatio=nil
    end
    local okHas,hasCover
    if idleCoverState.getHas then
        okHas,hasCover=pcall(idleCoverState.getHas,track)
    else
        idleCoverState.getHas,okHas,hasCover=buildTrackPropGetter(track,'HasCover','get_HasCover')
    end
    local okRatio,ratio
    if idleCoverState.getRatio then
        okRatio,ratio=pcall(idleCoverState.getRatio,track)
    else
        idleCoverState.getRatio,okRatio,ratio=buildTrackPropGetter(track,'CoverRatio','get_CoverRatio')
    end
    if not okHas or not okRatio then return end
    local coverActive=hasCover and ratio<0.999
    if idleCoverState.checked and idleCoverState.lastActive==coverActive then return end
    idleCoverState.lastActive=coverActive
    if not idleCoverState.targets then
        if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UI') end
        local kinds={}
        if U.Renderer and typeof(U.Renderer)~=nil then kinds[#kinds+1]=U.Renderer end
        if U.UI and U.UI.Graphic and typeof(U.UI.Graphic)~=nil then kinds[#kinds+1]=U.UI.Graphic end
        local list={}
        local D=CS.Malody.Scene.Play.Skin and CS.Malody.Scene.Play.Skin.SkinRuntimeDef
        if D and typeof(D)~=nil and #kinds>0 then
            local okDefs,defs=pcall(function() return U.Object.FindObjectsOfType(typeof(D),true) end)
            if okDefs and defs then
                for i=0,defs.Length-1 do
                    local def=defs[i]
                    local okType,kind=pcall(function() return CS.System.Convert.ToInt32(def.type) end)
                    if okType and kind==15 and def.gameObject then
                        local comps={}
                        collectRenderComps(def.gameObject,kinds,comps)
                        if #comps>0 then list[#list+1]={go=def.gameObject,comps=comps} end
                    end
                end
            end
        end
        if #kinds>0 then
            pcall(function()
                local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic')
                local f=track:GetType():GetField('transformsAsCover',flags)
                local arr=f and f:GetValue(track)
                if arr then
                    for i=0,arr.Length-1 do
                        local tr=arr[i]
                        if tr and tr.gameObject then
                            local comps={}
                            collectRenderComps(tr.gameObject,kinds,comps)
                            if #comps>0 then list[#list+1]={go=tr.gameObject,comps=comps} end
                        end
                    end
                end
            end)
        end
        idleCoverState.targets=list
    end
    idleCoverState.checked=true
    if #idleCoverState.targets==0 then
        idleCoverState.empty=true
        return
    end
    local show=coverActive
    for _,item in ipairs(idleCoverState.targets) do
        for _,entry in ipairs(item.comps) do
            if entry.comp and not (entry.comp.Equals and entry.comp:Equals(nil)) then
                entry.comp.enabled=show and entry.enabled or false
            end
        end
    end
end
end
do
local hitsoundState={reflReady=false,reflFailed=false,cfgTried=false,cfgProvider=nil,cfgBool=nil,cfgInt=nil,
    ks=nil,ksType=nil,ksZjt=nil,ksZea=nil,srsType=nil,srsYvm=nil,srmEhr=nil,cdmSetVol=nil,cdmVsk=nil,
    targets=nil,lastScale=nil,checkTick=0}
function resetHitsoundState()
    hitsoundState={reflReady=false,reflFailed=false,cfgTried=false,cfgProvider=nil,cfgBool=nil,cfgInt=nil,
        ks=nil,ksType=nil,ksZjt=nil,ksZea=nil,srsType=nil,srsYvm=nil,srmEhr=nil,cdmSetVol=nil,cdmVsk=nil,
        targets=nil,lastScale=nil,checkTick=0}
end
local function isAliveUnityObj(obj)
    return obj~=nil and not (obj.Equals and obj:Equals(nil))
end
local function findFieldByPredicate(tp,flags,pred)
    if not (tp and tp.GetFields) then return nil end
    local ok,fields=pcall(tp.GetFields,tp,flags)
    if not (ok and fields and fields.Length) then return nil end
    local found
    for i=0,fields.Length-1 do
        local f=fields[i]
        if f and pred(f) then
            if found then return nil end
            found=f
        end
    end
    return found
end
local function ensureHitsoundReflection()
    if hitsoundState.reflReady then return true end
    if hitsoundState.reflFailed then return false end
    local ok=pcall(function()
        if xlua and xlua.load_assembly then
            pcall(xlua.load_assembly,'Assembly-CSharp')
            pcall(xlua.load_assembly,'UnityEngine.CoreModule')
        end
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic')
        local SRS=CS.Malody.Scene.Play.Skin.Module.SkinRuntimeSound
        local SRM=CS.Malody.Scene.Play.Skin.Module.SkinRuntimeModule
        assert(SRS and typeof(SRS)~=nil and SRM and typeof(SRM)~=nil)
        hitsoundState.srsType=SRS
        local srsTp=typeof(SRS)
        local srmTp=typeof(SRM)
        local yvmField=srsTp:GetField('yvm',flags)
        if not yvmField then
            yvmField=findFieldByPredicate(srsTp,flags,function(f)
                local ft=f.FieldType
                return ft and ft.GetMethod and ft:GetMethod('set_Volume')~=nil
            end)
        end
        hitsoundState.srsYvm=yvmField
        local ehrField=srmTp:GetField('ehr',flags)
        if not ehrField then
            ehrField=findFieldByPredicate(srmTp,flags,function(f)
                local fn=f.FieldType and f.FieldType.FullName or ''
                return fn:find('List`1',1,true)~=nil and fn:find('SkinRuntimeModule',1,true)~=nil
            end)
        end
        hitsoundState.srmEhr=ehrField
        local CDM=(hitsoundState.srsYvm and hitsoundState.srsYvm.FieldType) or (CS.Malody.Audio and typeof(CS.Malody.Audio.cdm))
        if CDM then
            hitsoundState.cdmType=CDM
            hitsoundState.cdmSetVol=CDM:GetMethod('set_Volume')
            local vskField=CDM:GetField('vsk',flags)
            if not vskField then
                vskField=findFieldByPredicate(CDM,flags,function(f)
                    return f.FieldType and f.FieldType.FullName=='System.Single'
                end)
            end
            hitsoundState.cdmVsk=vskField
        end
        local KS=CS.Malody.Play and CS.Malody.Play.Sound and CS.Malody.Play.Sound.KeySoundBase
        if KS and typeof(KS)~=nil then
            hitsoundState.ksType=KS
            local ksTp=typeof(KS)
            local zjtField=ksTp:GetField('zjt',flags)
            if not zjtField then
                zjtField=findFieldByPredicate(ksTp,flags,function(f)
                    return f.FieldType and f.FieldType.FullName=='System.Boolean'
                end)
            end
            hitsoundState.ksZjt=zjtField
            local zeaField=ksTp:GetField('zea',flags)
            if not zeaField and CDM then
                zeaField=findFieldByPredicate(ksTp,flags,function(f)
                    return f.FieldType and (f.FieldType==CDM or (f.FieldType.FullName and f.FieldType.FullName==CDM.FullName))
                end)
            end
            hitsoundState.ksZea=zeaField
        end
        local KSP=CS.Malody.Play and CS.Malody.Play.Sound and CS.Malody.Play.Sound.KeySoundPlayer
        if KSP and typeof(KSP)~=nil then
            local kspTp=typeof(KSP)
            local zvsField=kspTp:GetField('zvs',flags)
            if not zvsField then
                zvsField=findFieldByPredicate(kspTp,flags,function(f)
                    return f.FieldType and f.FieldType.FullName=='System.Single'
                end)
            end
            hitsoundState.kspZvs=zvsField
        end
    end)
    if ok and hitsoundState.srsYvm and (hitsoundState.cdmSetVol or hitsoundState.cdmVsk) then
        hitsoundState.reflReady=true
        return true
    end
    hitsoundState.reflFailed=true
    return false
end
local function setupHitsoundConfigReader(parentTransform)
    if hitsoundState.cfgTried then return isAliveUnityObj(hitsoundState.cfgProvider) end
    hitsoundState.cfgTried=true
    local ok,provider,mBool,mInt=pcall(function()
        local U=CS.UnityEngine
        local CVP=CS.Malody and CS.Malody.UI and CS.Malody.UI.ConfigValueProvider
        if not (U and CVP and typeof(CVP)~=nil) then return nil end
        local generic=typeof(CVP):GetMethod('GetValue')
        if not generic then return nil end
        local bArr=CS.System.Array.CreateInstance(typeof(CS.System.Type),1)
        bArr[0]=typeof(CS.System.Boolean)
        local iArr=CS.System.Array.CreateInstance(typeof(CS.System.Type),1)
        iArr[0]=typeof(CS.System.Int32)
        local mb=generic:MakeGenericMethod(bArr)
        local mi=generic:MakeGenericMethod(iArr)
        if not (mb and mi) then return nil end
        local go=U.GameObject('NativeHitsoundConfig')
        if parentTransform then go.transform:SetParent(parentTransform,false) end
        local comp=go:AddComponent(typeof(CVP))
        comp.perMode=false
        return comp,mb,mi
    end)
    if ok and provider and mBool and mInt then
        hitsoundState.cfgProvider=provider
        hitsoundState.cfgBool=mBool
        hitsoundState.cfgInt=mInt
        return true
    end
    return false
end
local function unboxBool(val)
    if type(val)=='boolean' then return val end
    if val~=nil and CS.System and CS.System.Convert and CS.System.Convert.ToBoolean then
        local ok,b=pcall(CS.System.Convert.ToBoolean,val)
        if ok and type(b)=='boolean' then return b end
    end
    return nil
end
local function unboxNum(val)
    if type(val)=='number' then return val end
    if val~=nil and CS.System and CS.System.Convert and CS.System.Convert.ToDouble then
        local ok,n=pcall(CS.System.Convert.ToDouble,val)
        if ok and type(n)=='number' then return n end
    end
    return nil
end
local function readHitsoundScale()
    if isAliveUnityObj(hitsoundState.cfgProvider) and hitsoundState.cfgBool and hitsoundState.cfgInt then
        local ok,val=pcall(function()
            local p=hitsoundState.cfgProvider
            p.perMode=false
            p.configKey='key_sound'
            local enabled=unboxBool(hitsoundState.cfgBool:Invoke(p,nil))
            if enabled==false then return 0 end
            p.configKey='auto_key'
            local autoKey=unboxBool(hitsoundState.cfgBool:Invoke(p,nil))
            if autoKey==true then return 0 end
            p.configKey='hit_volume'
            local hv=unboxNum(hitsoundState.cfgInt:Invoke(p,nil))
            if enabled==true and type(hv)=='number' then return math.max(0,math.min(1,hv/100)) end
            return nil
        end)
        if ok and type(val)=='number' then return val end
    end
    if hitsoundState.ksType and typeof(hitsoundState.ksType)~=nil and hitsoundState.ksZjt then
        local ks=hitsoundState.ks
        if not isAliveUnityObj(ks) then
            local okFind,found=pcall(function()
                return CS.UnityEngine.Object.FindObjectOfType(typeof(hitsoundState.ksType))
            end)
            if okFind and isAliveUnityObj(found) then
                ks=found;hitsoundState.ks=ks
            else
                ks=nil;hitsoundState.ks=nil
            end
        end
        if ks then
            local okKs,val=pcall(function()
                local active=unboxBool(hitsoundState.ksZjt:GetValue(ks))
                if active==false then return 0 end
                if active==true then
                    if hitsoundState.ksZea then
                        local zea=hitsoundState.ksZea:GetValue(ks)
                        if isAliveUnityObj(zea) then
                            local v=nil
                            if hitsoundState.cdmVsk then v=unboxNum(hitsoundState.cdmVsk:GetValue(zea)) end
                            if type(v)~='number' and zea.get_Volume then v=unboxNum(zea:get_Volume()) end
                            if type(v)=='number' then return math.max(0,math.min(1,v)) end
                        end
                    end
                    if hitsoundState.kspZvs then
                        local zvs=unboxNum(hitsoundState.kspZvs:GetValue(ks))
                        if type(zvs)=='number' then return math.max(0,math.min(1,zvs)) end
                    end
                    return 1
                end
                return nil
            end)
            if okKs and type(val)=='number' then return val end
        end
    end
    return nil
end
local function applyCdmVolume(inst,vol)
    if not isAliveUnityObj(inst) then return end
    local ok,yvm=pcall(function() return hitsoundState.srsYvm:GetValue(inst) end)
    if not (ok and yvm~=nil) then return end
    local okDirect=pcall(function()
        assert(type(yvm)=='userdata')
        if yvm.set_Volume then yvm:set_Volume(vol) else yvm.Volume=vol end
    end)
    if okDirect then return end
    pcall(function()
        local fval=CS.System.Convert and CS.System.Convert.ToSingle and CS.System.Convert.ToSingle(vol) or vol
        if hitsoundState.cdmSetVol then
            local args=CS.System.Array.CreateInstance(typeof(CS.System.Object),1)
            args[0]=fval
            hitsoundState.cdmSetVol:Invoke(yvm,args)
        end
        if hitsoundState.cdmVsk then
            hitsoundState.cdmVsk:SetValue(yvm,fval)
        end
    end)
end
local function muteInactiveSoundModules(activeSet)
    local SRS=hitsoundState.srsType
    if not (SRS and CS and CS.UnityEngine and CS.UnityEngine.Object and CS.UnityEngine.Object.FindObjectsOfType) then return end
    local okAll,all=pcall(function() return CS.UnityEngine.Object.FindObjectsOfType(typeof(SRS),true) end)
    if not (okAll and all and all.Length) then return end
    local srmEhr=hitsoundState.srmEhr
    for i=0,all.Length-1 do
        local inst=all[i]
        if isAliveUnityObj(inst) then
            local isActive=activeSet[inst]==true
            if not isActive and inst.GetInstanceID then
                local okId,iid=pcall(inst.GetInstanceID,inst)
                if okId and iid and activeSet[iid] then isActive=true end
            end
            if not isActive then
                applyCdmVolume(inst,0)
                if srmEhr then
                    local okPool,p=pcall(srmEhr.GetValue,srmEhr,inst)
                    if okPool and p and p.Count then
                        for ci=0,p.Count-1 do applyCdmVolume(p[ci],0) end
                    end
                end
            end
        end
    end
end
local function syncTargetPool(target,srmEhr)
    local pool=target.pool
    if pool==nil and srmEhr then
        local okPool,p=pcall(srmEhr.GetValue,srmEhr,target.mod)
        if okPool and p and p.Count~=nil then
            pool=p;target.pool=p
        end
    end
    if pool then
        local okC,c=pcall(function() return pool.Count end)
        if okC and type(c)=='number' then return pool,c end
        target.pool=nil
    end
    return nil,0
end
function syncHitsoundVolume(force,muteInactive)
    local rows=DATA.hitsounds
    if not (rows and #rows>0) then return end
    if not (CS and CS.UnityEngine and CS.UnityEngine.Object and CS.Malody) then return end
    if not ensureHitsoundReflection() then return end
    local srmEhr=hitsoundState.srmEhr
    if not hitsoundState.targets then
        local list={};local activeSet={}
        for _,row in ipairs(rows) do
            local mod=findNativeModule(row.handle)
            if mod then
                local item={mod=mod,base=(row.volume or 100)/100,cloneCount=-1,pool=nil}
                syncTargetPool(item,srmEhr)
                list[#list+1]=item
                activeSet[mod]=true
                if mod.GetInstanceID then
                    local okId,mid=pcall(mod.GetInstanceID,mod)
                    if okId and mid then activeSet[mid]=true end
                end
            end
        end
        hitsoundState.targets=list
        hitsoundState.activeSet=activeSet
        if #list>0 and not hitsoundState.cfgTried then
            setupHitsoundConfigReader(list[1].mod.transform)
        end
        muteInactiveSoundModules(activeSet)
    elseif force and muteInactive~=false and hitsoundState.activeSet then
        muteInactiveSoundModules(hitsoundState.activeSet)
    end
    if not hitsoundState.targets or #hitsoundState.targets==0 then return end
    if not force and hitsoundState.lastScale~=nil then
        hitsoundState.checkTick=(hitsoundState.checkTick or 0)-1
        if hitsoundState.checkTick>0 then
            if srmEhr then
                for _,target in ipairs(hitsoundState.targets) do
                    local pool,count=syncTargetPool(target,srmEhr)
                    if pool and count~=target.cloneCount then
                        local vol=hitsoundState.lastScale*target.base
                        applyCdmVolume(target.mod,vol)
                        for i=0,count-1 do applyCdmVolume(pool[i],vol) end
                        target.cloneCount=count
                    end
                end
            end
            return
        end
    end
    hitsoundState.checkTick=(CS.UnityEngine.Time~=nil) and 60 or 10
    local scale=readHitsoundScale()
    if type(scale)~='number' then return end
    local scaleChanged=hitsoundState.lastScale==nil or math.abs(scale-hitsoundState.lastScale)>1e-4
    for _,target in ipairs(hitsoundState.targets) do
        local vol=scale*target.base
        local pool,count=syncTargetPool(target,srmEhr)
        if scaleChanged or count~=target.cloneCount then
            applyCdmVolume(target.mod,vol)
            if pool then
                for i=0,count-1 do applyCdmVolume(pool[i],vol) end
            end
            target.cloneCount=count
        end
    end
    hitsoundState.lastScale=scale
end
end
local hitsoundWasPlaying
local hitsoundNextPollTime,hitsoundPollPeriod,hitsoundFallbackPeriod
local function updateAppearance()
    local U=CS and CS.UnityEngine
    local T=U and U.Time
    local fc=T and T.frameCount
    NATIVE_LAST_FRAME_COUNT=fc
    syncIdleDefaultCover(false,fc)
    local hasHitsounds=DATA.hitsounds and #DATA.hitsounds>0
    local playingNow,playingRead=nil,false
    if hasHitsounds then
        playingNow=liveChartPlaying();playingRead=true
        local resumed=(playingNow==true and hitsoundWasPlaying==false)
        if playingNow~=nil then hitsoundWasPlaying=playingNow end
        if resumed then
            syncHitsoundVolume(true,true)
            local nowT=T and (T.realtimeSinceStartupAsDouble or T.unscaledTime) or 0
            hitsoundNextPollTime=nowT+1.0
        elseif fc==nil then
            syncHitsoundVolume(false,false)
        elseif hitsoundPollPeriod~=fc//16 then
            hitsoundPollPeriod=fc//16
            local now=T and (T.realtimeSinceStartupAsDouble or T.unscaledTime)
            if now then
                if not hitsoundNextPollTime or now>=hitsoundNextPollTime then
                    hitsoundNextPollTime=now+1.0
                    syncHitsoundVolume(true,false)
                end
            elseif hitsoundFallbackPeriod~=fc//120 then
                hitsoundFallbackPeriod=fc//120
                syncHitsoundVolume(true,false)
            end
        end
    end
    if DATA.admission_policy then
        if beginNativeFrame then beginNativeFrame(fc) end
        if updateNativeSourcePool then updateNativeSourcePool(fc) end
        if NativeSourceBars then NativeSourceBars.Update(nativeSourceVisualContext(),DATA.source_bar,DATA.suppress_native_bar) end
        updateNoteAdmission()
        if updateScale3SourceWindow then updateScale3SourceWindow() end
    elseif DATA.suppress_native_bar and NativeSourceBars then
        NativeSourceBars.Update(nil,nil,true)
    end
    if NativeUiMotion and not NativeUiMotion._all_done then
        if NativeUiMotion._actions_done then
            if NativeUiMotion.SyncSkews then NativeUiMotion.SyncSkews(fc) end
        else
            local pStarted=NativeUiMotion._prelude and NativeUiMotion._prelude.started==true
            local needSys=(not pStarted) or NativeUiMotion._has_any_sys==true
            local sysTime=needSys and Game.SystemTime and Game:SystemTime() or nil
            local loaded=pStarted and true or liveSceneLoaded()
            if not playingRead then playingNow=liveChartPlaying();playingRead=true end
            NativeUiMotion.Update(Game:Time(),sysTime,playingNow,loaded)
        end
    end
    if NativeUiFrames and #NativeUiFrames.items>0 then NativeUiFrames.Update(fc) end
    if NativeUiEvents and not NativeUiEvents._idle then
        NativeUiEvents.Update(fc,nil,NATIVE_SOURCE_POOL and NATIVE_SOURCE_POOL.judge_time or nil)
    end
    if NativeUiJudge and #NativeUiJudge.items>0 then NativeUiJudge.Update() end
    if NativeUiNumber and #NativeUiNumber.items>0 then NativeUiNumber.Update(fc) end
    if NativeUiText and #NativeUiText.items>0 then NativeUiText._fc=fc;NativeUiText.Update() end
    if NativeUiMeter and #NativeUiMeter.items>0 then NativeUiMeter.Update(fc) end
    if NativeUiStrip and #NativeUiStrip.items>0 then NativeUiStrip.Update(fc) end
    if NativeUiProjection and #NativeUiProjection.items>0 then NativeUiProjection.Update(fc) end
    if NativeSourcePlaneUI and NativeSourcePlaneUI.items and #NativeSourcePlaneUI.items>0 then NativeSourcePlaneUI.Update(nativeSourceVisualContext()) end
end
if DATA.native_frame_driver then
    function OnVarChange() updateAppearance() end
elseif DATA.admission_policy or DATA.scale3_recipes or #(DATA.entries or {})>0 or hasConfiguredHitsounds() then
    -- Hold-policy-only adapters are event driven through OnHit/OnInput. Do
    -- not expose an otherwise empty per-frame callback for those skins; the
    -- original Key runtime remains the sole owner of note movement.
    function Update() updateAppearance() end
end
function Init()
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    active={}
    inputActive={}
    resetIdleCoverState()
    resetHitsoundState()
    hitsoundWasPlaying=nil;hitsoundNextPollTime=nil
    hitsoundPollPeriod=nil;hitsoundFallbackPeriod=nil
    nativeChartPlayer=nil;nativeIsPlayingGetter=nil
    nativeScriptRuntime=nil;nativePhaseGetter=nil;nativeSceneLoadedOnce=false
    nativePrepareRuntimeData(DATA)
    if NativeSourceBars then NativeSourceBars.Reset() end
    if NativeUiMotion then if NativeUiMotion.Clear then NativeUiMotion.Clear() else NativeUiMotion.items={};NativeUiMotion._all_done=false end end
    if NativeUiFrames then NativeUiFrames.items={};NativeUiFrames.last_frame=nil;NativeUiFrames._last_rt=nil;NativeUiFrames._last_fc=nil end
    if NativeUiEvents then NativeUiEvents.items={};NativeUiEvents._dynamic_items=nil;NativeUiEvents._hit_items=nil;NativeUiEvents.by_lane={};NativeUiEvents.pressed={};NativeUiEvents.last_frame=nil;NativeUiEvents._idle=false end
    if NativeUiNumber then
        NativeUiNumber.items={};NativeUiNumber.by_handle={};NativeUiNumber._dirty=10
        NativeUiNumber._period=nil;NativeUiNumber._animating=false
    end
    if NativeUiJudge then NativeUiJudge.items={} end
    if NativeUiText then NativeUiText.items={};NativeUiText._all_settled=false end
    if NativeUiMeter then NativeUiMeter.items={};NativeUiMeter._dirty=true end
    if NativeUiStrip then NativeUiStrip.items={} end
    if NativeUiProjection then NativeUiProjection.items={} end
    if NativeSourcePlaneUI then NativeSourcePlaneUI.Clear() end
    syncIdleDefaultCover(true)
    syncHitsoundVolume(true)
    if initHoldVisual then initHoldVisual(DATA) end
    if initNoteAdmission then initNoteAdmission(DATA) end
    if initNativeSourcePool then initNativeSourcePool(DATA) end
    if initNativeFrameDriver then initNativeFrameDriver(DATA) end
    if preloadNativeSourcePool then pcall(preloadNativeSourcePool) end
    local liveXa=DATA.source_visual_pool and DATA.source_visual_pool.x_affine
    for _,config in ipairs(DATA.configs or {}) do
        if findNativeModule(config.marker) then
            Game:SetFieldMeta('Scale',(liveXa and liveXa.live_scale) or config.scale)
            Game:SetFieldMeta('Judge',(liveXa and liveXa.live_judge) or config.judge)
            Game:SetFieldMeta('Angle',config.angle)
        end
    end
    local aspect=liveScreenAspect()
    local sortingPending={}
    local dynCanvasPending={}
    for _,entry in ipairs(DATA.entries) do
        local module=findNativeModule(entry.handle)
        if module then
            local row={entry=entry,module=module}
            active[#active+1]=row
            if entry.input_lane then inputActive[#inputActive+1]=row end
            if entry.source_size and aspect then
                local ss=entry.source_size
                local w=ss.w_pct*aspect+ss.w_px
                module.Width=w
                if ss.auto_h then module.Height=w*ss.aspect end
            end
            if entry.source_projection then
                local p=entry.source_projection
                NativeUiProjection.Bind(module,p.projection,p.source_position,p.source_anchor,p)
            end
            if entry.source_texture then NativeUiSampling.Bind(module,entry) end
            if entry.source_frames then NativeUiFrames.Bind(module,entry) end
            if entry.source_events then NativeUiEvents.Bind(module,entry) end
            if entry.source_frame_interval then NativeUiFrameRate.Bind(module,entry) end
            if entry.source_number then NativeUiNumber.Bind(module,entry) end
            if entry.source_judge_counter_number then
                NativeUiNumber.Bind(module,{handle=entry.handle,managed_by_judge=true,
                    source_number=entry.source_judge_counter_number})
            end
            if entry.source_judge_counter then NativeUiJudge.Bind(module,entry) end
            if entry.source_text then NativeUiText.Bind(module,entry) end
            if entry.source_meter then NativeUiMeter.Bind(module,entry) end
            if entry.source_strip then NativeUiStrip.Bind(module,entry) end
            if entry.source_blend and NativeUiBlend then NativeUiBlend.Bind(module,entry) end
            if entry.color then module:SetColor(entry.color[1],entry.color[2],entry.color[3]) end
            if entry.source_motion then NativeUiMotion.Bind(module,entry) else
            local function motionPoint(vals,pcts,pxs)
                if not pcts or not aspect then return vals end
                local out={}
                for i=1,#vals do out[i]=(pcts[i] and pcts[i]~=0) and (pxs[i]+pcts[i]*aspect) or vals[i] end
                return out
            end
            for _,motion in ipairs(entry.motions or {}) do
                local mfrom=motionPoint(motion.from,motion.from_pct,motion.from_px)
                local mto=motionPoint(motion.to,motion.to_pct,motion.to_px)
                if motion.instant then
                    local value=mto
                    if motion.method=='DoMove' then module.X=value[1];module.Y=value[2]
                    elseif motion.method=='DoResize' then module.Width=value[1];module.Height=value[2]
                    elseif motion.method=='DoScale' then module.ScaleX=value[1];module.ScaleY=value[2]
                    elseif motion.method=='DoMoveX' then module.X=value[1]
                    elseif motion.method=='DoMoveY' then module.Y=value[1]
                    elseif motion.method=='DoWidth' then module.Width=value[1]
                    elseif motion.method=='DoHeight' then module.Height=value[1]
                    elseif motion.method=='DoScaleX' then module.ScaleX=value[1]
                    elseif motion.method=='DoScaleY' then module.ScaleY=value[1]
                    elseif motion.method=='DoAlpha' then module.Alpha=math.floor(value[1])
                    elseif motion.method=='DoRotate' then module.Rotate=value[1] end
                else
                local first={start=motion.start,finish=motion.finish,from=mfrom[1],to=mto[1],
                    repeats=motion.repeats,repeatType=motion.repeatType,delay=motion.delay,
                    custom=motion.custom}
                local second={from=mfrom[2],to=mto[2]}
                if motion.method=='DoMove' then module:DoMove(first,second)
                elseif motion.method=='DoResize' then module:DoResize(first,second)
                elseif motion.method=='DoScale' then module:DoScale(first,second)
                elseif motion.method=='DoMoveX' then module:DoMoveX(first)
                elseif motion.method=='DoMoveY' then module:DoMoveY(first)
                elseif motion.method=='DoWidth' then module:DoWidth(first)
                elseif motion.method=='DoHeight' then module:DoHeight(first)
                elseif motion.method=='DoScaleX' then module:DoScaleX(first)
                elseif motion.method=='DoScaleY' then module:DoScaleY(first)
                elseif motion.method=='DoAlpha' then module:DoAlpha(first)
                elseif motion.method=='DoRotate' then module:DoRotate(first) end
                end
            end
            end
            if entry.source_sorting then
                sortingPending[#sortingPending+1]={module=module,sorting=entry.source_sorting,seq=#sortingPending+1}
            elseif not entry.source_plane_ui then
                if entry.source_events and not entry.source_events.static_effect then
                    local go=(module.transform and module.transform.gameObject)
                        or (entry.frame_state and entry.frame_state.image and entry.frame_state.image.gameObject)
                    if go then dynCanvasPending[#dynCanvasPending+1]={module=module,canvas_go=go} end
                elseif (entry.source_number or entry.source_judge_counter_number) and entry.number_state then
                    local go=entry.number_state.number and entry.number_state.number.gameObject
                    if go then dynCanvasPending[#dynCanvasPending+1]={module=module,canvas_go=go} end
                end
            end
            if entry.source_plane_ui and NativeSourcePlaneUI then NativeSourcePlaneUI.Bind(module,entry) end
        end
    end
    local function outerUiTransform(tr)
        local cur=tr
        while cur and cur.parent do
            local pn=cur.parent.name
            if pn=='legacy-ui-projection' or pn=='legacy-ui-projection-basis'
                    or pn=='source_skew_origin' or pn=='source_skew_scale'
                    or pn=='source_skew_basis' or pn=='source_skew_content' then
                cur=cur.parent
            else
                break
            end
        end
        return cur
    end
    if #sortingPending>0 then
        if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
        local U=CS.UnityEngine
        local function attachPerObjectCanvas(item)
            local go=item.module.transform and item.module.transform.gameObject or item.module.gameObject
            if go then
                local canvas=go:GetComponent(typeof(U.Canvas)) or go:AddComponent(typeof(U.Canvas))
                canvas.overrideSorting=true
                canvas.sortingLayerName=item.sorting.layer
                canvas.sortingOrder=item.sorting.order
            end
        end
        local canGroup=U and U.GameObject and U.RectTransform and U.Canvas and typeof and typeof(U.Canvas)~=nil and U.Vector2 and U.Vector3 and U.Quaternion
        if not canGroup or #sortingPending==1 then
            for _,item in ipairs(sortingPending) do attachPerObjectCanvas(item) end
        else
            local groups={};local groupOrder={}
            for _,item in ipairs(sortingPending) do
                local tr=item.module.transform
                local top=tr and outerUiTransform(tr)
                local parent=top and top.parent
                local pRect=parent and parent.pivot~=nil and parent.SetParent~=nil
                if top and parent and pRect then
                    local byLayer=groups[parent]
                    if not byLayer then byLayer={};groups[parent]=byLayer end
                    local bucket=byLayer[item.sorting.layer]
                    if not bucket then
                        bucket={parent=parent,layer=item.sorting.layer,items={}}
                        byLayer[item.sorting.layer]=bucket
                        groupOrder[#groupOrder+1]=bucket
                    end
                    bucket.items[#bucket.items+1]={item=item,top=top}
                else
                    attachPerObjectCanvas(item)
                end
            end
            for _,bucket in ipairs(groupOrder) do
                local list=bucket.items
                if #list==1 then
                    attachPerObjectCanvas(list[1].item)
                else
                    table.sort(list,function(a,b)
                        local oa,ob=a.item.sorting.order,b.item.sorting.order
                        if oa~=ob then return oa<ob end
                        return a.item.seq<b.item.seq
                    end)
                    local okGroup=pcall(function()
                        local parent=bucket.parent
                        local host=U.GameObject('legacy-source-sorting-'..tostring(bucket.layer),typeof(U.RectTransform))
                        host.layer=parent.gameObject.layer
                        local rt=host.transform
                        rt:SetParent(parent,false)
                        rt.anchorMin=U.Vector2(0,0);rt.anchorMax=U.Vector2(1,1)
                        rt.pivot=parent.pivot
                        rt.offsetMin=U.Vector2(0,0);rt.offsetMax=U.Vector2(0,0)
                        rt.localRotation=U.Quaternion.identity
                        rt.localScale=U.Vector3(1,1,1)
                        local canvas=host:AddComponent(typeof(U.Canvas))
                        canvas.overrideSorting=true
                        canvas.sortingLayerName=bucket.layer
                        canvas.sortingOrder=list[1].item.sorting.order
                        for idx,entryRow in ipairs(list) do
                            entryRow.top:SetParent(rt,false)
                            if entryRow.top.SetSiblingIndex then entryRow.top:SetSiblingIndex(idx-1) end
                        end
                    end)
                    if not okGroup then
                        for _,entryRow in ipairs(list) do attachPerObjectCanvas(entryRow.item) end
                    end
                end
            end
        end
    end
    -- Merge visually contiguous dynamic UI siblings (e.g. key-1..4, press-1..4,
    -- judge-1..4, hit-fast/slow, score-combo/acc/score) into shared nested
    -- Canvases. Keeps them isolated from static NativeUiText glyphs while
    -- eliminating redundant per-item Canvas draw-call breaks and preserving
    -- exact z-order.
    if #dynCanvasPending>=2 then
        pcall(function()
            local U=CS and CS.UnityEngine
            if not (U and U.GameObject and U.RectTransform and U.Canvas and U.Object and U.Object.Destroy
                    and typeof and typeof(U.Canvas)~=nil and U.Vector2 and U.Vector3 and U.Quaternion) then
                return
            end
            local canvasType=typeof(U.Canvas)
            local byParent={};local parentOrder={}
            for _,item in ipairs(dynCanvasPending) do
                local tr=item.module.transform
                local top=tr and outerUiTransform(tr)
                local parent=top and top.parent
                local cgo=item.canvas_go
                local innerCanvas=cgo and cgo.GetComponent and cgo:GetComponent(canvasType)
                if top and parent and parent.pivot~=nil and parent.SetParent~=nil
                        and top.GetSiblingIndex and innerCanvas and innerCanvas.overrideSorting==false then
                    local bucket=byParent[parent]
                    if not bucket then
                        bucket={parent=parent,items={}}
                        byParent[parent]=bucket
                        parentOrder[#parentOrder+1]=bucket
                    end
                    bucket.items[#bucket.items+1]={top=top,canvas=innerCanvas,sib=top:GetSiblingIndex()}
                end
            end
            local function visuallyContiguous(parent,prevSib,curSib)
                if curSib==prevSib+1 then return true end
                if not (parent.GetChild and curSib>prevSib+1) then return false end
                for si=prevSib+1,curSib-1 do
                    local ch=parent:GetChild(si)
                    if ch and ch.gameObject and ch.gameObject.activeSelf~=false then
                        return false
                    end
                end
                return true
            end
            for _,bucket in ipairs(parentOrder) do
                local list=bucket.items
                if #list>=2 then
                    table.sort(list,function(a,b) return a.sib<b.sib end)
                    local runs={};local run={list[1]}
                    for i=2,#list do
                        if visuallyContiguous(bucket.parent,list[i-1].sib,list[i].sib) then
                            run[#run+1]=list[i]
                        else
                            if #run>=2 then runs[#runs+1]=run end
                            run={list[i]}
                        end
                    end
                    if #run>=2 then runs[#runs+1]=run end
                    for _,grp in ipairs(runs) do
                        local parent=bucket.parent
                        local firstSib=grp[1].top:GetSiblingIndex()
                        local host=U.GameObject('legacy-dynamic-canvas',typeof(U.RectTransform))
                        host.layer=parent.gameObject.layer
                        local rt=host.transform
                        rt:SetParent(parent,false)
                        if rt.SetSiblingIndex then rt:SetSiblingIndex(firstSib) end
                        rt.anchorMin=U.Vector2(0,0);rt.anchorMax=U.Vector2(1,1)
                        rt.pivot=parent.pivot
                        rt.offsetMin=U.Vector2(0,0);rt.offsetMax=U.Vector2(0,0)
                        rt.localRotation=U.Quaternion.identity
                        rt.localScale=U.Vector3(1,1,1)
                        local canvas=host:AddComponent(canvasType)
                        canvas.overrideSorting=false
                        for idx,entryRow in ipairs(grp) do
                            entryRow.top:SetParent(rt,false)
                            if entryRow.top.SetSiblingIndex then entryRow.top:SetSiblingIndex(idx-1) end
                            U.Object.Destroy(entryRow.canvas)
                        end
                    end
                end
            end
        end)
    end
end
function OnInput()
    if NATIVE_FRAME_DRIVER then NATIVE_FRAME_DRIVER.inputs=NATIVE_FRAME_DRIVER.inputs+1 end
    local input=Game:InputEvent()
    local lane,kind=input:HitX(),input:Type()
    local time=(NativeUiEvents or nativeSourcePoolInput) and input:Time() or nil
    if NativeUiEvents then NativeUiEvents.Input(lane,kind,time) end
    if nativeSourcePoolInput then nativeSourcePoolInput(lane,kind,time) end
    if holdVisualInput then holdVisualInput(lane,kind) end
    if kind==1 or kind==3 then
        local pressed=kind==1
        for i=1,#inputActive do
            local item=inputActive[i]
            local entry=item.entry
            if entry.input_lane==lane then
                item.module.Alpha=(pressed==entry.pressed) and entry.alpha or 0
                if pressed and entry.pressed and entry.frames then item.module:Play() end
            end
        end
    end
end
