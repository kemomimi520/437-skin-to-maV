-- Research-only ordinary Key appearance initialization. No Free callback,
-- chart clock, judge, setting or score writes. Original C++ still renders.
-- Observe the native active list; refresh a newly observed native object
-- once with its source head policy. With native_frame_driver, this runs from
-- the original layer's onAfterUpdate through an ORIGINAL C# method target.
-- The older ordinary Update path can miss a later admission in that frame.
-- Neither path yet reproduces the 437 admission/FIFO timeline.
-- The active List version avoids scanning unchanged objects every frame.
local admissionUpdate
local function initNoteAdmission(data)
    admissionUpdate=nil
    if not data.admission_policy then return end
    xlua.load_assembly('Assembly-CSharp')
    xlua.load_assembly('UnityEngine.CoreModule')
    if initNativePainter then initNativePainter(data) end
    local modes=data.admission_policy
    local flags=typeof(CS.System.Reflection.BindingFlags)
    local public=CS.System.Enum.Parse(flags,'Instance, Public')
    local all=CS.System.Enum.Parse(flags,'Instance, Public, NonPublic, DeclaredOnly')
    local defaults=CS.System.Reflection.BindingFlags.Default
    local empty=CS.System.Array.CreateInstance(typeof(CS.System.Object),0)
    local layers=CS.UnityEngine.Object.FindObjectsOfType(typeof(CS.Malody.Play.NoteLayer),false)
    assert(layers.Length==1,'Expected one active native Key layer at skin initialization')
    local layer=layers[0]
    local listField,carrierField,noteGetter,versionField,stateField,modeField,ownerField,headField
    local startOffsetGetter,endOffsetGetter
    local kind=layer:GetType()
    while kind do
        local fields=kind:GetFields(all)
        for i=0,fields.Length-1 do
            local f=fields[i]
            if f.FieldType.IsGenericType and f.FieldType:GetGenericTypeDefinition().FullName=='System.Collections.Generic.List`1' then
                local rowType=f.FieldType:GetGenericArguments()[0]
                local members=rowType:GetFields(public)
                local rowCarrier,rowGetter,hasObject
                for j=0,members.Length-1 do
                    if members[j].FieldType.FullName=='UnityEngine.GameObject' then hasObject=true end
                    local methods=members[j].FieldType:GetMethods(public)
                    for k=0,methods.Length-1 do
                        if methods[k].Name=='get_NoteObject' and methods[k]:GetParameters().Length==0 then
                            rowCarrier,rowGetter=members[j],methods[k]
                        end
                    end
                end
                if hasObject and rowCarrier then
                    assert(not listField,'Ambiguous original native active list')
                    listField,carrierField,noteGetter=f,rowCarrier,rowGetter
                end
            end
        end
        kind=kind.BaseType
    end
    assert(listField,'Original native active list missing')
    local seen,otherSeen,lastList,lastVersion={},{},nil,nil
    local seenCarrier,otherSeenCarrier,scanCount={},{},0
    local lastCnt,lastHead,lastTail,verTick=nil,nil,nil,0
    local fastCarrierGetter,fastNoteGetter
    NATIVE_NOTE_ADMISSION={frames=0,scans=0,configured=0}
    local function configureFields(note,carrierType)
        if stateField then return end
        local noteType=note:GetType()
        while noteType do
            local fields=noteType:GetFields(all)
            for i=0,fields.Length-1 do
                local f=fields[i]
                if f.FieldType.FullName=='Malody.Scene.Play.Note.PlayNoteHoldRuntime' then
                    assert(not stateField,'Ambiguous native hold state')
                    stateField=f
                    local members=f.FieldType:GetFields(all)
                    for j=0,members.Length-1 do
                        if members[j].Name=='headType' then modeField=members[j] end
                        if members[j].FieldType:Equals(carrierType) then ownerField=members[j] end
                    end
                elseif f.Name=='holdHeadType' then headField=f end
            end
            noteType=noteType.BaseType
        end
        assert(stateField and modeField and ownerField and headField,'Native appearance fields missing')
        if data.native_painter then
            local methods=carrierType:GetMethods(public)
            for i=0,methods.Length-1 do
                local m=methods[i]
                if m:GetParameters().Length==0 then
                    if m.Name=='get_StartOffset' then startOffsetGetter=m end
                    if m.Name=='get_EndOffset' then endOffsetGetter=m end
                end
            end
            assert(startOffsetGetter and endOffsetGetter,'Native painter timing identity missing')
        end
    end
    local desired={}
    local function afterUpdate()
        NATIVE_NOTE_ADMISSION.frames=NATIVE_NOTE_ADMISSION.frames+1
        if data.source_visual_pool and not nativeSourcePoolReady() then return end
        local list=lastList
        if not list then
            list=listField:GetValue(layer)
            if not list then return end
        end
        if not versionField then
            versionField=list:GetType():GetField('_version',CS.System.Enum.Parse(flags,'Instance, NonPublic'))
            assert(versionField,'Original active-list version missing')
        end
        if lastList and data.source_visual_pool then
            local cnt=list.Count
            if cnt==0 and lastCnt==0 then return end
            if cnt>0 and nativeSourcePoolReassertLayerWindow then nativeSourcePoolReassertLayerWindow() end
            if fastCarrierGetter then
                verTick=verTick+1
                local tail=cnt>0 and fastCarrierGetter(list[cnt-1]) or nil
                if cnt==lastCnt and tail==lastTail and (verTick%30)~=0 then
                    return
                end
                local version=versionField:GetValue(list)
                lastCnt=cnt;lastTail=tail
                if version==lastVersion then return end
                lastVersion=version
            else
                local version=versionField:GetValue(list)
                lastCnt=cnt
                if version==lastVersion then return end
                lastVersion=version
            end
        else
            local version=versionField:GetValue(list)
            if lastList and version==lastVersion then return end
            local cnt=list.Count
            local tail=(cnt>0 and fastCarrierGetter) and fastCarrierGetter(list[cnt-1]) or nil
            lastList,lastVersion,lastCnt,lastTail=list,version,cnt,tail
        end
        NATIVE_NOTE_ADMISSION.scans=NATIVE_NOTE_ADMISSION.scans+1
        if data.source_visual_pool and fastCarrierGetter and fastNoteGetter then
            local cnt=list.Count
            scanCount=scanCount+1
            if cnt==0 then
                for k in pairs(seenCarrier) do seenCarrier[k]=nil end
                for k in pairs(seen) do seen[k]=nil end
                return
            end
            if (scanCount%60)~=0 then
                -- Fast incremental tail-first scan: NoteLayer appends newly
                -- admitted carriers at the end of its active list. Stop as soon
                -- as we reach an already-masked carrier userdata.
                for i=cnt-1,0,-1 do
                    local carrier=fastCarrierGetter(list[i])
                    if carrier then
                        if seenCarrier[carrier] then break end
                        local note=fastNoteGetter(carrier)
                        if note and note.gameObject.activeInHierarchy then
                            local id=note:GetInstanceID()
                            local prevCarrier=seen[id]
                            if not (prevCarrier~=nil and (prevCarrier==carrier or carrier:Equals(prevCarrier))) then
                                assert(note:GetType().FullName=='Malody.Scene.Play.Note.PlayNoteKeySkin','Unexpected native note object')
                                nativeSourceMaskOriginal(note)
                            end
                            seen[id]=carrier
                            seenCarrier[carrier]=true
                        end
                    end
                end
                return
            end
            -- Periodic full sweep (1 in 60 version bumps) keeps seen/seenCarrier
            -- bounded and guarantees coverage even for non-tail insertions.
            local curC=otherSeenCarrier
            for k in pairs(curC) do curC[k]=nil end
            local curS=otherSeen
            for k in pairs(curS) do curS[k]=nil end
            for i=0,cnt-1 do
                local carrier=fastCarrierGetter(list[i])
                if carrier then
                    if seenCarrier[carrier] then
                        curC[carrier]=true
                    else
                        local note=fastNoteGetter(carrier)
                        if note and note.gameObject.activeInHierarchy then
                            local id=note:GetInstanceID()
                            local prevCarrier=seen[id]
                            if not (prevCarrier~=nil and (prevCarrier==carrier or carrier:Equals(prevCarrier))) then
                                assert(note:GetType().FullName=='Malody.Scene.Play.Note.PlayNoteKeySkin','Unexpected native note object')
                                nativeSourceMaskOriginal(note)
                            end
                            curS[id]=carrier
                            curC[carrier]=true
                        end
                    end
                end
            end
            otherSeenCarrier=seenCarrier;seenCarrier=curC
            otherSeen=seen;seen=curS
            return
        end
        local current=otherSeen
        for k in pairs(current) do current[k]=nil end
        if beginNativePainter then beginNativePainter() end
        for i=0,list.Count-1 do
            local entry=list[i]
            local carrier
            if fastCarrierGetter then
                carrier=fastCarrierGetter(entry)
            else
                local cname=carrierField.Name
                if cname then
                    local okF,valF=pcall(function() return entry[cname] end)
                    if okF and valF~=nil then
                        fastCarrierGetter=function(e) return e[cname] end
                        carrier=valF
                    end
                end
                if not fastCarrierGetter then
                    fastCarrierGetter=function(e) return carrierField:GetValue(e) end
                    carrier=fastCarrierGetter(entry)
                end
            end
            local note
            if carrier then
                if fastNoteGetter then
                    note=fastNoteGetter(carrier)
                else
                    local ok1,v1=pcall(function() return carrier.NoteObject end)
                    if ok1 and v1~=nil then
                        fastNoteGetter=function(c) return c.NoteObject end
                        note=v1
                    else
                        local ok2,v2=pcall(function() return carrier:get_NoteObject() end)
                        if ok2 and v2~=nil then
                            fastNoteGetter=function(c) return c:get_NoteObject() end
                            note=v2
                        else
                            fastNoteGetter=function(c) return noteGetter:Invoke(c,defaults,nil,empty,nil) end
                            note=fastNoteGetter(carrier)
                        end
                    end
                end
            end
            if note and note.gameObject.activeInHierarchy then
                local id=note:GetInstanceID()
                local prevCarrier=seen[id]
                local sameSeen=prevCarrier~=nil and (prevCarrier==carrier or carrier:Equals(prevCarrier))
                if not sameSeen then
                    assert(note:GetType().FullName=='Malody.Scene.Play.Note.PlayNoteKeySkin','Unexpected native note object')
                end
                current[id]=carrier
                if data.source_visual_pool then
                    if not sameSeen then nativeSourceMaskOriginal(note) end
                    seenCarrier[carrier]=true
                else
                configureFields(note,carrier:GetType())
                local state=stateField:GetValue(note)
                assert(ownerField:GetValue(state):Equals(carrier),'Native visual owner mismatch')
                local lane=math.floor(note.rectNoteRange.anchorMin.x*#modes+.5)+1
                if nativePainterInspect then
                    nativePainterInspect(note,carrier,lane,
                        endOffsetGetter:Invoke(carrier,defaults,nil,empty,nil)>startOffsetGetter:Invoke(carrier,defaults,nil,empty,nil))
                end
                if not sameSeen then
                    local policy=assert(modes[lane],'Native visual lane outside source policy')
                    assert(policy==0 or policy==1,'Unimplemented source head policy')
                    if prepareScale3Admission then prepareScale3Admission(note,carrier,lane) end
                    if not desired[policy] then desired[policy]=CS.System.Enum.Parse(modeField.FieldType,policy==0 and 'None' or 'StopOnHit') end
                    modeField:SetValue(state,desired[policy],defaults,nil,nil)
                    stateField:SetValue(note,state,defaults,nil,nil)
                    headField:SetValue(note,desired[policy],defaults,nil,nil)
                    note:UpdateObject()
                    if finishScale3Admission then finishScale3Admission(note,carrier,lane,layer) end
                    NATIVE_NOTE_ADMISSION.configured=NATIVE_NOTE_ADMISSION.configured+1
                end
                end
            end
        end
        if finishNativePainter then finishNativePainter() end
        otherSeen=seen;seen=current
    end
    admissionUpdate=afterUpdate
end
local function updateNoteAdmission()
    if admissionUpdate then admissionUpdate() end
end
