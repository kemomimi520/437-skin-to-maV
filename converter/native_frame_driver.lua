-- Research-only scheduling through ORIGINAL NotifyVarChanged/OnVarChange.
-- No Lua delegate is registered on an external C# event. A closed native
-- delegate targets the existing SkinScriptRuntime itself; its OnDestroy
-- clears its OWN Lua actions before disposing the environment.
local nativeFrameDriver
local function initNativeFrameDriver(data)
    local U=CS.UnityEngine
    if nativeFrameDriver then
        local old=nativeFrameDriver
        if U.Object.op_Implicit(old.layer) then old.layer.onAfterUpdate:RemoveListener(old.callback) end
        if old.player and U.Object.op_Implicit(old.player) and old.player.onChartLoaded then
            pcall(function() old.player.onChartLoaded:RemoveListener(old.callback) end)
        end
        nativeFrameDriver=nil
    end
    NATIVE_FRAME_DRIVER=nil
    if not data.native_frame_driver then return end
    assert(data.admission_policy,'Native frame driver requires ordinary Key admission')
    xlua.load_assembly('Assembly-CSharp');xlua.load_assembly('UnityEngine.CoreModule')
    local runtimes=U.Object.FindObjectsOfType(typeof(CS.Malody.Scene.Play.Skin.SkinScriptRuntime),true)
    local layers=U.Object.FindObjectsOfType(typeof(CS.Malody.Play.NoteLayer),false)
    local runtime
    for i=0,runtimes.Length-1 do
        if runtimes[i].gameObject.activeInHierarchy then
            assert(not runtime,'Ambiguous active original script runtime');runtime=runtimes[i]
        end
    end
    assert(runtime and layers.Length==1,'Native frame driver requires one runtime and Key layer')
    local layer=layers[0]
    local flags=CS.System.Enum.Parse(typeof(CS.System.Reflection.BindingFlags),'Instance, Public, NonPublic, DeclaredOnly')
    local methods=runtime:GetType():GetMethods(flags)
    local method
    for i=0,methods.Length-1 do
        local m=methods[i]
        if m.Name=='NotifyVarChanged' and m.ReturnType.FullName=='System.Void' and m:GetParameters().Length==0 then
            assert(not method,'Ambiguous original ordinary-script notification');method=m
        end
    end
    assert(method and layer.onAfterUpdate,'Original native script notification missing')
    local callback=CS.System.Delegate.CreateDelegate(typeof(U.Events.UnityAction),runtime,method)
    assert(callback and callback.Target:Equals(runtime) and callback.Method.Name=='NotifyVarChanged' and
        callback.Method.DeclaringType.FullName=='Malody.Scene.Play.Skin.SkinScriptRuntime',
        'Frame callback must target original C# runtime, never a Lua delegate bridge')
    local player
    pcall(function()
        local CP=CS.Malody and CS.Malody.Play and CS.Malody.Play.ChartPlayer
        if CP and typeof(CP)~=nil then
            local players=U.Object.FindObjectsOfType(typeof(CP),false)
            if players and players.Length==1 and players[0].onChartLoaded then
                player=players[0]
                player.onChartLoaded:AddListener(callback)
            end
        end
    end)
    nativeFrameDriver={runtime=runtime,layer=layer,player=player,callback=callback,
        heap_step=data.source_visual_pool and type(collectgarbage)=='function' or false}
    layer.onAfterUpdate:AddListener(callback)
    -- Keep the runtime enabled and leave its scheduler intact. The original
    -- notification invokes its OWN OnVarChange action (+78 in this build),
    -- which OnDestroy clears. No external Lua action survives disposal.
    NATIVE_FRAME_DRIVER={calls=0,last_unity_frame=-1,native_target=1,
        hits=0,inputs=0,note_type_1=0,note_type_2=0,note_type_3=0,note_type_4=0,
        hit_bank_calls=0,hit_bank_found=0,hit_bank_play=0,
        runtime_id=runtime:GetInstanceID(),phase_scope='original-layer-onAfterUpdate'}
end

-- A long chart leaves a large set of live note tables in the skin VM.
-- Waiting for another heapful of transient xLua values can bunch their
-- finalizers into just a few frames. Advance only this Lua state's existing
-- incremental collector. Leave its settings and stopped state alone.
local function stepSkinHeap()
    if collectgarbage('isrunning') then collectgarbage('step',16) end
end
local function beginNativeFrame(fc)
    if not nativeFrameDriver then return end
    local frame=fc~=nil and fc or CS.UnityEngine.Time.frameCount
    if nativeFrameDriver.heap_step and frame~=NATIVE_FRAME_DRIVER.last_unity_frame then
        -- Some clients expose only a subset of the Lua base library.
        local ok=pcall(stepSkinHeap)
        if not ok then nativeFrameDriver.heap_step=false end
    end
    NATIVE_FRAME_DRIVER.calls=NATIVE_FRAME_DRIVER.calls+1
    NATIVE_FRAME_DRIVER.last_unity_frame=frame
end
