-- Source FIFO owns only scene-created ORIGINAL PlayNoteKeySkin visuals.
-- The original NoteLayer, carriers, NoteObject links, inputs and judge stay
-- owned by the game. No Free object, replacement judge or vertex draw loop.
local sourcePool
local function nativeSourceVisualContext() return sourcePool end
local function nativeSourcePart3Factory(factory)
    return factory=='part3' or factory=='scale3part3' or factory=='tile3'
end
local function nativeSourceRetainedFactory(factory)
    -- All non-default 4.3.7 hold factories retain the head distance after
    -- input.  Their geometry differs, but their move/lifetime callback owns
    -- the same source timing and hit-state contract.
    return factory=='part3' or factory=='scale3part3' or factory=='tile3'
end
local function sourceCarrierId(carrier)
    if carrier==nil then return nil end
    if type(carrier)=='table' then
        local fn=carrier.GetInstanceID
        if type(fn)=='function' then
            local ok,id=pcall(fn,carrier)
            if ok and id~=nil then return id end
        end
        return carrier
    end
    return carrier
end
local ghostCompTypes,ghostCompTypesResolved
local function resolveGhostCompTypes()
    if ghostCompTypesResolved then return ghostCompTypes end
    ghostCompTypesResolved=true
    local list={}
    pcall(function()
        if xlua and xlua.load_assembly then
            pcall(xlua.load_assembly,'Assembly-CSharp')
            pcall(xlua.load_assembly,'Framework')
        end
        local M=CS and CS.Malody
        local PK=M and M.Scene and M.Scene.Play and M.Scene.Play.PlayKeyTrackScaledObject
        if PK and typeof and typeof(PK)~=nil then list[#list+1]=typeof(PK) end
        local OS=M and M.UI and M.UI.UIOffsetScale
        if OS and typeof and typeof(OS)~=nil then list[#list+1]=typeof(OS) end
        local SR=M and M.UI and M.UI.UISpriteRect
        if SR and typeof and typeof(SR)~=nil then list[#list+1]=typeof(SR) end
    end)
    ghostCompTypes=#list>0 and list or false
    return ghostCompTypes
end
local function disableGhostNoteComponents(row)
    if not row or row._ghost_disabled then return end
    local types=resolveGhostCompTypes()
    if not types then row._ghost_disabled=true;return end
    local obj=row.object
    if not obj then return end
    local saved=row._ghost_comps
    if not saved then
        saved={}
        local seen={}
        local function addComp(c)
            if c and not seen[c] and not (c.Equals and c:Equals(nil)) then
                seen[c]=true
                saved[#saved+1]={comp=c,enabled=c.enabled}
            end
        end
        local function visit(tr)
            if not tr then return end
            local g=tr.gameObject
            if g and g.GetComponent then
                for i=1,#types do
                    local ok,c=pcall(g.GetComponent,g,types[i])
                    if ok and c then addComp(c) end
                end
            end
            local cc=tr.childCount
            if cc and tr.GetChild then
                for i=0,cc-1 do visit(tr:GetChild(i)) end
            end
        end
        if obj.transform and obj.transform.GetChild then
            visit(obj.transform)
        else
            local note=row.note
            local targets={obj,note and note.body and note.body.gameObject,note and note.head and note.head.gameObject,
                note and note.tail and note.tail.gameObject,note and note.overlap and note.overlap.gameObject,
                note and note.rearOverlap and note.rearOverlap.gameObject}
            for _,g in ipairs(targets) do
                if g and g.GetComponent then
                    for i=1,#types do
                        local ok,c=pcall(g.GetComponent,g,types[i])
                        if ok and c then addComp(c) end
                    end
                end
            end
        end
        row._ghost_comps=saved
    end
    for i=1,#saved do
        local c=saved[i].comp
        if c and not (c.Equals and c:Equals(nil)) and c.enabled~=false then
            c.enabled=false
        end
    end
    row._ghost_disabled=true
end
local function restoreGhostNoteComponents(row)
    local saved=row and row._ghost_comps
    if not saved then return end
    for i=1,#saved do
        local entry=saved[i]
        local c=entry.comp
        if c and not (c.Equals and c:Equals(nil)) then
            c.enabled=entry.enabled
        end
    end
    row._ghost_disabled=false
end
local function recipeConstantSize(recipe)
    local ls,le=recipe.legacy_size_start,recipe.legacy_size_end
    if not ls then return true end
    if not le then return false end
    return ls[1]==le[1] and ls[2]==le[2]
end
local function initNativeSourcePool(data)
    local U=CS.UnityEngine
    if sourcePool then
        for _,row in pairs(sourcePool.slots) do
            restoreGhostNoteComponents(row)
            if row.part3Mesh then NativeSourcePart3Mesh.Dispose(row) end
        end
        if NativeSourcePart3Mesh then
            if NativeSourcePart3Mesh.ClearHwPlane then NativeSourcePart3Mesh.ClearHwPlane() end
            if NativeSourcePart3Mesh.ClearMaterialCache then NativeSourcePart3Mesh.ClearMaterialCache() end
        end
        for _,row in pairs(sourcePool.masked) do
            if not row.renderer:Equals(nil) then row.renderer.enabled=row.enabled end
        end
        if sourcePool.saved_layer_window then
            local sw=sourcePool.saved_layer_window
            if sw.layer and not (sw.layer.Equals and sw.layer:Equals(nil)) then
                pcall(function()
                    sw.layer.judgeWindowUp=sw.judgeUp
                    sw.layer.judgeWindowDown=sw.judgeDown
                    sw.layer.displayWindowUpY=sw.dispUp
                    sw.layer.displayWindowDownY=sw.dispDown
                end)
            end
        end
        if sourcePool.root and not sourcePool.root:Equals(nil) then U.Object.Destroy(sourcePool.root) end
    end
    if NativeSourceInput and NativeSourceInput.Reset then NativeSourceInput.Reset() end
    sourcePool=nil;NATIVE_SOURCE_POOL=nil;NATIVE_SOURCE_MEMBERS=nil
    local config=data.source_visual_pool
    if not config then return end
    if config.motion and config.motion.speed_source then
        -- Keep the byte-attested DATA immutable. Flow changes affect the
        -- live source window, not another branch or the next retry's JSON.
        local original=config;config={}
        for name,value in pairs(original) do config[name]=value end
        config.motion={}
        for name,value in pairs(original.motion) do config.motion[name]=value end
    end
    assert(data.native_frame_driver and (config.scope=='controlled-source-fifo' or config.scope=='legacy-source-fifo-v1'),
        'Source visual pool requires the original post-layer callback and explicit source FIFO scope')
    assert(config.distance>0 and config.distance<math.huge and config.judge_ahead>=0,
        'Invalid source lifetime window')
    if config.motion then NativeSourceMotion.Check(config.motion,config.distance) end
    assert(math.type(config.base)=='integer' and math.type(config.capacity)=='integer' and
        config.capacity>0 and config.base>=-32768 and config.base+config.capacity*5-1<=32767,
        'Invalid source visual sorting capacity')
    for _,recipe in ipairs(assert(data.scale3_recipes)) do
        assert((recipe.factory=='scale3' and recipe.toggle>=0 and recipe.toggle<=3) or
            (nativeSourceRetainedFactory(recipe.factory) and recipe.toggle>=0 and recipe.toggle<=3),
            'Source-owned native factory/input policy is not mapped')
        assert(not nativeSourceRetainedFactory(recipe.factory) or config.motion and
            (config.motion.scope=='legacy-linear-part3-v1' or config.motion.scope=='legacy-mixed-v1'),
            'Retained 437 hold factories require their unbounded head and clipped tail motion')
    end
    sourcePool={config=config,masked={},slots={},pending={},events={},states={},heldByLane={},generation=0,byCarrier={},byOwner={}}
    NATIVE_SOURCE_POOL={frames=0,created=0,admitted=0,retired=0,reused=0,updates=0,
        visible=0,active=0,source_y=0,judge_time=0,display_time=0,links_preserved=0,
        original_native_links_changed=0,cpp_updates=0,group_moves=0,fast_motion=0,motion_speed=0,motion_distance=config.distance,
        release_candidates=0,full_motion_verified=false,full_acceptance=false}
    NATIVE_SOURCE_POOL.holds=sourcePool.states
    NATIVE_SOURCE_MEMBERS='[]'
end
local function sourceHoldMembership(pool,n,state,held)
    local lane=n.lane
    local bucket=pool.heldByLane[lane]
    if held then
        if not bucket then bucket={};pool.heldByLane[lane]=bucket end
        bucket[n.nid]=state
    elseif bucket then
        bucket[n.nid]=nil
        if next(bucket)==nil then pool.heldByLane[lane]=nil end
    end
end
local function maskOriginalRenderer(r)
    if not r.enabled then return end
    local id=r:GetInstanceID()
    if not sourcePool.masked[id] then
        sourcePool.masked[id]={renderer=r,enabled=true}
    end
    r.enabled=false
end
local function nativeSourceMaskOriginal(note)
    if not sourcePool or not sourcePool.input then return end
    maskOriginalRenderer(note.body)
    maskOriginalRenderer(note.tail)
    maskOriginalRenderer(note.head)
    maskOriginalRenderer(note.overlap)
    maskOriginalRenderer(note.rearOverlap)
end
local function nativeSourcePoolReady()
    return sourcePool and sourcePool.input~=nil
end
local function collapseSourceLayerWindow(pool)
    local sw=pool and pool.saved_layer_window
    if not sw then return end
    local layer=sw.layer
    if not layer or (layer.Equals and layer:Equals(nil)) then return end
    if layer.displayWindowUpY~=-1e9 or layer.judgeWindowUp~=-1e9 then
        layer.judgeWindowUp=-1e9
        layer.judgeWindowDown=1e9
        layer.displayWindowUpY=-1e9
        layer.displayWindowDownY=1e9
    end
end
local function nativeSourcePoolReassertLayerWindow()
    if sourcePool and sourcePool.saved_layer_window then
        pcall(collapseSourceLayerWindow,sourcePool)
    end
end
local function sourcePoolObjects(pool,layer)
    local U=CS.UnityEngine
    local template
    for i=0,layer.prefabObject.Length-1 do
        local candidate=layer.prefabObject[i]
        local note=candidate:GetComponent(typeof(CS.Malody.Scene.Play.Note.PlayNoteKeySkin))
        if note then assert(not template,'Ambiguous original KeySkin visual template');template=candidate end
    end
    assert(template,'Original KeySkin visual template missing')
    local root=U.GameObject('legacy-source-native-pool',typeof(U.RectTransform))
    root.layer=layer.gameObject.layer
    local rect=root.transform;rect:SetParent(layer.transform,false)
    rect.anchorMin=U.Vector2(0,0);rect.anchorMax=U.Vector2(1,1)
    rect.sizeDelta=U.Vector2(0,0)
    local fieldOffset=pool.config.field_offset_x or 0
    assert(type(fieldOffset)=='number' and fieldOffset==fieldOffset and math.abs(fieldOffset)<1e7,
        'Invalid source field offset')
    rect.anchoredPosition=U.Vector2(fieldOffset,0)
    rect.localScale=U.Vector3(1,1,1)
    pool.root=root;pool.rootTransform=rect;pool.template=template;pool.layer=layer
    if pool.config.motion and pool.config.motion.legacy_play_plane then
        local cameras=U.Object.FindObjectsOfType(typeof(U.Camera),false)
        local mask=1<<layer.gameObject.layer
        for i=0,cameras.Length-1 do
            local candidate=cameras[i]
            if candidate.enabled and candidate.gameObject.activeInHierarchy and candidate.cullingMask&mask~=0 then
                assert(not pool.noteCamera,'Ambiguous original note camera for projected legacy geometry')
                pool.noteCamera=candidate
            end
        end
        assert(pool.noteCamera,'Original note camera missing for projected legacy geometry')
    end
    pool.headMode=CS.System.Enum.Parse(typeof(CS.Malody.Scene.Play.Note.PlayNoteHoldRuntime.HeadType),'None')
    pool.laneSpriteCache={}
    pool.prewarm={}
    if pool.config.motion and pool.config.motion.legacy_play_plane and pool.scroll and pool.scroll.notes then
        local totalNotes=0
        for _ in pairs(pool.scroll.notes) do
            totalNotes=totalNotes+1
            if totalNotes>=36 then break end
        end
        if totalNotes>8 then
            local preCount=math.min(pool.config.capacity,math.max(16,math.min(totalNotes,36)))
            pcall(function()
                local keySkinType=typeof(CS.Malody.Scene.Play.Note.PlayNoteKeySkin)
                for i=1,preCount do
                    local obj=U.Object.Instantiate(template,rect,false)
                    obj:SetActive(false)
                    local note=obj:GetComponent(keySkinType)
                    if note then
                        pool.prewarm[#pool.prewarm+1]={object=obj,note=note,note_id=note:GetInstanceID()}
                    else
                        U.Object.Destroy(obj)
                    end
                end
            end)
        end
        if NativeSourcePart3Mesh then
            if NativeSourcePart3Mesh.Warmup then pcall(NativeSourcePart3Mesh.Warmup) end
            if NativeSourcePart3Mesh.EnsureHwPlane and pool.noteCamera then
                pcall(NativeSourcePart3Mesh.EnsureHwPlane,pool.noteCamera,pool.config.motion.legacy_play_plane,rect)
            end
        end
        -- Our hardware-plane source pool owns 100% of note visuals. Collapse
        -- NoteLayer's public visual graphic retention window so maV does not
        -- instantiate/update hidden PlayNoteKey visuals + UISpriteRects every
        -- frame. onAfterUpdate, ProcessedNoteKey carriers, JudgeLogicKey,
        -- Score, Replay and eligibility remain completely untouched.
        pcall(function()
            if type(layer.judgeWindowUp)=='number' and type(layer.displayWindowUpY)=='number' then
                pool.saved_layer_window={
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
local function sourcePoolPolicy(pool,note,carrier)
    if not pool.stateField then
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic, DeclaredOnly')
        local kind=note:GetType()
        while kind do
            local fields=kind:GetFields(flags)
            for i=0,fields.Length-1 do
                local f=fields[i]
                if f.FieldType.FullName=='Malody.Scene.Play.Note.PlayNoteHoldRuntime' then
                    assert(not pool.stateField,'Ambiguous owned native hold state');pool.stateField=f
                    local members=f.FieldType:GetFields(flags)
                    pool.ownerFields=pool.ownerFields or {}
                    for j=0,members.Length-1 do
                        local member=members[j]
                        if member.Name=='headType' then pool.modeField=member end
                        -- The hold runtime has had more than one carrier-like
                        -- field across maV builds.  Selecting the first field
                        -- by type can bind a stale/reference field and makes
                        -- a valid cloned LN fail with "carrier differs".
                        -- Keep every candidate and select the field whose
                        -- current value owns this exact native carrier.
                        if member.FieldType:Equals(carrier:GetType()) then
                            pool.ownerFields[#pool.ownerFields+1]=member
                        end
                    end
                end
            end
            kind=kind.BaseType
        end
        assert(pool.stateField and pool.modeField and pool.ownerFields and #pool.ownerFields>0,
            'Owned native hold policy fields missing')
    end
    -- InitObject can select the player's current policy. Set BOTH the owned
    -- state value and its public template policy AFTER native initialization,
    -- as the existing ordinary-admission adapter does. Never edit originals.
    local state=assert(pool.stateField:GetValue(note),'Owned native hold state missing')
    local ownerField,owner;local ownerSeen=false
    local function ownerMatches(value)
        if not value then return false end
        if value:Equals(carrier) then return true end
        -- PlayNoteKey.InitObject may copy the public carrier into a private
        -- ChartPlayer.blk wrapper.  The wrapper still points at the same
        -- native NoteObject; use that stable identity when direct wrapper
        -- identity differs across the C# boundary.
        local okOwner,ownerNote=pcall(function() return NativeSourceInput.Get(value,'get_NoteObject') end)
        local okCarrier,carrierNote=pcall(function() return NativeSourceInput.Get(carrier,'get_NoteObject') end)
        return okOwner and okCarrier and ownerNote and carrierNote and ownerNote:Equals(carrierNote)
    end
    for _,candidate in ipairs(pool.ownerFields) do
        local value=candidate:GetValue(state)
        if value then ownerSeen=true end
        if ownerMatches(value) then ownerField,owner=candidate,value;break end
    end
    local resetSucceeded=false
    if not ownerField then
        -- Our source FIFO reuses the native KeySkin object directly, outside
        -- ObjectLayer's normal return-to-pool path.  maV leaves the previous
        -- PlayNoteHoldRuntime owner in that case.  Invoke the runtime's own
        -- public Reset(noteCarrier) before touching headType, then re-read the
        -- state; this is the same lifecycle reset used by native pooling.
        local resetError
        local resetOk,firstError=pcall(function() state:Reset(carrier) end)
        resetError=firstError
        if not resetOk then resetOk,resetError=pcall(function()
            local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic')
            local methods=state:GetType():GetMethods(flags);local reset
            for i=0,methods.Length-1 do
                local method=methods[i]
                if method.Name=='Reset' and method:GetParameters().Length==1 then
                    assert(not reset,'Ambiguous native hold Reset');reset=method
                end
            end
            assert(reset,'Native hold Reset method missing')
            local args=CS.System.Array.CreateInstance(typeof(CS.System.Object),1);args[0]=carrier
            reset:Invoke(state,CS.System.Reflection.BindingFlags.Default,nil,args,nil)
        end) end
        if resetOk then
            resetSucceeded=true
            -- Reset mutates this boxed struct. Persist the complete result,
            -- including its transient hold fields, before reading it again.
            -- Re-reading first discards Reset and only rebinding the carrier
            -- below would leave the previous LN's runtime state behind.
            pool.stateField:SetValue(note,state,CS.System.Reflection.BindingFlags.Default,nil,nil)
            state=assert(pool.stateField:GetValue(note),'Owned native hold state missing after reset')
            ownerSeen=false;ownerField=nil;owner=nil
            for _,candidate in ipairs(pool.ownerFields) do
                local value=candidate:GetValue(state)
                if value then ownerSeen=true end
                if ownerMatches(value) then ownerField,owner=candidate,value;break end
            end
        end
    end
    if not ownerField then
        -- PlayNoteHoldRuntime is a value-type field in this build.  Reset on
        -- the boxed reflection value can return successfully without changing
        -- the value stored by PlayNoteKeySkin.  Rebind the candidate field on
        -- that value and write the complete state back below, matching the
        -- native pool's reinitialization semantics.
        if resetSucceeded then
            local candidate=pool.ownerFields[1]
            local rebound=pcall(function()
                candidate:SetValue(state,carrier,CS.System.Reflection.BindingFlags.Default,nil,nil)
            end)
            if rebound then
                ownerField,owner=candidate,carrier;ownerSeen=true
            end
        end
    end
    assert(ownerSeen,'Owned native hold state owner missing')
    if not ownerField then
        -- Include the live field identities in the failure.  A maV build may
        -- keep the hold runtime's owner as an internal carrier wrapper rather
        -- than the public ChartPlayer carrier; the wrapper must be identified
        -- before we can apply the 437 head policy safely.
        local rows={}
        local function describe(value)
            if not value then return 'nil' end
            local okStart,start=pcall(function() return NativeSourceInput.Get(value,'get_StartOffset') end)
            local okEnd,ending=pcall(function() return NativeSourceInput.Get(value,'get_EndOffset') end)
            local okNote,noteObject=pcall(function() return NativeSourceInput.Get(value,'get_NoteObject') end)
            local noteId='nil'
            if okNote and noteObject then
                local ok,id=pcall(function() return noteObject:GetInstanceID() end)
                noteId=ok and tostring(id) or tostring(noteObject)
            end
            return (okStart and tostring(start) or '?')..','..(okEnd and tostring(ending) or '?')..',note='..noteId
        end
        for _,candidate in ipairs(pool.ownerFields) do
            local value=candidate:GetValue(state)
            local valueType='nil'
            if value then
                local ok,kind=pcall(function() return value:GetType() end)
                valueType=ok and kind.FullName or 'unknown'
            end
            local valueId='nil'
            if value then
                local ok,id=pcall(function() return value:GetInstanceID() end)
                valueId=ok and tostring(id) or tostring(value)
            end
            rows[#rows+1]=candidate.Name..':'..valueType..':'..valueId..':'..describe(value)..':carrier='..describe(carrier)
        end
        error('Owned native hold state carrier differs; reset='..tostring(resetError)..'; fields='..table.concat(rows,'|'))
    end
    assert(ownerField and owner,'Owned native hold state carrier differs')
    local flags=CS.System.Reflection.BindingFlags.Default
    pool.modeField:SetValue(state,pool.headMode,flags,nil,nil)
    pool.stateField:SetValue(note,state,flags,nil,nil)
    note.holdHeadType=pool.headMode
end
local function nativePart3MeshAvailable(row)
    return NativeSourcePart3Mesh and row.note.body and row.note.body.sharedMaterial and row.note.body.sprite
end
local function applySourceNoteVisual(row,recipe)
    -- 437 applies note tint/opacity to the Sprite submissions themselves.
    -- The native carrier is retained for judgement, while source-owned meshes
    -- consume this colour through their vertex colours.  Set every cloned
    -- renderer so both the mesh path and the retained Scale3 path receive the
    -- same value on pool reuse.
    local hex=recipe.note_color or '#FFFFFF'
    local op=recipe.note_opacity or 100
    local color=recipe._cached_color
    if not color or recipe._cached_hex~=hex or recipe._cached_op~=op then
        assert(type(hex)=='string' and #hex==7 and hex:match('^#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$'),
            'Native source note colour is not a six-digit RGB value')
        local r=tonumber(hex:sub(2,3),16)/255
        local g=tonumber(hex:sub(4,5),16)/255
        local b=tonumber(hex:sub(6,7),16)/255
        local a=math.max(0,math.min(100,op))/100
        if CS.UnityEngine.Color then color=CS.UnityEngine.Color(r,g,b,a)
        else color={r=r,g=g,b=b,a=a} -- pure-Lua regression shim
        end
        recipe._cached_color=color;recipe._cached_hex=hex;recipe._cached_op=op
    end
    local note=row.note
    note.body.color=color;note.tail.color=color;note.head.color=color
    note.overlap.color=color;note.rearOverlap.color=color
end

-- Part3 attaches three independent 437 submissions as body, head, tail.
-- Whole Scale3 is a different factory: keep its existing native sliced-field
-- order rather than treating that single old node as three Part3 children.
-- UpdateObject and mesh movement can both overwrite renderer order, so run
-- this AFTER movement, including chord head rebinding and slot reuse.
local SORT_MESH_PARTS={'body','head','tail'}
local function applySourceSorting(row,force)
    local base=assert(row.sortingBase,'Source visual slot has no legacy sorting rank')
    if not force and row.sortedBase==base and (not row.part3Mesh or row.meshSortedBase==base) then
        return
    end
    local body,head,tail,overlap,rear=row.note.body,row.note.head,row.note.tail,
        row.note.overlap,row.note.rearOverlap
    if not force and row.sortedBase==base and body.sortingOrder==base and body.sortingLayerName=='Notes' then
        if not row.part3Mesh then return end
        local meshBody=row.part3Mesh.body
        if meshBody and meshBody.renderer and meshBody.renderer.sortingOrder==base and
                meshBody.renderer.sortingLayerID==body.sortingLayerID then
            row.meshSortedBase=base
            return
        end
    end
    body.sortingLayerName='Notes';head.sortingLayerName='Notes';tail.sortingLayerName='Notes'
    overlap.sortingLayerName='Notes';rear.sortingLayerName='Notes'
    body.sortingOrder=base
    if row.part3Mesh then
        overlap.sortingOrder=base+1
        rear.sortingOrder=base+2
        head.sortingOrder=base+3
        tail.sortingOrder=base+4
        -- Meshes can be created before the cloned source fields have their
        -- final sorting domain. Restore the actual layer ID as well as order.
        local layerId=body.sortingLayerID
        for index=1,3 do
            local part=row.part3Mesh[SORT_MESH_PARTS[index]]
            if part and part.renderer then
                part.renderer.sortingLayerID=layerId
                part.renderer.sortingOrder=base+index-1
                part.slid=layerId;part.sord=base+index-1
            end
        end
        if row.part3Mesh.renderer then
            row.part3Mesh.renderer.sortingLayerID=layerId
            row.part3Mesh.renderer.sortingOrder=base
        end
        row.meshSortedBase=base
    else
        tail.sortingOrder=base+1
        head.sortingOrder=base+2
        overlap.sortingOrder=base+3
        rear.sortingOrder=base+4
    end
    row.sortedBase=base
end
local function sourcePart3Visibility(row,visible)
    if row.object then row.object:SetActive(visible) end
    local state=row.part3Mesh
    if state then
        local b,h,t=state.body,state.head,state.tail
        if b and b.object then local act=visible and b.draw_visible~=false;if b.last_active~=act then b.object:SetActive(act);b.last_active=act end end
        if h and h.object then local act=visible and h.draw_visible~=false;if h.last_active~=act then h.object:SetActive(act);h.last_active=act end end
        if t and t.object then local act=visible and t.draw_visible~=false;if t.last_active~=act then t.object:SetActive(act);t.last_active=act end end
    end
    row.visible=visible
end
local function sourceGroupedMoveCanSkip(pool,row,n,recipe,current)
    -- Legacy projection is perspective: a translated cached mesh is no
    -- longer the projection of the source point at the new chart time.
    -- Recompute it every admitted frame, even while its carrier range is
    -- otherwise rigid and shareable through a motion group.
    if recipe.legacy_projected then return false end
    local groups=pool.groups
    if not groups or row.groupOwner~=n or row.groupEpoch~=groups.epoch then return false end
    local previous=row.groupLastCurrent
    -- A reverse scroll, speed rebase or first bind must revisit the boundary
    -- test. Stable forward frames already move through the shared parent.
    if previous==nil or current<previous then return false end
    if nativeSourceRetainedFactory(recipe.factory) then
        local state=pool.states[n.nid]
        if row.groupRigid and not (state and state.held) and n.end_y<=current+pool.config.distance then
            row.groupLastCurrent=current
            return true
        end
    elseif not row.groupFar and n.display_y<=current+pool.config.distance then
        row.groupLastCurrent=current
        return true
    end
    return false
end
local function legacyPart3Size(recipe,ratio,fallback)
    -- Only an active original size2 pair enables SetSize in Move. Without
    -- it, retain each Sprite's independently resolved size; never inject an
    -- intrinsic-texture endpoint. Keep the original float32 arithmetic.
    local start=recipe.legacy_size_start;local finish=recipe.legacy_size_end
    if not (start and finish and start[1] and start[2] and finish[1] and finish[2]) then
        return fallback
    end
    local f=scale3float;local t=f(ratio)
    return {f(f(finish[1]-start[1])*t+start[1]),
        f(f(finish[2]-start[2])*t+start[2])}
end
-- Travel belongs to the source lane; the display window alone is global.
local function sourceLaneTravel(pool,recipe,lane)
    local list=pool.config.motion.lane_travel_720
    if list and list[lane] then return list[lane] end
    if recipe.layout and recipe.layout.travel_720 then return recipe.layout.travel_720 end
    if recipe.start_y and recipe.end_y then return recipe.start_y-recipe.end_y end
    return pool.config.motion.travel_720
end
-- Keep this calculation lazy. The projected path returns before it needs
-- any RectTransform units, including on every frame of a long note.
local function sourceLaneUnit(pool,n,rect,recipe)
    local S=CS.UnityEngine and CS.UnityEngine.Screen
    local sw,sh=S and S.width,S and S.height
    local units=pool.laneUnits
    if sw and sh and units and pool.unitSw==sw and pool.unitSh==sh and units[n.lane] then
        return units[n.lane]
    end
    local unit=rect.rect.width/recipe.lane_width_720
    if sw and sh then
        if not units or pool.unitSw~=sw or pool.unitSh~=sh then
            units={};pool.laneUnits=units;pool.unitSw=sw;pool.unitSh=sh
        end
        units[n.lane]=unit
    end
    return unit
end
local function sourcePoolMove(pool,row,n,current,hwPre)
    if not pool.config.motion then return end
    local recipe=scale3Recipes[n.lane]
    if sourceGroupedMoveCanSkip(pool,row,n,recipe,current) then return end
    if pool.groups and not nativeSourceRetainedFactory(recipe.factory) then
        NativeSourceGroups.Bind(pool.groups,row,n,current,scale3Recipes)
        return
    end
    local rect,unit
    if pool.groups and row.groupOwner==n then
        -- The owned binding already captured these values. Its epoch
        -- handles flow changes; stable frames need no boxed Rect read.
        rect,unit=row.groupRect,row.groupUnit
    else
        rect=row.rectNoteRange
        if not rect then rect=row.note.rectNoteRange;row.rectNoteRange=rect end
    end
    local head,tail,part3State,part3Geometry,canSaveRigid,isHold,hidden
    if nativeSourceRetainedFactory(recipe.factory) then
        isHold=n.endtime>n.time
        local state
        if isHold then
            state=pool.states[n.nid]
            if not state then state={};pool.states[n.nid]=state end
            part3State=state
        end
        local headRatio
        if state then
            headRatio,tail,hidden=NativeSourcePart3.Step(state,n,current,pool.config.distance,state.held,recipe.toggle)
        else
            headRatio=scale3float((n.display_y-current)/pool.config.distance)
            tail=headRatio
        end
        local plane=pool.config.motion.legacy_play_plane
        local hwRigidReady=not hidden and plane and
            recipeConstantSize(recipe) and recipe.start_x and recipe.end_x and
            (recipe.factory or 'part3')=='part3' and row.part3Mesh and row.part3Mesh.projectionRoot and
            not (state and (state.held or state.hidden)) and
            ((not isHold and n.display_y<=current+pool.config.distance) or
             (isHold and n.end_y<=current+pool.config.distance))
        if plane and recipe.legacy_projected and
                (recipe.factory or 'part3')=='part3' and recipe.start_x and recipe.end_x and
                row.part3Mesh and NativeSourcePart3Mesh and NativeSourcePart3Mesh.UpdateHwNote then
            if hidden then
                LegacyLifetime.Visibility(pool.lifetime,row.module,false)
                sourcePart3Visibility(row,false)
            end
            local rootT=pool.rootTransform or pool.root.transform
            local srcHeadY=(state and state.head) or n.display_y
            if NativeSourcePart3Mesh.UpdateHwNote(row,recipe,n,isHold,headRatio,tail,hidden,
                    hwRigidReady,srcHeadY,current,pool.config.distance,plane,pool.noteCamera,rootT,hwPre) then
                return
            end
        end
        local rigidReady=hwRigidReady and plane.default_2d
        canSaveRigid=rigidReady
        local p3=row.p3Rigid
        if rigidReady and p3 and p3.carrier==row.carrier and p3.recipe==recipe and
                p3.distance==pool.config.distance and p3.chord==row.chord and
                p3.has_tail==isHold and current>=p3.baseCurrent and
                NativeSourcePart3Mesh and NativeSourcePart3Mesh.UpdateRigid then
            local t=-(current-p3.baseCurrent)/pool.config.distance
            if NativeSourcePart3Mesh.UpdateRigid(row,recipe,isHold,p3.dxSpan*t,p3.dySpan*t,p3.dzSpan*t) then
                return
            end
        end
        if plane and recipe.legacy_projected and
                (recipe.factory or 'part3')=='part3' and recipe.start_x and recipe.end_x and
                row.part3Mesh and NativeSourcePart3Mesh and NativeSourcePart3Mesh.UpdateProjectedFast then
            if hidden then
                LegacyLifetime.Visibility(pool.lifetime,row.module,false)
                sourcePart3Visibility(row,false)
            end
            local rootT=pool.rootTransform or pool.root.transform
            NativeSourcePart3Mesh.UpdateProjectedFast(row,recipe,isHold,headRatio,tail,
                plane,pool.noteCamera,rootT)
            if canSaveRigid and NativeSourcePart3Mesh.Displacement then
                local dxSpan,dySpan,dzSpan=NativeSourcePart3Mesh.Displacement(pool.noteCamera,rootT,rect,
                    plane,recipe.start_x-recipe.end_x,recipe.start_y-recipe.end_y,row)
                row.p3Rigid={carrier=row.carrier,recipe=recipe,distance=pool.config.distance,chord=row.chord,
                    has_tail=isHold,baseCurrent=current,dxSpan=dxSpan,dySpan=dySpan,dzSpan=dzSpan}
            else
                row.p3Rigid=nil
            end
            return
        end
        head=headRatio
        if recipe.start_x and recipe.end_x then
            local hx=NativeSourceGeometry.Position(recipe.start_x,recipe.end_x,headRatio)
            local tx=NativeSourceGeometry.Position(recipe.start_x,recipe.end_x,tail)
            local hy=NativeSourceGeometry.Position(recipe.start_y,recipe.end_y,headRatio)
            local ty=NativeSourceGeometry.Position(recipe.start_y,recipe.end_y,tail)
            local fixedHead=isHold and recipe.head_size or recipe.tap_head_size or recipe.head_size
            local fixedTail=isHold and recipe.tail_size or recipe.tap_head_size or recipe.head_size
            local headSize=legacyPart3Size(recipe,head,fixedHead)
            local tailSize=legacyPart3Size(recipe,tail,fixedTail)
            local bodyPoints,meta=NativeSourceGeometry.BodyPoints({hx,hy},{tx,ty},headSize,tailSize,
                recipe.anchor,recipe.rotate,recipe.body_axis)
            local headCx,headCy=NativeSourceGeometry.Center(hx,hy,headSize[1],headSize[2],
                recipe.anchor,recipe.rotate)
            local tailCx,tailCy=NativeSourceGeometry.Center(tx,ty,tailSize[1],tailSize[2],
                recipe.anchor,recipe.rotate)
            part3Geometry={head_x=hx,tail_x=tx,head_y=hy,tail_y=ty,points=meta,vertices=bodyPoints,
                has_tail=isHold,
                head_vertices=NativeSourceGeometry.HeadPoints(headCx,headCy,headSize,recipe.rotate),
                tail_vertices=isHold and NativeSourceGeometry.HeadPoints(tailCx,tailCy,tailSize,recipe.rotate) or nil}
            if recipe.factory=='scale3part3' then
                part3Geometry.vertices,part3Geometry.sliced_body=NativeSourceFactory.Scale3Part3(
                    recipe,part3Geometry.head_vertices,part3Geometry.tail_vertices or part3Geometry.head_vertices)
            elseif recipe.factory=='tile3' then
                part3Geometry.vertices,part3Geometry.body_crops=NativeSourceFactory.Tile3(
                    recipe,part3Geometry.head_vertices,part3Geometry.tail_vertices or part3Geometry.head_vertices)
            end
        end
        -- The old MUI stores trajectory endpoints per lane.  A radial or
        -- otherwise nonuniform Key skin can have a zero-length lane, so the
        -- shared validation travel is not the lane's actual local motion.
        local laneTravel=(recipe.start_y or pool.config.motion.travel_720)-(recipe.end_y or 0)
        unit=unit or sourceLaneUnit(pool,n,rect,recipe)
        head=NativeSourcePart3.Position(laneTravel,0,head)*unit
        tail=NativeSourcePart3.Position(laneTravel,0,tail)*unit
        if hidden then
            LegacyLifetime.Visibility(pool.lifetime,row.module,false)
            sourcePart3Visibility(row,false)
        end
    else
        unit=unit or sourceLaneUnit(pool,n,rect,recipe)
        head,tail=NativeSourceMotion.Range(pool.config.motion,n,current,pool.config.distance,unit,sourceLaneTravel(pool,recipe,n.lane))
    end
    local changed=true
    local ownsProjectedMesh=nativeSourcePart3Factory(recipe.factory) and part3Geometry and row.part3Mesh
    local skipNativeRange=ownsProjectedMesh and recipe.legacy_projected==true and pool.config.motion.legacy_play_plane~=nil
    if pool.groups then
        changed=NativeSourceGroups.BindPart3(pool.groups,row,n,current,recipe,
            part3State and part3State.head or n.display_y,part3State and part3State.held,head,tail)
    elseif not skipNativeRange then
        local low,high=rect.offsetMin,rect.offsetMax
        local V=CS.UnityEngine.Vector2
        rect.offsetMin=V(low.x,head);rect.offsetMax=V(high.x,tail)
    end
    -- OnWillRenderObject is too late/visibility-dependent after a source
    -- contraction changes this native range. Flush its EXISTING C++ size
    -- cache now, or a correct rect can still draw yesterday's long body.
    if row.part3Layout and changed and not ownsProjectedMesh then
        row.part3Layout:UpdateSpriteSize()
    end
    if ownsProjectedMesh then
        local rootT=pool.rootTransform or pool.root.transform
        NativeSourcePart3Mesh.Update(row,recipe,part3Geometry,unit,
            pool.config.motion.legacy_play_plane,pool.noteCamera,rootT)
        if canSaveRigid and NativeSourcePart3Mesh.Displacement then
            local dxSpan,dySpan,dzSpan=NativeSourcePart3Mesh.Displacement(pool.noteCamera,rootT,rect,
                pool.config.motion.legacy_play_plane,recipe.start_x-recipe.end_x,recipe.start_y-recipe.end_y,row)
            row.p3Rigid={carrier=row.carrier,recipe=recipe,distance=pool.config.distance,chord=row.chord,
                has_tail=isHold,baseCurrent=current,dxSpan=dxSpan,dySpan=dySpan,dzSpan=dzSpan}
        else
            row.p3Rigid=nil
        end
    end
end
local function sourcePoolSlot(pool,module,carrier,lane,n,current,hwPre)
    local row=pool.slots[module]
    if not row then
        assert(module<=pool.config.capacity,'Source visual pool exceeds its native sorting range')
        local object,note,noteId
        if pool.prewarm and #pool.prewarm>0 then
            local pw=pool.prewarm[#pool.prewarm];pool.prewarm[#pool.prewarm]=nil
            object,note,noteId=pw.object,pw.note,pw.note_id
        else
            object=CS.UnityEngine.Object.Instantiate(pool.template,pool.root.transform,false)
            note=assert(object:GetComponent(typeof(CS.Malody.Scene.Play.Note.PlayNoteKeySkin)))
            noteId=note:GetInstanceID()
        end
        object.name='legacy-source-native-note-'..module
        row={object=object,note=note,note_id=noteId,module=module};pool.slots[module]=row
        if nativeSourceRetainedFactory(scale3Recipes[lane].factory) then
            local ok,layout=pcall(function()
                return note.body:GetComponent(typeof(CS.Malody.UI.UISpriteRect))
            end)
            if ok then row.part3Layout=layout end
        end
        NATIVE_SOURCE_POOL.created=NATIVE_SOURCE_POOL.created+1
    elseif row.carrier then
        NATIVE_SOURCE_POOL.reused=NATIVE_SOURCE_POOL.reused+1
    end
    -- Preparation also discovers the native size/style metadata on a FIRST
    -- allocation. It is not merely a restore step for reused visual slots.
    row.cached_depth=nil
    row.fast_ready_ver=nil
    row.rigid_style_ver=nil
    row.hw_style_ver=nil
    row.p3Rigid=nil
    row.hwRigid=nil
    row.slot_ver=(row.slot_ver or 0)+1
    local recipe=scale3Recipes[lane]
    local isHold=n.endtime>n.time
    row.chord=n.chord==true
    if row.part3Mesh and not nativeSourcePart3Factory(recipe.factory) then
        restoreGhostNoteComponents(row)
        NativeSourcePart3Mesh.Dispose(row)
    end
    local canReuseMode=((pool.input.native_mods or 0)&~1)==0
    -- A tap and a hold on the same lane can bind different head art
    -- (tex and tex5). Never populate one from the other on a recycled slot.
    local cacheKey=isHold and -lane or lane
    local lc=pool.laneSpriteCache and pool.laneSpriteCache[cacheKey]
    local laneSpritesReady=(row.init_lane==lane and row.init_hold==isHold)
        or (lc~=nil and lc.bodySprite~=nil
            and (lc.overlapSprite~=nil or (isHold and recipe.head_file or recipe.tap_head_file)~=nil)
            and (not isHold or lc.rearSprite~=nil or recipe.tail_file~=nil)
            and (not row.chord or not recipe.chord_head_uv or lc.headSprite~=nil or recipe.chord_head_file~=nil))
    local sameMeshReuse=(row.part3Mesh~=nil and recipe.legacy_projected==true
        and nativeSourcePart3Factory(recipe.factory)
        and canReuseMode and laneSpritesReady
        and row.note.body and row.note.body.sprite~=nil)
    if sameMeshReuse then
        if not row.visible then row.object:SetActive(true);row.visible=true end
        if (row.init_lane~=lane or row.init_hold~=isHold) and lc then
            local nt=row.note
            if lc.bodySprite and nt.body.sprite~=lc.bodySprite then nt.body.sprite=lc.bodySprite end
            if nt.overlap.sprite~=lc.overlapSprite then nt.overlap.sprite=lc.overlapSprite end
            if nt.head.sprite~=lc.headSprite then nt.head.sprite=lc.headSprite end
            if nt.rearOverlap.sprite~=lc.rearSprite then nt.rearOverlap.sprite=lc.rearSprite end
            local hex=recipe.note_color or '#FFFFFF';local op=recipe.note_opacity or 100
            if row.init_color_hex~=hex or row.init_color_op~=op then
                applySourceNoteVisual(row,recipe)
                row.init_color_hex=hex;row.init_color_op=op
            end
            row.init_lane=lane
        end
        row.init_hold=isHold
        NATIVE_SOURCE_POOL.links_preserved=NATIVE_SOURCE_POOL.links_preserved+1
        row.carrier=carrier;row.lane=lane
        row.sortingBase=pool.config.base+(module-1)*5
        local rootT=pool.rootTransform or pool.root.transform
        local plane=pool.config.motion and pool.config.motion.legacy_play_plane
        local hw=hwPre or ((plane and (recipe.factory or 'part3')=='part3'
            and NativeSourcePart3Mesh.EnsureHwPlane)
            and NativeSourcePart3Mesh.EnsureHwPlane(pool.noteCamera,plane,rootT) or nil)
        if row.part3Mesh.ensured_chord~=row.chord or row.part3Mesh.ensured_recipe~=recipe or row.part3Mesh.ensured_tail~=isHold then
            NativeSourcePart3Mesh.Ensure(row,recipe,isHold,hw and hw.tr or rootT)
        else
            row.part3Mesh.ensured_carrier=carrier
            row.part3Mesh._last_mver=nil;row.part3Mesh._last_hr=nil;row.part3Mesh._last_tr=nil;row.part3Mesh._last_vis=nil;row.part3Mesh._last_hold=nil
        end
        disableGhostNoteComponents(row)
        sourcePoolMove(pool,row,n,current,hw)
        applySourceSorting(row,false)
        return row
    end
    if recipe.factory=='scale3' then prepareScale3Admission(row.note,carrier,lane) end
    local before=NativeSourceInput.Get(carrier,'get_NoteObject')
    row.object:SetActive(true);row.visible=true;row.note.holdHeadType=pool.headMode
    row.note:InitObject(carrier,pool.layer)
    local after=NativeSourceInput.Get(carrier,'get_NoteObject')
    local same=(before==nil and after==nil) or before and after and before:Equals(after)
    if not same then
        NATIVE_SOURCE_POOL.original_native_links_changed=NATIVE_SOURCE_POOL.original_native_links_changed+1
        error('Source visual initialization must never rebind original carrier.NoteObject')
    end
    NATIVE_SOURCE_POOL.links_preserved=NATIVE_SOURCE_POOL.links_preserved+1
    applySourceNoteVisual(row,recipe)
    row.init_color_hex=recipe.note_color or '#FFFFFF';row.init_color_op=recipe.note_opacity or 100
    local angle=recipe.rotate or 0
    if (row.last_angle or 0)~=angle then
        local rotation=recipe._cached_rot
        if not rotation or recipe._cached_angle~=angle then
            rotation=CS.UnityEngine.Quaternion.Euler(0,0,-angle)
            recipe._cached_rot=rotation;recipe._cached_angle=angle
        end
        local note=row.note
        note.body.transform.localRotation=rotation
        note.tail.transform.localRotation=rotation
        note.head.transform.localRotation=rotation
        note.overlap.transform.localRotation=rotation
        note.rearOverlap.transform.localRotation=rotation
        row.last_angle=angle
    end
    -- The original tap has no hold-runtime owner. Only an LN needs its owned
    -- visual policy adjusted; a missing/mismatched LN owner remains an error.
    if isHold then sourcePoolPolicy(pool,row.note,carrier) end
    row.note:UpdateObject()
    NATIVE_SOURCE_POOL.cpp_updates=NATIVE_SOURCE_POOL.cpp_updates+1
    row.carrier=carrier;row.lane=lane;row.init_lane=lane;row.init_hold=isHold
    if recipe.legacy_projected and pool.laneSpriteCache and row.note.body and row.note.body.sprite then
        local cache=pool.laneSpriteCache[cacheKey]
        if not cache then cache={};pool.laneSpriteCache[cacheKey]=cache end
        cache.bodySprite=cache.bodySprite or row.note.body.sprite
        cache.overlapSprite=cache.overlapSprite or (row.note.overlap and row.note.overlap.sprite)
        cache.headSprite=cache.headSprite or (row.note.head and row.note.head.sprite)
        cache.rearSprite=cache.rearSprite or (row.note.rearOverlap and row.note.rearOverlap.sprite)
    end
    row.sortingBase=pool.config.base+(module-1)*5
    if nativeSourcePart3Factory(recipe.factory) and nativePart3MeshAvailable(row) then
        local rootT=pool.rootTransform or pool.root.transform
        local plane=pool.config.motion and pool.config.motion.legacy_play_plane
        local hw=hwPre or ((plane and recipe.legacy_projected and (recipe.factory or 'part3')=='part3'
            and NativeSourcePart3Mesh.EnsureHwPlane)
            and NativeSourcePart3Mesh.EnsureHwPlane(pool.noteCamera,plane,rootT) or nil)
        NativeSourcePart3Mesh.Ensure(row,recipe,isHold,hw and hw.tr or rootT)
        if recipe.legacy_projected then disableGhostNoteComponents(row) end
    end
    sourcePoolMove(pool,row,n,current,hwPre)
    local sourceHeight
    if pool.config.motion and recipe.factory=='scale3' then
        sourceHeight=NativeSourceMotion.AdmittedHeight(pool.config.motion,n,scale3Recipes[lane].layout)
    end
    if recipe.factory=='scale3' then finishScale3Admission(row.note,carrier,lane,pool.layer,sourceHeight) end
    applySourceSorting(row,true)
    return row
end
local function sourceSetVisible(row,visible)
    if row.visible~=visible then sourcePart3Visibility(row,visible) end
end
local function hideHitRow(pool,module,row)
    local recipe=scale3Recipes[row.lane]
    -- A retained LN head hit does not hide the whole body. Without bit 2
    -- it never advances to the tail; FIFO retirement owns its exit.
    local hold=row.owner and row.owner.endtime>row.owner.time
    if recipe.toggle&1~=0 and not (nativeSourceRetainedFactory(recipe.factory) and hold) then
        LegacyLifetime.Visibility(pool.lifetime,module,false)
        sourceSetVisible(row,false)
    end
end
local function sourceHideHit(pool,carrier,sourceNote)
    -- A resolved source note owns at most one current drawable. Index only
    -- those owners; a retired FIFO entry may still refer to a reused slot.
    local indexed=sourceNote and pool.byOwner[sourceNote]
    if indexed and indexed.owner==sourceNote then
        hideHitRow(pool,indexed.module,indexed)
        return true
    end
    -- Early or unresolved events still need native carrier matching.
    local found=false
    for module,row in pairs(pool.slots) do
        local match=(sourceNote~=nil and row.owner==sourceNote)
            or (row.carrier~=nil and (row.carrier==carrier or ((sourceNote==nil or row.owner==nil) and row.carrier:Equals(carrier))))
        if match then
            found=true
            hideHitRow(pool,module,row)
        end
    end
    return found
end
local function nativeSourcePoolHit(event)
    if not sourcePool then return end
    event=event or Game:HitEvent()
    local grade=event:JudgeResult()
    if grade<1 or grade>4 then return end
    local carrier=scale3HitCarrier(event,true)
    if not carrier then return end
    local sourceNote=sourcePool.byCarrier and (sourcePool.byCarrier[carrier] or sourcePool.byCarrier[sourceCarrierId(carrier)])
    local sourceRecipe=sourceNote and scale3Recipes[sourceNote.lane]
    if (not sourceRecipe or nativeSourceRetainedFactory(sourceRecipe.factory)) and sourcePool.config.motion and
        (sourcePool.config.motion.scope=='legacy-linear-part3-v1' or sourcePool.config.motion.scope=='legacy-mixed-v1') then
        local start=sourceNote and sourceNote._carrier_start
        if start==nil then start=NativeSourceInput.Get(carrier,'get_StartOffset') end
        sourcePool.events[#sourcePool.events+1]={carrier=carrier,note=sourceNote,grade=grade,time=event:Time(),start=start}
        return
    end
    if grade==4 then return end
    if sourcePool.lifetime and sourceHideHit(sourcePool,carrier,sourceNote) then return end
    for _,old in ipairs(sourcePool.pending) do if old==carrier or old:Equals(carrier) then return end end
    sourcePool.pending[#sourcePool.pending+1]=carrier
end
local function nativeSourcePoolInput(lane,kind,time)
    if not sourcePool or not sourcePool.config.motion then return end
    if kind==3 and scale3Recipes[lane] and nativeSourceRetainedFactory(scale3Recipes[lane].factory) and
        (sourcePool.config.motion.scope=='legacy-linear-part3-v1' or sourcePool.config.motion.scope=='legacy-mixed-v1') then
        sourcePool.events[#sourcePool.events+1]={lane=lane,release=true,time=time}
    end
end
local function sourcePoolEvents(pool,judgeTime)
    local count=#pool.events;local pending=0
    for _,event in ipairs(pool.events) do
        -- Native Auto can dispatch its nominal timestamp before the current
        -- fractional display frame reaches that time. 437's Auto KeyUIS has
        -- not hit yet on that frame. Keep the visual event until its clock;
        -- gameplay judgement and the event itself stay owned by maV.
        if event.time and event.time>judgeTime then
            pending=pending+1;pool.events[pending]=event
        else
        if event.release then
            local bucket=pool.heldByLane[event.lane]
            if bucket then
                for nid,state in pairs(bucket) do
                    local n=pool.scroll.notes[nid]
                    NATIVE_SOURCE_POOL.release_candidates=NATIVE_SOURCE_POOL.release_candidates+1
                    if state.held and event.time and event.time>=n.endtime then
                        state.tailCommitted=true
                    else
                        state.held=false
                    end
                end
                -- A completed tail remains visually held while its retained
                -- head finishes, but it no longer needs a later lane scan.
                pool.heldByLane[event.lane]=nil
            end
        else
            local found=event.note
            if found then
                local cand=pool.input.carriers[found.nid]
                if not (cand and (cand==event.carrier or cand:Equals(event.carrier))) then found=nil end
            end
            if not found then
                for _,n in ipairs(pool.byStart[event.start] or {}) do
                    local cand=pool.input.carriers[n.nid]
                    if cand==event.carrier or cand:Equals(event.carrier) then found=n;break end
                end
            end
            assert(found,'Original Part3 hit has no source owner')
            local n=found;local recipe=scale3Recipes[n.lane]
            if not nativeSourceRetainedFactory(recipe.factory) then
                if event.grade~=4 then sourceHideHit(pool,event.carrier,n) end
            elseif n.endtime>n.time then
                local state=pool.states[n.nid]
                if not state then state={};pool.states[n.nid]=state end
                if event.grade~=4 and event.time>=n.endtime and state.held then
                    state.tailCommitted=true
                    sourceHoldMembership(pool,n,state,false)
                else
                    state.held=event.grade~=4 and event.time<n.endtime
                    sourceHoldMembership(pool,n,state,state.held)
                end
                -- Capture in the first held Move. An invented fixed frame
                -- interval changes retained distance and is not an old rule.
            elseif event.grade~=4 and not sourceHideHit(pool,event.carrier,n) then
                pool.pending[#pool.pending+1]=event.carrier
            end
        end
        end
    end
    -- Keep the event buffer across idle frames. Replacing it allocated one
    -- empty table per rendered frame even after the entire chart retired.
    for i=count,pending+1,-1 do pool.events[i]=nil end
end
local function sourcePoolMembers(pool,frame)
    local rows={}
    for _,entry in ipairs(frame.drawables) do
        local n=entry.note;local row=pool.slots[entry.module]
        rows[#rows+1]=string.format('{"module":%d,"nid":%d,"lane":%d,"id":%d,"time":%.17g,"endtime":%.17g,"head_y":%.17g,"tail_y":%.17g,"chord":%s}',
            entry.module,n.nid,n.lane,row.note_id or row.note:GetInstanceID(),n.time,n.endtime,n.display_y,n.end_y,row.chord and 'true' or 'false')
    end
    NATIVE_SOURCE_MEMBERS='['..table.concat(rows,',')..']'
end
local function buildPreloadedPoolState(pool,input)
    local scroll=LegacyScroll.Build(input)
    local byStart,byCarrier={},{}
    for _,n in pairs(scroll.notes) do
        -- 437's source clock truncates to integer ms; a real MC native
        -- carrier can retain fractional offsets. Index its identity by
        -- the ORIGINAL carrier offset, never by a source visual time.
        local carrier=input.carriers[n.nid]
        local start=n._carrier_start
        if start==nil then start=NativeSourceInput.Get(carrier,'get_StartOffset') end
        local bucket=byStart[start] or {};byStart[start]=bucket;bucket[#bucket+1]=n
        byCarrier[carrier]=n
        local cid=sourceCarrierId(carrier)
        if cid~=nil and cid~=carrier then byCarrier[cid]=n end
    end
    local lifetime=LegacyLifetime.New(scroll,pool.config.distance,pool.config.judge_ahead)
    return {input=input,scroll=scroll,byStart=byStart,byCarrier=byCarrier,lifetime=lifetime}
end
local function preloadNativeSourcePool()
    local pool=sourcePool
    if not pool or pool.input or pool.preloaded then return end
    if not (NativeSourceInput and NativeSourceInput.Preload) then return end
    if NativeSourcePart3Mesh and NativeSourcePart3Mesh.Warmup then NativeSourcePart3Mesh.Warmup() end
    local ok,layers=pcall(function()
        return CS.UnityEngine.Object.FindObjectsOfType(typeof(CS.Malody.Play.NoteLayer),false)
    end)
    if not (ok and layers and layers.Length==1) then return end
    local input=NativeSourceInput.Preload(layers[0])
    if not input then return end
    local okBuild,pre=pcall(buildPreloadedPoolState,pool,input)
    if okBuild and pre then pool.preloaded=pre end
end
local function updateNativeSourcePool(fc)
    local pool=sourcePool
    if not pool then return end
    if not pool.input then
        local U=CS.UnityEngine
        local layers=U.Object.FindObjectsOfType(typeof(CS.Malody.Play.NoteLayer),false)
        assert(layers.Length==1,'Source visuals require one original NoteLayer')
        local input=NativeSourceInput.Read(layers[0])
        if not input then
            if not pool.preloaded then preloadNativeSourcePool() end
            return
        end
        if pool.preloaded and pool.preloaded.input==input then
            local pre=pool.preloaded;pool.preloaded=nil
            pool.input=pre.input;pool.scroll=pre.scroll
            pool.byStart=pre.byStart;pool.byCarrier=pre.byCarrier;pool.lifetime=pre.lifetime
        else
            pool.preloaded=nil
            local pre=buildPreloadedPoolState(pool,input)
            pool.input=pre.input;pool.scroll=pre.scroll
            pool.byStart=pre.byStart;pool.byCarrier=pre.byCarrier;pool.lifetime=pre.lifetime
        end
        sourcePoolObjects(pool,layers[0])
        -- Other Mods retain the original per-object visual update path;
        -- their alpha/appearance semantics are not assumed affine.
        if pool.config.motion and pool.config.motion.affine_groups and pool.input.native_mods==0 then
            pool.groups=NativeSourceGroups.New(pool.root,pool.config.motion,pool.config.distance)
            NATIVE_SOURCE_POOL.fast_motion=1
        end
    end
    if pool.config.motion and pool.config.motion.speed_source=='native-layer' then
        local spTick=(pool._speed_tick or 0)+1;pool._speed_tick=spTick
        if pool.config.motion.speed==nil or fc==nil or (spTick%8)==1 then
            local speed=NativeSourceInput.VisualSpeed(pool.input)
            if speed~=pool.config.motion.speed then
                pool.config.motion.speed=speed
                pool.config.distance=632.5/scale3float(speed*scale3float(pool.config.motion.scale))
                pool.lifetime.distance=pool.config.distance
                if pool.groups then NativeSourceGroups.Reconfigure(pool.groups,pool.config.distance) end
            end
        end
    end
    if pool.saved_layer_window and (fc==nil or pool._window_period~=fc//16) then
        pool._window_period=fc and fc//16
        pcall(collapseSourceLayerWindow,pool)
    end
    local judgeTime,displayTime=NativeSourceInput.Times(pool.input)
    sourcePoolEvents(pool,judgeTime)
    local frame=LegacyLifetime.Step(pool.lifetime,judgeTime,displayTime,pool.frame)
    pool.frame=frame
    if pool.groups then NativeSourceGroups.Update(pool.groups,frame.display_y) end
    local frameHw
    if pool.config.motion and pool.config.motion.legacy_play_plane
            and NativeSourcePart3Mesh and NativeSourcePart3Mesh.EnsureHwPlane then
        local rootT=pool.rootTransform or pool.root.transform
        frameHw=NativeSourcePart3Mesh.EnsureHwPlane(pool.noteCamera,pool.config.motion.legacy_play_plane,rootT,fc)
        if frameHw then NativeSourcePart3Mesh.UpdateHwGroups(frameHw,frame.display_y,pool.config.distance) end
    end
    for _,event in ipairs(frame.events) do
        if event.operation=='admit' then
            local n=event.note
            local row=sourcePoolSlot(pool,event.module,assert(pool.input.carriers[n.nid]),n.lane,n,frame.display_y,frameHw)
            if row.owner then pool.byOwner[row.owner]=nil end
            row.owner=n;pool.byOwner[n]=row
            NATIVE_SOURCE_POOL.admitted=NATIVE_SOURCE_POOL.admitted+1
        else
            if event.hide then sourceSetVisible(assert(pool.slots[event.module]),false) end
            NATIVE_SOURCE_POOL.retired=NATIVE_SOURCE_POOL.retired+1
        end
    end
    for i=#pool.pending,1,-1 do
        if sourceHideHit(pool,pool.pending[i]) then table.remove(pool.pending,i) end
    end
    local visible=0
    local updates=0
    local dispY=frame.display_y
    local dist=pool.config.distance
    local farBound=dispY+dist
    local drawables=frame.drawables
    local slots=pool.slots
    local states=pool.states
    local recipes=scale3Recipes
    local hasGroups=pool.groups~=nil
    for i=1,#drawables do
        local entry=drawables[i]
        local row=assert(slots[entry.module]);local draw=entry.slot.busy
        assert(row.owner==entry.note,'Source drawable lost its first-free slot owner')
        if row.visible~=draw then sourceSetVisible(row,draw) end
        if draw then
            local n=entry.note
            local recipe=recipes[n.lane]
            local hr=frameHw and row.hwRigid
            if hr and hr.group and hr.epoch==hr.group.epoch and hr.dist==dist
                    and hr.slot_ver==row.slot_ver and hr.recipe==recipe and hr.chord==row.chord
                    and row.sortedBase==row.sortingBase and row.meshSortedBase==row.sortingBase then
                local isHold=n.endtime>n.time
                if hr.has_tail==isHold then
                    local st=isHold and states[n.nid] or nil
                    if not (st and (st.held or st.hidden)) and
                            ((not isHold and n.display_y<=farBound) or (isHold and n.end_y<=farBound)) then
                        if row.visible then visible=visible+1 end
                        updates=updates+1
                        goto next_drawable
                    end
                end
            end
            local ft=frameHw and row.hwTapFast
            if ft and ft.hw==frameHw and ft.hw_ver==frameHw.ver and ft.slot_ver==row.slot_ver
                    and ft.recipe==recipe and ft.chord==row.chord and ft.head.last_active==true
                    and row.sortedBase==row.sortingBase and row.meshSortedBase==row.sortingBase
                    and n.endtime<=n.time and row.visible~=false then
                local f=scale3float
                local hrVal=f((n.display_y-dispY)/dist)
                local head=ft.head
                local hwW=f(f(ft.dw*hrVal)+ft.w0)
                local hwH=ft.dh==0 and ft.h0 or f(f(ft.dh*hrVal)+ft.h0)
                local hx=f(f(ft.dx*hrVal)+ft.ex)
                local hy=f(f(ft.dy*hrVal)+ft.ey)
                if ft.ox~=0 then hx=f(hx+f(ft.ox*hwW)) end
                if ft.oy~=0 then hy=f(hy+f(ft.oy*hwH)) end
                local tr=ft.tr
                if head._hw_px~=hx or head._hw_py~=hy then
                    local pv=ft.pv
                    if head._hw_px~=hx then pv.x=hx end
                    if head._hw_py~=hy then pv.y=hy end
                    tr.localPosition=pv
                    head._hw_px=hx;head._hw_py=hy
                end
                if head._hw_sx~=hwW or head._hw_sy~=hwH then
                    local sv=ft.sv
                    if head._hw_sx~=hwW then sv.x=hwW end
                    if head._hw_sy~=hwH then sv.y=hwH end
                    tr.localScale=sv
                    head._hw_sx=hwW;head._hw_sy=hwH
                end
                visible=visible+1
                updates=updates+1
                goto next_drawable
            end
            local skipNative=(row.part3Mesh~=nil and recipe~=nil and recipe.legacy_projected==true)
            if not hasGroups and not skipNative then
                row.note:UpdateObject();NATIVE_SOURCE_POOL.cpp_updates=NATIVE_SOURCE_POOL.cpp_updates+1
            end
            -- UpdateObject and native pool checkout can restore prefab order;
            -- repair it after the native update and before the frame is drawn.
            sourcePoolMove(pool,row,n,dispY,frameHw)
            applySourceSorting(row,not hasGroups and not skipNative)
            if row.visible then visible=visible+1 end
            updates=updates+1
        end
        ::next_drawable::
    end
    local stats=NATIVE_SOURCE_POOL
    stats.updates=stats.updates+updates
    if NATIVE_SOURCE_DEBUG_MEMBERS and (#frame.events>0 or not pool.members) then sourcePoolMembers(pool,frame);pool.members=true end
    stats.frames=stats.frames+1;stats.visible=visible;stats.active=#frame.active
    stats.judge_time=judgeTime;stats.display_time=displayTime;stats.source_y=frame.display_y
    stats.motion_speed=pool.config.motion and pool.config.motion.speed or 0;stats.motion_distance=pool.config.distance
    if pool.groups then stats.group_moves=pool.groups.moves end
end
