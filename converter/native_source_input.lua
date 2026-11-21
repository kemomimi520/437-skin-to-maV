-- Original Key chart/processor readout for SOURCE VISUALS only. No Free API,
-- replacement parser for gameplay, carrier writes, clock or score changes.
-- NativeBindings and the retained 437 clock/scroll/sort readers precede this.
local NativeSourceInput={}
local nativeSourceMethods,nativeSourceFields={},{}
local nativeSourceEmpty,nativeSourceWaitingPlayer,nativeSourcePreloaded
local function resolvePublic(object,name,static)
    local kind=static and object or object:GetType()
    local key=kind.FullName..':'..name..(static and ':static' or '')
    local method=nativeSourceMethods[key]
    if not method then
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),static and 'Public, Static' or 'Public, Instance')
        local methods=kind:GetMethods(flags)
        for i=0,methods.Length-1 do
            local m=methods[i]
            if m.Name==name and m:GetParameters().Length==0 then
                assert(not method,'Ambiguous native source getter '..name);method=m
            end
        end
        nativeSourceMethods[key]=assert(method,'Original source getter missing '..name)
    end
    nativeSourceEmpty=nativeSourceEmpty or CS.System.Array.CreateInstance(typeof(CS.System.Object),0)
    return method
end
local function fastGetter(sample,name)
    local prop=name:match('^get_(.+)$')
    if prop then
        local ok,v=pcall(function() return sample[prop] end)
        if ok and v~=nil then return function(o) return o[prop] end end
    end
    local ok2,v2=pcall(function() return sample[name](sample) end)
    if ok2 and v2~=nil then return function(o) return o[name](o) end end
    local method=resolvePublic(sample,name,false)
    local df=CS.System.Reflection.BindingFlags.Default
    return function(o) return method:Invoke(o,df,nil,nativeSourceEmpty,nil) end
end
local function fastField(sample,rawName)
    local name=NativeBindings.Name(rawName)
    local ok,v=pcall(function() return sample[name] end)
    if ok and v~=nil then return function(o) return o[name] end end
    local kind=sample:GetType();local key=kind.FullName..':'..name
    local field=nativeSourceFields[key]
    if not field then
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Public, Instance')
        field=kind:GetField(name,flags)
        nativeSourceFields[key]=assert(field and field.IsPublic and field,'Original source field missing '..name)
    end
    return function(o) return field:GetValue(o) end
end
local function sourcePublic(object,name,static)
    local method=resolvePublic(object,name,static)
    local target=object
    if static then target=nil end
    return method:Invoke(target,CS.System.Reflection.BindingFlags.Default,nil,nativeSourceEmpty,nil)
end
local function sourceField(object,name)
    name=NativeBindings.Name(name)
    local kind=object:GetType();local key=kind.FullName..':'..name
    local field=nativeSourceFields[key]
    if not field then
        local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Public, Instance')
        field=kind:GetField(name,flags)
        nativeSourceFields[key]=assert(field and field.IsPublic and field,'Original source field missing '..name)
    end
    return field:GetValue(object)
end
local function sourceFraction(timing)
    assert(sourcePublic(timing,'get_IsBeatValid'),'Absolute MC timings need a source timing mapping')
    local beat=sourcePublic(timing,'get_Beat')
    return {sourcePublic(beat,'get_Int'),sourcePublic(beat,'get_Numer'),sourcePublic(beat,'get_Denom')}
end
local function trySourcePath(chart)
    local ok,path=pcall(function()
        local p=sourcePublic(chart,'get_FilePath')
        if not p or p=='' then return nil end
        if not CS.System.IO.Path.IsPathRooted(p) then p=chart:GetAbsFilePath(sourcePublic(chart,'get_FileName')) end
        if p and CS.System.IO.File.Exists(p) then return p end
        return nil
    end)
    return ok and path or nil
end
local function readNativeCarrierInput(chart,list,mods)
    local input,carriers={absolute=true,timepoints={},notes={},effects={}},{}
    local points=sourceField(chart,'bifq')
    if points and points.Count>0 then
        local tp0=points[0]
        local getStart=fastField(tp0,'start')
        local getBeatLen=fastField(tp0,'beatLength')
        local st0=getStart(tp0)
        local getOffset=fastGetter(st0,'get_Offset')
        local getBeatValid=fastGetter(st0,'get_IsBeatValid')
        local getBeat=fastGetter(st0,'get_Beat')
        local getInt,getNumer,getDenom
        for i=0,points.Count-1 do
            local tp=points[i]
            local bl=getBeatLen(tp)
            if type(bl)=='number' and bl>0 and bl<math.huge then
                local st=getStart(tp)
                local off=getOffset(st)
                local beatTbl
                if getBeatValid(st) then
                    local b=getBeat(st)
                    if not getInt then
                        getInt=fastGetter(b,'get_Int');getNumer=fastGetter(b,'get_Numer');getDenom=fastGetter(b,'get_Denom')
                    end
                    beatTbl={getInt(b),getNumer(b),getDenom(b)}
                end
                input.timepoints[#input.timepoints+1]={beat=beatTbl,offset=off,beat_length=bl}
            end
        end
    end
    if #input.timepoints==0 then
        input.timepoints={{beat={0,0,1},offset=0,beat_length=500}}
    end
    local c0=list[0]
    local getRaw=fastField(c0,'bcbb')
    local getLane=fastField(c0,'bcbd')
    local getStartOff=fastGetter(c0,'get_StartOffset')
    local getEndOff=fastGetter(c0,'get_EndOffset')
    local r0=getRaw(c0)
    local getX=fastGetter(r0,'get_X')
    for i=0,list.Count-1 do
        local carrier=list[i]
        local raw=getRaw(carrier)
        local start=getStartOff(carrier)
        local ending=getEndOff(carrier)
        if ending<start then ending=start end
        input.notes[#input.notes+1]={
            nid=i,
            lane=getLane(carrier)+1,
            source_lane=getX(raw)+1,
            source_order=i,
            time=start,
            endtime=ending,
            _carrier_start=start,
        }
        carriers[i]=carrier
    end
    local effects=sourceField(chart,'bifs')
    if effects and effects.Count>0 then
        local ef0=effects[0]
        local getStart=fastField(ef0,'start')
        local getVal=fastField(ef0,'value')
        local getKind=fastField(ef0,'type')
        local st0=getStart(ef0)
        local getOffset=fastGetter(st0,'get_Offset')
        local v0=getVal(ef0)
        local getVt=fastGetter(v0,'get_Type')
        local getDbl
        for i=0,effects.Count-1 do
            local ef=effects[i]
            local kind=CS.System.Convert.ToInt32(getKind(ef))
            if kind==1 then
                local val=getVal(ef)
                local vt=CS.System.Convert.ToInt32(getVt(val))
                if vt==2 or vt==3 or vt==4 then
                    if not getDbl then getDbl=fastGetter(val,'get_Double') end
                    local num=getDbl(val)
                    if type(num)=='number' and num==num and math.abs(num)<math.huge then
                        local off=getOffset(getStart(ef))
                        input.effects[#input.effects+1]={offset=off,type=1,variant_type=vt,value=num}
                    end
                end
            end
        end
    end
    return input,carriers
end
local function buildSourceInput(layer,player,allowPreload)
    if not allowPreload and not sourcePublic(player,'get_IsPlaying') then return nil end
    local processor=sourcePublic(player,'get_Processor')
    if not processor or (processor.Equals and processor:Equals(nil)) then return nil end
    local pType=processor:GetType()
    local pkType=typeof(CS.Malody.Play.ProcessorKey)
    assert(pType.FullName=='Malody.Play.ProcessorKey' or (pkType and pkType.IsAssignableFrom and pkType:IsAssignableFrom(pType)),
        'Source Key visual pool is not mapped for this processor')
    local chart=sourcePublic(processor,'get_ChartToProcess')
    if not chart or (chart.Equals and chart:Equals(nil)) then return nil end
    local list=sourcePublic(processor,'get_ResultNoteList')
    if not list or list.Count<=0 then
        if allowPreload then return nil end
        assert(false,'Source visual note count exceeds source sort range')
    end
    assert(list.Count<=100000,'Source visual note count exceeds source sort range')
    NativeBindings.Select(chart)
    local mods=CS.System.Convert.ToInt32(sourcePublic(processor,'get_UseMod'))
    local format=CS.System.Convert.ToInt32(sourcePublic(chart,'get_Format'))
    local input,carriers
    if format==5 then
        local osuPath=trySourcePath(chart)
        local okOsu=false
        if osuPath and LegacyOsu and LegacyOsu.Parse then
            local okP,parsed,builtCarriers=pcall(function()
                local oInput=LegacyOsu.Parse(CS.System.IO.File.ReadAllText(osuPath))
                assert(#oInput.notes==list.Count,'Source OSU/native note count differs')
                local function identity(lane,start,finish)
                    if mods&49152~=0 then finish=start end
                    return string.format('%d:%.17g:%.17g',lane,start,finish)
                end
                local index=LegacyNoteIdentity.Index(oInput.notes,function(n)return identity(n.lane,n.time,n.endtime)end)
                local c0=list[0]
                local getRaw=fastField(c0,'bcbb')
                local getLane=fastField(c0,'bcbd')
                local getStartOff=fastGetter(c0,'get_StartOffset')
                local getEndOff=fastGetter(c0,'get_EndOffset')
                local getX=fastGetter(getRaw(c0),'get_X')
                local cMap={}
                for i=0,list.Count-1 do
                    local carrier=list[i];local raw=getRaw(carrier)
                    local start=getStartOff(carrier);local ending=getEndOff(carrier)
                    local sourceLane=getX(raw)+1
                    local note=LegacyNoteIdentity.Take(index,identity(sourceLane,start,ending))
                    note.nid=i;note.source_lane=sourceLane;note.lane=getLane(carrier)+1
                    note._carrier_start=start
                    if mods&49152~=0 then
                        note.endtime=ending
                        if ending<=start then note.endbeat=note.beat end
                    end
                    cMap[i]=carrier
                end
                return oInput,cMap
            end)
            if okP and parsed then
                input,carriers=parsed,builtCarriers
                okOsu=true
            end
        end
        if not okOsu then
            input,carriers=readNativeCarrierInput(chart,list,mods)
        end
    elseif format==1 then
        local okMc,mcInput,mcCarriers=pcall(function()
            local res,cMap={timepoints={},notes={},effects={}},{}
            local points=sourceField(chart,'bifq')
            assert(points and points.Count>0,'MC timepoints missing')
            local tp0=points[0]
            local getTpStart=fastField(tp0,'start')
            local getBeatLen=fastField(tp0,'beatLength')
            for i=0,points.Count-1 do
                local tp=points[i]
                res.timepoints[#res.timepoints+1]={beat=sourceFraction(getTpStart(tp)),
                    beat_length=getBeatLen(tp)}
            end
            local c0=list[0]
            local getRaw=fastField(c0,'bcbb')
            local getLane=fastField(c0,'bcbd')
            local getStartOff=fastGetter(c0,'get_StartOffset')
            local r0=getRaw(c0)
            local getX=fastGetter(r0,'get_X')
            local getRawStart=fastField(r0,'start')
            local getRawEnd=fastGetter(r0,'get_EndOrStart')
            local st0=getRawStart(r0)
            local getBeatValid=fastGetter(st0,'get_IsBeatValid')
            local getBeat=fastGetter(st0,'get_Beat')
            local b0=getBeatValid(st0) and getBeat(st0) or nil
            local getInt=b0 and fastGetter(b0,'get_Int') or nil
            local getNumer=b0 and fastGetter(b0,'get_Numer') or nil
            local getDenom=b0 and fastGetter(b0,'get_Denom') or nil
            local function fastFrac(timing)
                assert(getBeatValid(timing),'Absolute MC timings need a source timing mapping')
                local b=getBeat(timing)
                return {getInt(b),getNumer(b),getDenom(b)}
            end
            for i=0,list.Count-1 do
                local carrier=list[i];local raw=getRaw(carrier)
                res.notes[#res.notes+1]={nid=i,lane=getLane(carrier)+1,
                    source_lane=getX(raw)+1,beat=fastFrac(getRawStart(raw)),
                    endbeat=fastFrac(getRawEnd(raw)),_carrier_start=getStartOff(carrier)}
                cMap[i]=carrier
            end
            -- Exact 437 equal-beat order when loose source MC matches; safe
            -- fallback when chart is packed or a Mod (e.g. Less) altered count.
            pcall(sourceLegacyOrder,chart,res.notes,mods,sourcePublic)
            local effects=sourceField(chart,'bifs')
            if effects and effects.Count>0 then
                local ef0=effects[0]
                local getStart=fastField(ef0,'start')
                local getVal=fastField(ef0,'value')
                local getKind=fastField(ef0,'type')
                local v0=getVal(ef0)
                local getVt=fastGetter(v0,'get_Type')
                local getDbl
                for i=0,effects.Count-1 do
                    local effect=effects[i]
                    local timing=getStart(effect)
                    if getBeatValid(timing) then
                        local value=getVal(effect)
                        local kind=CS.System.Convert.ToInt32(getKind(effect))
                        local vt=CS.System.Convert.ToInt32(getVt(value))
                        if (vt==2 or vt==3 or vt==4) and not getDbl then getDbl=fastGetter(value,'get_Double') end
                        local num=(vt==2 or vt==3 or vt==4) and getDbl(value) or nil
                        res.effects[#res.effects+1]={beat=fastFrac(timing),type=kind,
                            variant_type=vt,value=num}
                    end
                end
            end
            return res,cMap
        end)
        if okMc and mcInput then
            input,carriers=mcInput,mcCarriers
        else
            input,carriers=readNativeCarrierInput(chart,list,mods)
        end
    else
        -- Supports SM (4), BMS (3), Quaver (7), VividStasis (8) and any other
        -- Key chart format already processed by Malody V's ProcessorKey.
        input,carriers=readNativeCarrierInput(chart,list,mods)
    end
    -- 4.3.7's Note_SetAlternateTexture is selected by the original note
    -- factory for simultaneous starts.  Keep that source condition beside
    -- the matched note identity so the visual queue can switch tex4 without
    -- touching maV's carrier, judge or score state.
    local starts={}
    for _,note in ipairs(input.notes) do
        local start=note._carrier_start
        if start==nil then
            local carrier=assert(carriers[note.nid],'Source chord carrier missing')
            start=sourcePublic(carrier,'get_StartOffset')
            note._carrier_start=start
        end
        local bucket=starts[start]
        if not bucket then bucket={};starts[start]=bucket end
        bucket[#bucket+1]=note
    end
    for _,bucket in pairs(starts) do
        if #bucket>1 then for _,note in ipairs(bucket) do note.chord=true end end
    end
    input.layer=layer;input.native_mods=mods;input.carriers=carriers;input.clock=NativeBindings.ClockType()
    input.processor=processor;input.chart=chart;input.format=format;input.player=player
    return input
end
local function findWaitingPlayer()
    local player=nativeSourceWaitingPlayer
    if not player or player:Equals(nil) then
        local players=CS.UnityEngine.Object.FindObjectsOfType(typeof(CS.Malody.Play.ChartPlayer),false)
        if not players or players.Length~=1 then return nil end
        player=players[0];nativeSourceWaitingPlayer=player
    end
    return player
end
function NativeSourceInput.Reset()
    nativeSourcePreloaded=nil
    nativeSourceWaitingPlayer=nil
end
function NativeSourceInput.Preload(layer)
    xlua.load_assembly('Assembly-CSharp');xlua.load_assembly('UnityEngine.CoreModule')
    local player=findWaitingPlayer()
    if not player then return nil end
    if nativeSourcePreloaded and nativeSourcePreloaded.player==player and nativeSourcePreloaded.layer==layer then
        return nativeSourcePreloaded
    end
    local ok,res=pcall(buildSourceInput,layer,player,true)
    if ok and res then
        nativeSourcePreloaded=res
        return res
    end
    return nil
end
function NativeSourceInput.Read(layer)
    xlua.load_assembly('Assembly-CSharp');xlua.load_assembly('UnityEngine.CoreModule')
    local player=findWaitingPlayer()
    assert(player,'Source visuals require one original ChartPlayer')
    -- Setup can notify variables at clock zero BEFORE Play establishes the
    -- real prelude. Do not consume any source FIFO entries at that time.
    if not sourcePublic(player,'get_IsPlaying') then return nil end
    if nativeSourcePreloaded and nativeSourcePreloaded.player==player and nativeSourcePreloaded.layer==layer then
        local cached=nativeSourcePreloaded
        nativeSourcePreloaded=nil
        return cached
    end
    return buildSourceInput(layer,player,false)
end
function NativeSourceInput.Bars(input,scroll)
    if input.format==1 and not input.absolute then
        local okBegin,begin=pcall(function() return sourcePublic(sourceField(input.chart,'biff'),'get_BarBegin') end)
        if okBegin and begin~=nil then
            assert(begin>=0 and begin<=4294967295 and begin==math.floor(begin),'Invalid source MC BarBegin')
            if begin>=2147483648 then return {},begin end
        end
    end
    local list=sourcePublic(input.processor,'get_ResultBarList')
    assert(list and list.Count<=100000,'Original Key bar source is unavailable or exceeds the visual bound')
    local bars={}
    if list.Count>0 then
        local b0=list[0]
        local getStartOff=fastGetter(b0,'get_StartOffset')
        local useMcBeat=input.format==1 and not input.absolute and scroll.source_clock~=nil
        local getStartBeat,getInt,getNumer,getDenom
        if useMcBeat then
            getStartBeat=fastGetter(b0,'get_StartBeat')
            local sb0=getStartBeat(b0)
            getInt=fastGetter(sb0,'get_Int');getNumer=fastGetter(sb0,'get_Numer');getDenom=fastGetter(sb0,'get_Denom')
        end
        for i=0,list.Count-1 do
            local carrier=list[i]
            local time=getStartOff(carrier)
            if useMcBeat then
                local beat=getStartBeat(carrier)
                time=LegacyClock.Time(scroll.source_clock,{getInt(beat),getNumer(beat),getDenom(beat)})
            end
            bars[#bars+1]={offset=time,displayY=LegacyScroll.CarrierY(scroll,time)}
        end
    end
    return bars
end
local function resolveCallable(object,name,static,cache,key)
    local cached=cache[key]
    if cached~=nil then return cached,cache[key..'_fn'] end
    local method=resolvePublic(object,name,static)
    local fn
    local ok,del=pcall(function()
        local ftype=CS.System.Func(method.ReturnType)
        return static and CS.System.Delegate.CreateDelegate(typeof(ftype),method)
            or CS.System.Delegate.CreateDelegate(typeof(ftype),object,method)
    end)
    if ok and del then fn=del end
    cache[key]=method
    cache[key..'_fn']=fn or false
    return method,fn or false
end
function NativeSourceInput.Times(input)
    local mc,fc=input._m_chart,input._f_chart
    if not mc then mc,fc=resolveCallable(input.clock,'get_ChartTime',true,input,'_c_chart');input._m_chart=mc;input._f_chart=fc end
    local md,fd=input._m_display,input._f_display
    if not md then md,fd=resolveCallable(input.clock,'get_DisplayTime',true,input,'_c_display');input._m_display=md;input._f_display=fd end
    if fc and fd then return fc(),fd() end
    local df=CS.System.Reflection.BindingFlags.Default
    return (fc and fc() or mc:Invoke(nil,df,nil,nativeSourceEmpty,nil)),
        (fd and fd() or md:Invoke(nil,df,nil,nativeSourceEmpty,nil))
end
function NativeSourceInput.VisualSpeed(input)
    local ms,fs=input._m_speed,input._f_speed
    if not ms then ms,fs=resolveCallable(input.layer,'get_SpeedScale',false,input,'_c_speed');input._m_speed=ms;input._f_speed=fs end
    local raw=fs and fs() or ms:Invoke(input.layer,CS.System.Reflection.BindingFlags.Default,nil,nativeSourceEmpty,nil)
    if raw==input._raw_speed and input._f_speed_val then return input._f_speed_val end
    local speed=scale3float(raw)
    assert(speed>0 and speed<math.huge,'Original native visual speed is invalid')
    input._raw_speed=raw;input._f_speed_val=speed
    return speed
end
NativeSourceInput.Get=sourcePublic
