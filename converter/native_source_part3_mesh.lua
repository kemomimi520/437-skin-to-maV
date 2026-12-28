-- Owned Part3 visuals attached to original Key carriers.  The old head and
-- tail art is submitted through maV's overlap/rearOverlap renderers; the head
-- SpriteRenderer itself is only a transparent native placeholder.
local NativeSourcePart3Mesh={}
do
local function array(kind,n)return CS.System.Array.CreateInstance(typeof(kind),n)end
local function uv4List(count)
    local list=CS.System.Collections.Generic.List(CS.UnityEngine.Vector4)()
    for _=1,count do list:Add(CS.UnityEngine.Vector4(0,0,0,1)) end
    return list
end
local function vector2(v)return CS.UnityEngine.Vector2(v[1],v[2])end
local function blend(a,b,t)
    return CS.UnityEngine.Vector2(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
end

local spriteCornerCache=setmetatable({},{__mode='k'})
local function getSpriteCorners(sprite)
    local cached=spriteCornerCache[sprite]
    if cached then return cached end
    local rawUvs,rawVertices=sprite.uv,sprite.vertices
    assert(rawUvs.Length==4 and rawVertices.Length==4,
        'Projected source sprite requires an untrimmed four-corner Sprite')
    local minX,maxX,minY,maxY=math.huge,-math.huge,math.huge,-math.huge
    for i=0,3 do
        local v=rawVertices[i]
        minX=math.min(minX,v.x);maxX=math.max(maxX,v.x)
        minY=math.min(minY,v.y);maxY=math.max(maxY,v.y)
    end
    assert(maxX>minX and maxY>minY,'Projected source sprite has degenerate geometry')
    local corners={}
    for i=0,3 do
        local v=rawVertices[i];local uv=rawUvs[i]
        local x=math.abs(v.x-minX)<1e-6 and 'left' or math.abs(v.x-maxX)<1e-6 and 'right'
        local y=math.abs(v.y-minY)<1e-6 and 'bottom' or math.abs(v.y-maxY)<1e-6 and 'top'
        assert(x and y and not corners[x..y],'Projected source sprite corner mapping is ambiguous')
        corners[x..y]=uv
    end
    local lb,rb,lt,rt=corners.leftbottom,corners.rightbottom,corners.lefttop,corners.righttop
    cached={lbx=lb.x,lby=lb.y,rbx=rb.x,rby=rb.y,ltx=lt.x,lty=lt.y,rtx=rt.x,rty=rt.y}
    spriteCornerCache[sprite]=cached
    return cached
end

local function sampleSpriteUv(c,tx,ty)
    local bx=c.lbx+(c.rbx-c.lbx)*tx
    local by=c.lby+(c.rby-c.lby)*tx
    local ux=c.ltx+(c.rtx-c.ltx)*tx
    local uy=c.lty+(c.rty-c.lty)*tx
    return CS.UnityEngine.Vector2(bx+(ux-bx)*ty,by+(uy-by)*ty)
end

local function spriteCropUvs(sprite,crop)
    local c=getSpriteCorners(sprite)
    local c1,c2,c3,c4=0,0,1,1
    if crop then c1,c2,c3,c4=crop[1],crop[2],crop[3],crop[4] end
    return {
        sampleSpriteUv(c,c1,c4),
        sampleSpriteUv(c,c3,c4),
        sampleSpriteUv(c,c1,c2),
        sampleSpriteUv(c,c3,c2),
    }
end

local function writeSpriteCropUvs(dst,baseIndex,sprite,crop)
    local c=getSpriteCorners(sprite)
    local c1,c2,c3,c4=crop[1],crop[2],crop[3],crop[4]
    dst[baseIndex]=sampleSpriteUv(c,c1,c4)
    dst[baseIndex+1]=sampleSpriteUv(c,c3,c4)
    dst[baseIndex+2]=sampleSpriteUv(c,c1,c2)
    dst[baseIndex+3]=sampleSpriteUv(c,c3,c2)
end

local sharedMatPool={}
local function acquireSharedMaterial(kind,baseKey,texture,factoryFn)
    local byBase=sharedMatPool[kind]
    if not byBase then byBase={};sharedMatPool[kind]=byBase end
    local bk=baseKey or false
    local byTex=byBase[bk]
    if not byTex then byTex={};byBase[bk]=byTex end
    local tk=texture or false
    local entry=byTex[tk]
    if entry and entry.mat and not (entry.mat.Equals and entry.mat:Equals(nil)) then
        entry.refs=entry.refs+1
        return entry
    end
    local mat=factoryFn()
    if texture then mat:SetTexture('_MainTex',texture) end
    entry={mat=mat,refs=1,kind=kind,bk=bk,tk=tk}
    byTex[tk]=entry
    return entry
end
local function detachSharedMaterial(part,destroyIfZero)
    if part._plain_mat_entry then
        local pe=part._plain_mat_entry
        part._plain_mat_entry=nil
        part._hw_plain_mat=false
        pe.refs=pe.refs-1
        if pe.refs<=0 and destroyIfZero then
            local byBase=sharedMatPool[pe.kind]
            local byTex=byBase and byBase[pe.bk]
            if byTex and byTex[pe.tk]==pe then byTex[pe.tk]=nil end
            if pe.mat and not (pe.mat.Equals and pe.mat:Equals(nil)) then
                CS.UnityEngine.Object.Destroy(pe.mat)
            end
        end
    end
    local entry=part._mat_entry
    if not entry then return false end
    part._mat_entry=nil
    entry.refs=entry.refs-1
    if entry.refs<=0 and destroyIfZero then
        local byBase=sharedMatPool[entry.kind]
        local byTex=byBase and byBase[entry.bk]
        if byTex and byTex[entry.tk]==entry then byTex[entry.tk]=nil end
        if entry.mat and not (entry.mat.Equals and entry.mat:Equals(nil)) then
            CS.UnityEngine.Object.Destroy(entry.mat)
        end
    end
    return true
end
function NativeSourcePart3Mesh.ClearMaterialCache()
    for _,byBase in pairs(sharedMatPool) do
        for _,byTex in pairs(byBase) do
            for tk,entry in pairs(byTex) do
                if entry.refs<=0 then
                    byTex[tk]=nil
                    if entry.mat and not (entry.mat.Equals and entry.mat:Equals(nil)) then
                        CS.UnityEngine.Object.Destroy(entry.mat)
                    end
                end
            end
        end
    end
end

local function makeMesh(row,name,material,sortingLayer,sortingOrder,uvs,parent,matEntry)
    local U=CS.UnityEngine
    local object=U.GameObject(name)
    local tr=object.transform
    object.layer=row.object.layer;tr:SetParent(parent or row.note.rectNoteRange,false)
    tr.localPosition=U.Vector3(0,0,0)
    tr.localRotation=U.Quaternion.identity
    tr.localScale=U.Vector3(1,1,1)
    local filter=object:AddComponent(typeof(U.MeshFilter))
    local renderer=object:AddComponent(typeof(U.MeshRenderer))
    local mesh=U.Mesh();mesh.name=name..'-mesh'
    if mesh.MarkDynamic then mesh:MarkDynamic() end
    filter.sharedMesh=mesh
    renderer.sharedMaterial=material
    renderer.sortingLayerID=sortingLayer;renderer.sortingOrder=sortingOrder
    local count=uvs and #uvs or 4
    assert(count>0 and count%4==0,'Source body topology must contain complete quads')
    local vertices=array(U.Vector3,count);local uv=array(U.Vector2,count);local colors=array(U.Color32,count)
    local indices=array(CS.System.Int32,count/4*6)
    for q=0,count/4-1 do
        for i,index in ipairs({0,1,2,2,1,3}) do indices[q*6+i-1]=q*4+index end
    end
    for i=0,count-1 do
        vertices[i]=U.Vector3(0,0,0)
        uv[i]=uvs and uvs[i+1] or U.Vector2(0,0)
        colors[i]=U.Color32(255,255,255,255)
    end
    -- Unity rejects triangles and UV arrays until a matching vertex count is
    -- present. Install a valid zero-area quad before enabling this renderer;
    -- Update replaces it with projected geometry in the same admission.
    mesh.vertices=vertices
    mesh.triangles=indices
    mesh.uv=uv
    mesh.colors32=colors
    local part={object=object,transform=tr,mesh=mesh,renderer=renderer,material=material,_mat_entry=matEntry,
        texture=matEntry and matEntry.tk or nil,vertices=vertices,uvs=uv,colors=colors,indices=indices,uv_dirty=false,
        _hw_px=0,_hw_py=0,_hw_sx=1,_hw_sy=1}
    if count==4 then
        local u0,u1,u2,u3=uv[0],uv[1],uv[2],uv[3]
        part.uv0x,part.uv0y,part.uv1x,part.uv1y=u0.x,u0.y,u1.x,u1.y
        part.uv2x,part.uv2y,part.uv3x,part.uv3y=u2.x,u2.y,u3.x,u3.y
    end
    return part
end

local cachedTrackFadeBase,cachedTrackFadeSearched
local function findTrackFadeBase(U)
    if cachedTrackFadeBase and not cachedTrackFadeBase:Equals(nil) then
        return cachedTrackFadeBase
    end
    if cachedTrackFadeSearched then return nil end
    cachedTrackFadeSearched=true
    local res=U.Resources
    if res and res.FindObjectsOfTypeAll then
        local mats=res.FindObjectsOfTypeAll(typeof(U.Material))
        for i=0,mats.Length-1 do
            local m=mats[i]
            if m and m.shader and m.shader.name=='Malody/Play/TrackFadeWithW' then
                cachedTrackFadeBase=m
                return m
            end
        end
    end
    return nil
end
function NativeSourcePart3Mesh.Warmup()
    if CS and CS.UnityEngine then
        pcall(findTrackFadeBase,CS.UnityEngine)
    end
end

local function makeSourceMaterial(source,projective)
    local U=CS.UnityEngine
    if not projective then return U.Material(source.sharedMaterial) end
    -- The old ShapeSprite shader divides interpolated UV.xy by UV.w.
    -- Sprites/Default discards w and visibly changes a tapered LN's art.
    -- Clone the shipped TrackFadeWithW material when loaded so Android's
    -- compiled shader keywords (e.g. ETC1_EXTERNAL_ALPHA) are preserved.
    local base=findTrackFadeBase(U)
    local material
    if base then
        material=U.Material(base)
    else
        local shader=assert(U.Shader.Find('Malody/Play/TrackFadeWithW'),'Original projective shader missing')
        material=U.Material(shader)
        if material.EnableKeyword then material:EnableKeyword('ETC1_EXTERNAL_ALPHA') end
    end
    material:SetVector('_WorldOrigin',U.Vector4(0,0,0,0))
    material:SetVector('_WorldDirection',U.Vector4(0,1,0,0))
    material:SetVector('_RangeFade',U.Vector4(-1000000,-999000,999000,1000000))
    material:SetVector('_RangeCutoff',U.Vector4(-1000000,1000000,0,0))
    return material
end

local function acquirePartMaterial(source,projective,texture)
    local kind=projective and 'proj' or 'plain'
    local baseKey=projective and false or (source and source.sharedMaterial or false)
    return acquireSharedMaterial(kind,baseKey,texture,function()
        return makeSourceMaterial(source,projective)
    end)
end

local function resizeQuads(part,count)
    if part.vertices.Length==count then return end
    assert(count>=0 and count%4==0 and count<=65532,'Invalid source tile topology')
    local U=CS.UnityEngine
    part.mesh:Clear()
    part.vertices=array(U.Vector3,count);part.uvs=array(U.Vector2,count)
    part.colors=array(U.Color32,count);part.indices=array(CS.System.Int32,count/4*6)
    if part.weightedUvs then part.weightedUvs=uv4List(count) end
    for i=0,count-1 do
        part.vertices[i]=U.Vector3(0,0,0);part.uvs[i]=U.Vector2(0,0)
        part.colors[i]=U.Color32(255,255,255,255)
    end
    for q=0,count/4-1 do
        for i,index in ipairs({0,1,2,2,1,3}) do part.indices[q*6+i-1]=q*4+index end
    end
    part.mesh.vertices=part.vertices;part.mesh.triangles=part.indices
    part.mesh.uv=part.uvs;part.mesh.colors32=part.colors
    part.uv_dirty=false
    part.uv0x=nil;part.lq0=nil;part.uv_ver=(part.uv_ver or 0)+1
end

local function cachePartUvs(part)
    part.lq0=nil;part.uv_ver=(part.uv_ver or 0)+1
    if part.uvs and part.uvs.Length==4 then
        local u0,u1,u2,u3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
        part.uv0x,part.uv0y,part.uv1x,part.uv1y=u0.x,u0.y,u1.x,u1.y
        part.uv2x,part.uv2y,part.uv3x,part.uv3y=u2.x,u2.y,u3.x,u3.y
    else
        part.uv0x=nil
    end
end

local function bindTexture(state,source,uvs,uvKeySprite,uvKeyCrop,uvKeyFactory)
    local sprite=source.sprite
    assert(sprite,'Projected Part3 source renderer has no Sprite')
    local sourceMaterial=source.sharedMaterial
    local texture=sprite.texture
    local matDiff=state.texture~=texture or (state.sourceMaterial and sourceMaterial and not state.sourceMaterial:Equals(sourceMaterial))
    if matDiff or not state._mat_entry then
        detachSharedMaterial(state,false)
        local entry=acquirePartMaterial(source,state.projective,texture)
        state._mat_entry=entry
        state.material=entry.mat
        state.renderer.sharedMaterial=entry.mat
        state.texture=texture
    end
    state.sourceMaterial=sourceMaterial
    local uvSkip=(uvs==nil)
    if not uvSkip then
        assert(#uvs==state.uvs.Length,'Reused source body has a different topology')
        for i=0,#uvs-1 do state.uvs[i]=uvs[i+1] end
        cachePartUvs(state)
    end
    if state.clipped_mesh then
        state.mesh:Clear()
        state.mesh.vertices=state.vertices
        state.mesh.triangles=state.indices
        state.mesh.colors32=state.colors
        state.clipped_mesh=false
        state.cr=nil;state.raw_r=nil
        uvSkip=false
    end
    if state._hw_plain_mat and not matDiff then
        state.renderer.sharedMaterial=state.material
        state._hw_plain_mat=false
    end
    if not uvSkip then
        state.mesh.uv=state.uvs
        state.uv_dirty=false
        if uvKeySprite~=nil then
            state._uv_sprite=uvKeySprite;state._uv_crop=uvKeyCrop;state._uv_factory=uvKeyFactory
        end
    end
    local lid,ord=source.sortingLayerID,source.sortingOrder
    if state.slid~=lid then state.renderer.sortingLayerID=lid;state.slid=lid end
    if state.sord~=ord then state.renderer.sortingOrder=ord;state.sord=ord end
    if state.last_ren_enabled~=true then state.renderer.enabled=true;state.last_ren_enabled=true end
end

local function sourceSpriteUvs(sprite,crop)
    local values=spriteCropUvs(sprite,crop)
    local result={}
    for i=1,4 do result[i]=values[i] end
    return result
end

-- The overlap/rearOverlap PNGs are padded canvases.  Their crop rectangle
-- already contains the 437 SpriteFrame's source rectangle, including the
-- anchor padding encoded by overlap_image().  Rebuilding a quad from the
-- MUI size applies that anchor and scale a second time and is the source of
-- the large per-skin head/tail size drift.  Resolve the same crop in the
-- loaded Sprite's local vertices, then let maV's native Transform carry the
-- loaded sprite's size, pivot and rotation.
local function bodySpriteUvs(source,recipe)
    local U=CS.UnityEngine
    if recipe.factory~='scale3part3' then
        -- The recipe crop is relative to the emitted PNG, whereas maV may
        -- load that PNG into an atlas. Resolve through the actual Sprite;
        -- sampling 0..1 of its texture reads unrelated atlas entries.
        local uvs=spriteCropUvs(source.sprite,recipe.body_uv)
        if (recipe.factory or 'part3')=='part3' then
            -- ShapeSprite's live vertex order is head, head, tail, tail,
            -- with texture y=1 at the head and y=0 at the tail. Its GL
            -- upload treats PNG row zero as y=0; Unity Sprite UVs treat it
            -- as y=1. Head/tail Sprites use their own corner order, so only
            -- the plain Shape body needs these two rows exchanged. Leaving
            -- them Sprite-ordered moves transparent PNG bottom rows to the
            -- tail, creating a visible gap despite identical geometry/w.
            return {uvs[3],uvs[4],uvs[1],uvs[2]}
        end
        return uvs
    end
    local width,height=recipe.body_texture_width,recipe.body_texture_height
    local plan=scale3Parts(width,height,height,recipe.part)
    local values={}
    for _,i in ipairs({3,1,2}) do
        local cut=plan[i].rect
        if cut[4]>0 then
            -- Sprite_SetRectFixed(1) samples the two texel centres; the
            -- geometry still owns the full cut height, including one-row caps.
            local crop={(cut[1]+.5)/width,(height-cut[2]-cut[4]+.5)/height,
                (cut[1]+cut[3]-.5)/width,(height-cut[2]-.5)/height}
            for _,uv in ipairs(spriteCropUvs(source.sprite,crop)) do values[#values+1]=uv end
        end
    end
    return values
end

local function boundSource(row,source,file,preferImported)
    if (source.sprite and not preferImported) or not NativeSourceSprite or not file then return source end
    local sprite=NativeSourceSprite(file)
    if not sprite or source.sprite==sprite then return source end
    -- Keep the native renderer's sorting/material domain while replacing only
    -- its absent Sprite with the imported old skin asset.
    local bs=row._bs;if not bs then bs={};row._bs=bs end
    local entry=bs[source];if not entry then entry={};bs[source]=entry end
    entry.sprite=sprite
    entry.sharedMaterial=source.sharedMaterial or row.note.body.sharedMaterial
    entry.color=source.color or row.note.body.color or CS.UnityEngine.Color(1,1,1,1)
    entry.sortingLayerID=source.sortingLayerID or row.note.body.sortingLayerID
    entry.sortingOrder=source.sortingOrder or row.note.body.sortingOrder
    entry.enabled=source.enabled
    return entry
end

local function headBinding(row,recipe,hasTail)
    -- Legacy_CreateNoteSprite stores tex4 on the note's alternate texture
    -- slot.  The source-owned head Mesh can switch to that already-loaded
    -- native Sprite whenever the chart has another note at the same start
    -- offset; no gameplay carrier or judge state is replaced.
    if row.chord and recipe.chord_head_uv then
        local alternate=boundSource(row,row.note.head,recipe.chord_head_file,true)
        assert(alternate.sprite,'Projected chord head Sprite missing')
        return alternate,recipe.chord_head_uv,true,recipe.chord_head_trim
    end
    local file=hasTail and recipe.head_file or recipe.tap_head_file
    return boundSource(row,row.note.overlap,file),hasTail and recipe.head_uv or recipe.tap_head_uv,false,hasTail and recipe.head_trim or recipe.tap_head_trim
end

local function trimQuadPoints(points,trim)
    if not (points and trim) then return points end
    local tl,tr,bl,br=points[1],points[2],points[3],points[4]
    local function lerp2(a,b,t) return {a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t} end
    local function sample(u,v) return lerp2(lerp2(bl,br,u),lerp2(tl,tr,u),v) end
    local u0,v0,u1,v1=trim[1],trim[2],trim[3],trim[4]
    return {sample(u0,v1),sample(u1,v1),sample(u0,v0),sample(u1,v0)}
end

local function newState(row,recipe,projectionRoot)
    local U=CS.UnityEngine
    local bodySource=boundSource(row,row.note.body,recipe.body_file)
    local projective=(recipe.factory or 'part3')=='part3'
    local bodySprite=assert(bodySource.sprite,'Projected Part3 body Sprite missing')
    local matEntry=acquirePartMaterial(bodySource,projective,bodySprite.texture)
    local bodyUvs=bodySpriteUvs(bodySource,recipe)
    local body=makeMesh(row,'legacy-source-part3-body',matEntry.mat,
        bodySource.sortingLayerID,bodySource.sortingOrder,bodyUvs,
        recipe.legacy_projected and projectionRoot or nil,matEntry)
    body.projective=projective
    body.sourceMaterial=bodySource.sharedMaterial
    body._uv_sprite=bodySprite;body._uv_crop=recipe.body_uv;body._uv_factory=recipe.factory or 'part3'
    if projective then body.weightedUvs=uv4List(4) end
    return {factory=recipe.factory or 'part3',body=body,object=body.object,mesh=body.mesh,renderer=body.renderer,
        material=body.material,texture=body.texture,vertices=body.vertices,uvs=body.uvs,
        colors=body.colors,indices=body.indices,
        saved={body=bodySource.enabled,head=row.note.head.enabled,overlap=row.note.overlap.enabled,
            rearOverlap=row.note.rearOverlap.enabled,tail=row.note.tail.enabled}}
end

local function createOrBindProjectedRow(row,recipe,state,hasTail,projectionRoot)
    local headSource,headCrop=headBinding(row,recipe,hasTail)
    local headSprite=assert(headSource.sprite,'Projected source head Sprite missing')
    if not state.head then
        local entry=acquirePartMaterial(headSource,false,headSprite.texture)
        state.head=makeMesh(row,'legacy-source-part3-head',entry.mat,
            headSource.sortingLayerID,headSource.sortingOrder,nil,projectionRoot,entry)
        state.head.sourceMaterial=headSource.sharedMaterial
    end
    local headUvs
    if state.head.clipped_mesh or state.head._uv_sprite~=headSprite or state.head._uv_crop~=headCrop then
        headUvs=sourceSpriteUvs(headSprite,headCrop)
    end
    bindTexture(state.head,headSource,headUvs,headSprite,headCrop,'head')
    headSource.enabled=false
    -- The alternate slot is only a texture provider for the owned Mesh. Keep
    -- both original head renderers masked so a chord cannot draw twice.
    row.note.overlap.enabled=false
    if recipe.chord_head_uv or recipe.legacy_projected then row.note.head.enabled=false end
    if recipe.legacy_projected and row.note.tail then row.note.tail.enabled=false end
    row.meshSortedBase=nil

    local tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
    if hasTail then
        assert(tailSource.sprite,'Projected Part3 hold tail Sprite missing')
        if not state.tail then
            local entry=acquirePartMaterial(tailSource,false,tailSource.sprite.texture)
            state.tail=makeMesh(row,'legacy-source-part3-tail',entry.mat,
                tailSource.sortingLayerID,tailSource.sortingOrder,nil,projectionRoot,entry)
            state.tail.sourceMaterial=tailSource.sharedMaterial
        end
        local tailUvs
        if state.tail.clipped_mesh or state.tail._uv_sprite~=tailSource.sprite or state.tail._uv_crop~=recipe.tail_uv then
            tailUvs=sourceSpriteUvs(tailSource.sprite,recipe.tail_uv)
        end
        bindTexture(state.tail,tailSource,tailUvs,tailSource.sprite,recipe.tail_uv,'tail')
        tailSource.enabled=false
    else
        tailSource.enabled=state.saved.rearOverlap
        if state.tail then
            state.tail.draw_visible=false
            if state.tail.last_ren_enabled~=false then state.tail.renderer.enabled=false;state.tail.last_ren_enabled=false end
            if state.tail.last_active~=false then state.tail.object:SetActive(false);state.tail.last_active=false end
        end
    end
end

function NativeSourcePart3Mesh.Ensure(row,recipe,hasTail,projectionRoot)
    local U=CS.UnityEngine
    local existing=row.part3Mesh
    local factory=recipe.factory or 'part3'
    if existing and existing.factory==factory and existing.ensured_carrier==row.carrier and
            existing.ensured_recipe==recipe and existing.ensured_tail==hasTail and
            existing.ensured_chord==row.chord and existing.ensured_root==projectionRoot and
            existing.ensured_proj==recipe.legacy_projected and
            existing.ensured_body_sprite==row.note.body.sprite then
        return existing
    end
    if existing and existing.factory~=factory then
        NativeSourcePart3Mesh.Dispose(row)
    end
    local state=row.part3Mesh or newState(row,recipe,projectionRoot)
    local oldProjectionRoot
    if recipe.legacy_projected and not state.projectionRoot then
        state.projectionRoot=U.GameObject(row.object.name)
        state.projectionRoot.layer=row.object.layer
        state.projRootTransform=state.projectionRoot.transform
        state.projRootTransform:SetParent(projectionRoot,false)
        state.projRootTransform.localPosition=U.Vector3(0,0,0)
        state.projRootTransform.localRotation=U.Quaternion.identity
        state.projRootTransform.localScale=U.Vector3(1,1,1)
        state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
    elseif not recipe.legacy_projected and state.projectionRoot then
        oldProjectionRoot=state.projectionRoot
        state.projectionRoot=nil;state.projRootTransform=nil
    end
    local meshParent=recipe.legacy_projected and (state.projRootTransform or state.projectionRoot.transform) or row.note.rectNoteRange
    assert(meshParent,'Projected source geometry requires the stable Key layer root')
    for _,part in ipairs({state.body,state.head,state.tail}) do
        if part and part.object.transform.parent~=meshParent then
            part.object.transform:SetParent(meshParent,false)
            part.object.transform.localPosition=U.Vector3(0,0,0)
            part.object.transform.localRotation=U.Quaternion.identity
            part.object.transform.localScale=U.Vector3(1,1,1)
            part._hw_parent=nil;part._hw_px=0;part._hw_py=0;part._hw_sx=1;part._hw_sy=1;part._hw_rot=0
        end
    end
    if oldProjectionRoot and not oldProjectionRoot:Equals(nil) then U.Object.Destroy(oldProjectionRoot) end
    local bodySource=boundSource(row,row.note.body,recipe.body_file)
    local bodySprite=bodySource.sprite
    local bodyUvs
    if recipe.factory=='tile3' then
        bodyUvs={}
        for i=0,state.body.uvs.Length-1 do bodyUvs[#bodyUvs+1]=state.body.uvs[i] end
    elseif recipe.factory=='scale3part3' then
        bodyUvs=bodySpriteUvs(bodySource,recipe)
        if #bodyUvs~=state.body.uvs.Length then
            resizeQuads(state.body,#bodyUvs)
            state.vertices,state.uvs,state.colors,state.indices=state.body.vertices,state.body.uvs,
                state.body.colors,state.body.indices
        end
    else
        if state.body.clipped_mesh or state.body._uv_sprite~=bodySprite or state.body._uv_crop~=recipe.body_uv or state.body._uv_factory~=factory then
            bodyUvs=bodySpriteUvs(bodySource,recipe)
        end
    end
    bindTexture(state.body,bodySource,bodyUvs,bodySprite,recipe.body_uv,factory)
    state.material=state.body.material;state.texture=state.body.texture
    bodySource.enabled=false
    createOrBindProjectedRow(row,recipe,state,hasTail,meshParent)
    state.ensured_carrier=row.carrier;state.ensured_recipe=recipe;state.ensured_tail=hasTail
    state.ensured_chord=row.chord;state.ensured_root=projectionRoot;state.ensured_proj=recipe.legacy_projected
    state.ensured_body_sprite=row.note.body.sprite
    state.fast_head_ver=nil;state.fast_head_hold=nil
    state._last_mver=nil;state._last_hr=nil;state._last_tr=nil;state._last_vis=nil;state._last_hold=nil
    row.part3Mesh=state
    return state
end

local function setPartActive(part,visible)
    if part.last_active~=visible then
        part.object:SetActive(visible)
        part.last_active=visible
    end
end

local function applyPartStyle(part,source,sortSource)
    local c=source.color
    local cr,cg,cb,ca=c.r,c.g,c.b,c.a
    if part.raw_r~=cr or part.raw_g~=cg or part.raw_b~=cb or part.raw_a~=ca then
        part.raw_r,part.raw_g,part.raw_b,part.raw_a=cr,cg,cb,ca
        local r=math.floor(cr*255+.5)
        local g=math.floor(cg*255+.5)
        local b=math.floor(cb*255+.5)
        local a=math.floor(ca*255+.5)
        if part.cr~=r or part.cg~=g or part.cb~=b or part.ca~=a then
            local rgba=CS.UnityEngine.Color32(r,g,b,a)
            for i=0,part.colors.Length-1 do part.colors[i]=rgba end
            part.mesh.colors32=part.colors
            part.cr,part.cg,part.cb,part.ca=r,g,b,a
        end
    end
    local ss=sortSource or source
    local lid,ord=ss.sortingLayerID,ss.sortingOrder
    if part.slid~=lid then part.renderer.sortingLayerID=lid;part.slid=lid end
    if part.sord~=ord then part.renderer.sortingOrder=ord;part.sord=ord end
end

local baseTryMapped=NativeSourceGeometry and NativeSourceGeometry.TryProjectMapped
local baseProjMapped=NativeSourceGeometry and NativeSourceGeometry.ProjectMapped
local nextMapperVer=0

local function bakedPlaneMatrix(mapper,plane)
    if not (mapper and mapper.ux and plane and plane.matrix and plane.source_projection) then return nil end
    if NativeSourceGeometry and (NativeSourceGeometry.TryProjectMapped~=baseTryMapped or NativeSourceGeometry.ProjectMapped~=baseProjMapped) then
        return nil
    end
    local T,P=plane.matrix,plane.source_projection
    if #T~=16 or #P~=16 or mapper.w<=0 or mapper.h<=0 then return nil end
    local planes=mapper.planes
    if not planes then planes={};mapper.planes=planes end
    local mat=planes[plane]
    if mat and mat.p1==P[1] and mat.p6==P[6] and mat.t1==T[1] and mat.t15==T[15] then return mat end
    local s=plane.logical_height/720
    local ax=s*(P[1]*T[1]+P[5]*T[2]+P[9]*T[3]+P[13]*T[4])
    local bx=s*(P[1]*T[5]+P[5]*T[6]+P[9]*T[7]+P[13]*T[8])
    local cx0=  P[1]*T[13]+P[5]*T[14]+P[9]*T[15]+P[13]*T[16]
    local ay=s*(P[2]*T[1]+P[6]*T[2]+P[10]*T[3]+P[14]*T[4])
    local by=s*(P[2]*T[5]+P[6]*T[6]+P[10]*T[7]+P[14]*T[8])
    local cy0=  P[2]*T[13]+P[6]*T[14]+P[10]*T[15]+P[14]*T[16]
    local mw0=s*(P[4]*T[1]+P[8]*T[2]+P[12]*T[3]+P[16]*T[4])
    local mw1=s*(P[4]*T[5]+P[8]*T[6]+P[12]*T[7]+P[16]*T[8])
    local mw2=   P[4]*T[13]+P[8]*T[14]+P[12]*T[15]+P[16]*T[16]
    local hw,hh=mapper.w*.5,mapper.h*.5
    local k1x,k2x,k0x=mapper.ux*hw,-mapper.vx*hh,mapper.p0x+mapper.ux*hw+mapper.vx*hh
    local k1y,k2y,k0y=mapper.uy*hw,-mapper.vy*hh,mapper.p0y+mapper.uy*hw+mapper.vy*hh
    local k1z,k2z,k0z=mapper.uz*hw,-mapper.vz*hh,mapper.p0z+mapper.uz*hw+mapper.vz*hh
    mat={
        m00=k0x*mw0+k1x*ax+k2x*ay, m01=k0x*mw1+k1x*bx+k2x*by, m02=k0x*mw2+k1x*cx0+k2x*cy0,
        m10=k0y*mw0+k1y*ax+k2y*ay, m11=k0y*mw1+k1y*bx+k2y*by, m12=k0y*mw2+k1y*cx0+k2y*cy0,
        m20=k0z*mw0+k1z*ax+k2z*ay, m21=k0z*mw1+k1z*bx+k2z*by, m22=k0z*mw2+k1z*cx0+k2z*cy0,
        mw0=mw0, mw1=mw1, mw2=mw2,
        p1=P[1], p6=P[6], t1=T[1], t15=T[15],
    }
    planes[plane]=mat
    return mat
end

local function mapperSame(a,b)
    if not (a and b and a.ux and b.ux) then return false end
    return a.w==b.w and a.h==b.h and math.abs(a.d-b.d)<1e-5
        and math.abs(a.p0x-b.p0x)<=1e-5 and math.abs(a.p0y-b.p0y)<=1e-5 and math.abs(a.p0z-b.p0z)<=1e-5
        and math.abs(a.ux-b.ux)<=1e-6 and math.abs(a.uy-b.uy)<=1e-6 and math.abs(a.uz-b.uz)<=1e-6
        and math.abs(a.vx-b.vx)<=1e-6 and math.abs(a.vy-b.vy)<=1e-6 and math.abs(a.vz-b.vz)<=1e-6
end

local function cachedMapper(noteCamera,projectionRoot,rect,screenRoot,row)
    local invRoot=(projectionRoot and projectionRoot.InverseTransformPoint and projectionRoot) or screenRoot
    local mkey=(rect==invRoot) and 'root_mapper' or 'frame_mapper'
    local time=CS.UnityEngine.Time
    local frame=time and time.frameCount
    local c=NativeSourcePart3Mesh[mkey]
    if c and frame~=nil and c.frame==frame and c.cam==noteCamera and c.root==invRoot then
        if c.rect==rect or (row and row.cached_mat_ver==c.mat_ver and
                row.cached_depth and math.abs(row.cached_depth-c.d)<1e-5) then
            return c.mapper
        end
        local depth=noteCamera:WorldToScreenPoint(rect.position).z
        assert(depth>0,'Native note parent is behind the original note camera')
        if c.w==noteCamera.pixelWidth and c.h==noteCamera.pixelHeight and math.abs(c.d-depth)<1e-5 then
            c.rect=rect
            if row then row.cached_depth=depth;row.cached_mat_ver=c.mat_ver end
            return c.mapper
        end
    end
    local depth=noteCamera:WorldToScreenPoint(rect.position).z
    assert(depth>0,'Native note parent is behind the original note camera')
    local width,height=noteCamera.pixelWidth,noteCamera.pixelHeight
    local mapper
    if NativeSourceGeometry.ScreenToLocalMapper then
        mapper=NativeSourceGeometry.ScreenToLocalMapper(noteCamera,invRoot,depth,width,height)
    else
        local sw=NativeSourceGeometry.ScreenToWorld
        local p0=invRoot:InverseTransformPoint(sw(noteCamera,0,0,depth,width,height))
        local px=invRoot:InverseTransformPoint(sw(noteCamera,width,0,depth,width,height))
        local py=invRoot:InverseTransformPoint(sw(noteCamera,0,height,depth,width,height))
        local p0x,p0y,p0z=p0.x,p0.y,p0.z
        mapper={w=width,h=height,d=depth,p0x=p0x,p0y=p0y,p0z=p0z,
            ux=(px.x-p0x)/width,uy=(px.y-p0y)/width,uz=(px.z-p0z)/width,
            vx=(py.x-p0x)/height,vy=(py.y-p0y)/height,vz=(py.z-p0z)/height}
    end
    if frame~=nil then
        if c and c.cam==noteCamera and c.root==invRoot and mapperSame(c.mapper,mapper) then
            c.frame=frame;c.rect=rect
            if row then row.cached_depth=c.d;row.cached_mat_ver=c.mat_ver end
            return c.mapper
        end
        nextMapperVer=nextMapperVer+1
        local matVer=nextMapperVer
        NativeSourcePart3Mesh[mkey]={frame=frame,cam=noteCamera,root=invRoot,rect=rect,
            w=width,h=height,d=depth,mapper=mapper,has_mats=true,mat_ver=matVer}
        if row then row.cached_depth=depth;row.cached_mat_ver=matVer end
    end
    return mapper
end

local function projectMapped(point,legacyPlane,mapper)
    if NativeSourceGeometry.ProjectMapped then
        return NativeSourceGeometry.ProjectMapped(point,legacyPlane,mapper)
    end
    local screen,cw=NativeSourceGeometry.ProjectLegacy(point,legacyPlane,mapper.w,mapper.h)
    local sx,sy=screen[1],screen[2]
    return mapper.p0x+mapper.ux*sx+mapper.vx*sy,
        mapper.p0y+mapper.uy*sx+mapper.vy*sy,
        mapper.p0z+mapper.uz*sx+mapper.vz*sy,
        cw
end

local function resetProjectionOffset(state)
    if state.last_pos_x~=0 or state.last_pos_y~=0 then
        local tr=state.projRootTransform or state.projectionRoot.transform
        tr.localPosition=CS.UnityEngine.Vector3(0,0,0)
        state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
    end
end

local function tryProjectMapped(point,legacyPlane,mapper,wMin)
    if NativeSourceGeometry.TryProjectMapped then
        return NativeSourceGeometry.TryProjectMapped(point,legacyPlane,mapper,wMin)
    end
    if NativeSourceGeometry.ClipW and NativeSourceGeometry.ClipW(point[1],point[2],legacyPlane)<=(wMin or 0) then
        return nil,nil,nil,0
    end
    local pm=NativeSourceGeometry.ProjectMapped or projectMapped
    local lx,ly,lz,cw=pm(point,legacyPlane,mapper)
    if cw and cw<=(wMin or 0) then return nil,nil,nil,cw end
    return lx,ly,lz,cw
end

local function pointClipW(point,legacyPlane)
    if NativeSourceGeometry.ClipW then
        return NativeSourceGeometry.ClipW(point[1],point[2],legacyPlane)
    end
    local _,w=NativeSourceGeometry.ProjectLegacy(point,legacyPlane,1,1)
    return w
end

local function clipQuadsToWPlane(points,baseUvs,weights,legacyPlane,wMin)
    local outVerts,outIndices={},{}
    for q=0,#points/4-1 do
        local base=q*4
        local corners={}
        local anyFront=false
        for k=1,4 do
            local idx=base+k
            local pt=points[idx]
            local d=pointClipW(pt,legacyPlane)-wMin
            if d>0 then anyFront=true end
            local uv=baseUvs[idx-1]
            local tq=weights and weights[idx] or 1
            corners[k]={x=pt[1],y=pt[2],u=uv.x*tq,v=uv.y*tq,tq=tq,d=d}
        end
        if anyFront then
            for _,tri in ipairs({{1,2,3},{3,2,4}}) do
                local poly={corners[tri[1]],corners[tri[2]],corners[tri[3]]}
                local out={}
                local prev=poly[#poly]
                for _,curr in ipairs(poly) do
                    if (curr.d>=0)~=(prev.d>=0) then
                        local denom=prev.d-curr.d
                        local t=denom~=0 and (prev.d/denom) or 0
                        if t<0 then t=0 elseif t>1 then t=1 end
                        out[#out+1]={
                            x=prev.x+(curr.x-prev.x)*t,
                            y=prev.y+(curr.y-prev.y)*t,
                            u=prev.u+(curr.u-prev.u)*t,
                            v=prev.v+(curr.v-prev.v)*t,
                            tq=prev.tq+(curr.tq-prev.tq)*t,
                            d=0,
                        }
                    end
                    if curr.d>=0 then out[#out+1]=curr end
                    prev=curr
                end
                if #out>=3 then
                    local first=#outVerts
                    for _,v in ipairs(out) do outVerts[#outVerts+1]=v end
                    for i=2,#out-1 do
                        outIndices[#outIndices+1]=first
                        outIndices[#outIndices+1]=first+i-1
                        outIndices[#outIndices+1]=first+i
                    end
                end
            end
        end
    end
    return outVerts,outIndices
end

local function clipMeshBuffer(part,vertCount,idxCount,weighted)
    local U=CS.UnityEngine
    part.clip_bufs=part.clip_bufs or {}
    local mode=weighted and 'W:' or 'P:'
    local key=mode..vertCount..':'..idxCount
    local buf=part.clip_bufs[key]
    if not buf then
        buf={
            vertices=array(U.Vector3,vertCount),
            uvs=not weighted and array(U.Vector2,vertCount) or nil,
            weightedUvs=weighted and uv4List(vertCount) or nil,
            colors=array(U.Color32,vertCount),
            indices=array(CS.System.Int32,idxCount),
        }
        part.clip_bufs[key]=buf
    end
    return buf
end

local function restoreUnclippedMesh(part)
    if not part.clipped_mesh then return end
    part.mesh:Clear()
    part.mesh.vertices=part.vertices
    part.mesh.triangles=part.indices
    part.mesh.uv=part.uvs
    part.mesh.colors32=part.colors
    part.clipped_mesh=false
    part.uv_dirty=false
    part.cr=nil;part.raw_r=nil;part.lq0=nil;part._add96_active=false
end

local function submitProjectedPart(part,source,points,legacyPlane,mapper,weights,sortSource)
    local U=CS.UnityEngine;local V3=U.Vector3
    local wMin=(legacyPlane.clip_depth and legacyPlane.clip_depth.near_w) or 1e-4
    local verts=part.vertices
    local clipWs=weights and part.clip_ws
    if weights and not clipWs then clipWs={};part.clip_ws=clipWs end
    local mat=bakedPlaneMatrix(mapper,legacyPlane)
    local clipped=false
    if mat then
        local m00,m01,m02=mat.m00,mat.m01,mat.m02
        local m10,m11,m12=mat.m10,mat.m11,mat.m12
        local m20,m21,m22=mat.m20,mat.m21,mat.m22
        local mw0,mw1,mw2=mat.mw0,mat.mw1,mat.mw2
        for i,point in ipairs(points) do
            local px,py=point[1],point[2]
            local cw=mw0*px+mw1*py+mw2
            if cw<=wMin then clipped=true;break end
            local inv=1/cw
            verts[i-1]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
            if clipWs then clipWs[i]=cw end
        end
    else
        for i,point in ipairs(points) do
            local lx,ly,lz,cw=tryProjectMapped(point,legacyPlane,mapper,wMin)
            if lx==nil then clipped=true;break end
            verts[i-1]=V3(lx,ly,lz)
            if clipWs then clipWs[i]=cw end
        end
    end
    if not clipped then
        if part.clipped_mesh then restoreUnclippedMesh(part)
        else part.mesh.vertices=verts end
        if weights then
            local wuv=part.weightedUvs
            if #points==4 and wuv.Count==4 and part.uv0x~=nil then
                local rw=clipWs[1];local V4=U.Vector4
                local q0=weights[1]
                local q1=weights[2]*rw/clipWs[2]
                local q2=weights[3]*rw/clipWs[3]
                local q3=weights[4]*rw/clipWs[4]
                wuv[0]=V4(part.uv0x*q0,part.uv0y*q0,0,q0)
                wuv[1]=V4(part.uv1x*q1,part.uv1y*q1,0,q1)
                wuv[2]=V4(part.uv2x*q2,part.uv2y*q2,0,q2)
                wuv[3]=V4(part.uv3x*q3,part.uv3y*q3,0,q3)
            else
                local referenceW
                wuv:Clear()
                for i=1,#points do
                    local clipW=clipWs[i]
                    referenceW=referenceW or clipW
                    local q=weights[i]*referenceW/clipW
                    local uv=part.uvs[i-1]
                    wuv:Add(U.Vector4(uv.x*q,uv.y*q,0,q))
                end
            end
            part.mesh:SetUVs(0,wuv)
        elseif part.uv_dirty then
            part.mesh.uv=part.uvs
            part.uv_dirty=false
        end
        applyPartStyle(part,source,sortSource)
        part.mesh:RecalculateBounds()
        return true
    end
    local outVerts,outIndices=clipQuadsToWPlane(points,part.uvs,weights,legacyPlane,wMin)
    if #outVerts==0 then
        part.draw_visible=false;setPartActive(part,false);return false
    end
    local buf=clipMeshBuffer(part,#outVerts,#outIndices,weights~=nil)
    local c=source.color
    local r=math.floor(c.r*255+.5);local g=math.floor(c.g*255+.5)
    local b=math.floor(c.b*255+.5);local a=math.floor(c.a*255+.5)
    local rgba=U.Color32(r,g,b,a)
    local pm=NativeSourceGeometry.ProjectMapped or projectMapped
    local referenceW
    if buf.weightedUvs then buf.weightedUvs:Clear() end
    for i,v in ipairs(outVerts) do
        local lx,ly,lz,cw=pm({v.x,v.y},legacyPlane,mapper)
        buf.vertices[i-1]=V3(lx,ly,lz)
        buf.colors[i-1]=rgba
        if weights then
            local clipW=cw or pointClipW({v.x,v.y},legacyPlane)
            referenceW=referenceW or clipW
            local scale=referenceW/clipW
            buf.weightedUvs:Add(U.Vector4(v.u*scale,v.v*scale,0,v.tq*scale))
        else
            buf.uvs[i-1]=U.Vector2(v.u,v.v)
        end
    end
    for i,index in ipairs(outIndices) do buf.indices[i-1]=index end
    part.mesh:Clear()
    part.mesh.vertices=buf.vertices
    part.mesh.triangles=buf.indices
    if weights then part.mesh:SetUVs(0,buf.weightedUvs)
    else part.mesh.uv=buf.uvs end
    part.mesh.colors32=buf.colors
    part.clipped_mesh=true
    part.cr=nil;part.raw_r=nil
    local ss=sortSource or source
    local lid,ord=ss.sortingLayerID,ss.sortingOrder
    if part.slid~=lid then part.renderer.sortingLayerID=lid;part.slid=lid end
    if part.sord~=ord then part.renderer.sortingOrder=ord;part.sord=ord end
    part.mesh:RecalculateBounds()
    return true
end

local function submitQuad4Projected(part,source,x0,y0,x1,y1,x2,y2,x3,y3,legacyPlane,mapper,mat,isWeighted,hq,tq,sortSource,skipStyle)
    if not mat then
        return submitProjectedPart(part,source,{{x0,y0},{x1,y1},{x2,y2},{x3,y3}},
            legacyPlane,mapper,isWeighted and {hq,hq,tq,tq} or nil,sortSource)
    end
    local wMin=(legacyPlane.clip_depth and legacyPlane.clip_depth.near_w) or 1e-4
    local mw0,mw1,mw2=mat.mw0,mat.mw1,mat.mw2
    local cw0=mw0*x0+mw1*y0+mw2
    local cw1=mw0*x1+mw1*y1+mw2
    local cw2=mw0*x2+mw1*y2+mw2
    local cw3=mw0*x3+mw1*y3+mw2
    if cw0<=wMin or cw1<=wMin or cw2<=wMin or cw3<=wMin then
        return submitProjectedPart(part,source,{{x0,y0},{x1,y1},{x2,y2},{x3,y3}},
            legacyPlane,mapper,isWeighted and {hq,hq,tq,tq} or nil,sortSource)
    end
    local U=CS.UnityEngine;local V3=U.Vector3
    local m00,m01,m02=mat.m00,mat.m01,mat.m02
    local m10,m11,m12=mat.m10,mat.m11,mat.m12
    local m20,m21,m22=mat.m20,mat.m21,mat.m22
    local inv0,inv1,inv2,inv3=1/cw0,1/cw1,1/cw2,1/cw3
    local verts=part.vertices
    verts[0]=V3((m00*x0+m01*y0+m02)*inv0,(m10*x0+m11*y0+m12)*inv0,(m20*x0+m21*y0+m22)*inv0)
    verts[1]=V3((m00*x1+m01*y1+m02)*inv1,(m10*x1+m11*y1+m12)*inv1,(m20*x1+m21*y1+m22)*inv1)
    verts[2]=V3((m00*x2+m01*y2+m02)*inv2,(m10*x2+m11*y2+m12)*inv2,(m20*x2+m21*y2+m22)*inv2)
    verts[3]=V3((m00*x3+m01*y3+m02)*inv3,(m10*x3+m11*y3+m12)*inv3,(m20*x3+m21*y3+m22)*inv3)
    if part.clipped_mesh then restoreUnclippedMesh(part)
    else part.mesh.vertices=verts end
    if isWeighted then
        local wuv=part.weightedUvs
        if wuv.Count==4 and part.uv0x~=nil then
            local q0=hq
            local q1=hq*(cw0*inv1)
            local q2=tq*(cw0*inv2)
            local q3=tq*(cw0*inv3)
            if part.lq0==nil or math.abs(q0-part.lq0)>1e-6 or math.abs(q1-part.lq1)>1e-6
                    or math.abs(q2-part.lq2)>1e-6 or math.abs(q3-part.lq3)>1e-6 then
                local V4=U.Vector4
                wuv[0]=V4(part.uv0x*q0,part.uv0y*q0,0,q0)
                wuv[1]=V4(part.uv1x*q1,part.uv1y*q1,0,q1)
                wuv[2]=V4(part.uv2x*q2,part.uv2y*q2,0,q2)
                wuv[3]=V4(part.uv3x*q3,part.uv3y*q3,0,q3)
                part.lq0,part.lq1,part.lq2,part.lq3=q0,q1,q2,q3
                part.mesh:SetUVs(0,wuv)
            end
        else
            wuv:Clear()
            local uv0,uv1,uv2,uv3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
            local q0,q1,q2,q3=hq,hq*(cw0*inv1),tq*(cw0*inv2),tq*(cw0*inv3)
            wuv:Add(U.Vector4(uv0.x*q0,uv0.y*q0,0,q0))
            wuv:Add(U.Vector4(uv1.x*q1,uv1.y*q1,0,q1))
            wuv:Add(U.Vector4(uv2.x*q2,uv2.y*q2,0,q2))
            wuv:Add(U.Vector4(uv3.x*q3,uv3.y*q3,0,q3))
            part.lq0=nil
            part.mesh:SetUVs(0,wuv)
        end
    elseif part.uv_dirty then
        part.mesh.uv=part.uvs
        part.uv_dirty=false
    end
    if not skipStyle then
        applyPartStyle(part,source,sortSource)
    end
    part.mesh:RecalculateBounds()
    return true
end

local function updateProjectedPart(row,state,name,source,points,legacyPlane,mapper,visible,sortSource)
    local part=state[name]
    if not part then return end
    if not points then
        part.draw_visible=false;setPartActive(part,false);return
    end
    part.draw_visible=visible~=false
    setPartActive(part,part.draw_visible)
    if not part.draw_visible then return end
    submitProjectedPart(part,source,points,legacyPlane,mapper,nil,sortSource)
end

local function updateLocalPart(row,state,name,source,points,base,anchor,unit,visible)
    local part=state[name]
    if not part then return end
    if not points then
        part.draw_visible=false;setPartActive(part,false)
        if part.last_ren_enabled~=false then part.renderer.enabled=false;part.last_ren_enabled=false end
        return
    end
    part.draw_visible=visible~=false;setPartActive(part,part.draw_visible)
    if part.last_ren_enabled~=part.draw_visible then
        part.renderer.enabled=part.draw_visible;part.last_ren_enabled=part.draw_visible
    end
    if not part.draw_visible then return end
    local V3=CS.UnityEngine.Vector3;local verts=part.vertices
    for i,point in ipairs(points) do
        verts[i-1]=V3(
            base.x+(point[1]-anchor[1])*unit,
            base.y+(point[2]-anchor[2])*unit,0)
    end
    part.mesh.vertices=verts
    applyPartStyle(part,source)
    part.mesh:RecalculateBounds()
end

function NativeSourcePart3Mesh.Displacement(noteCamera,projectionRoot,rect,legacyPlane,dx720,dy720,row)
    local mapper=cachedMapper(noteCamera,projectionRoot,rect,nil,row)
    local dc=mapper._disp_cache
    if not dc then dc={};mapper._disp_cache=dc end
    local byPlane=dc[legacyPlane]
    if not byPlane then byPlane={};dc[legacyPlane]=byPlane end
    local key=tostring(dx720)..'|'..tostring(dy720)
    local cached=byPlane[key]
    if cached then return cached[1],cached[2],cached[3] end
    local pm=NativeSourceGeometry.ProjectMapped or projectMapped
    local x0,y0,z0=pm({0,0},legacyPlane,mapper)
    local x1,y1,z1=pm({dx720,dy720},legacyPlane,mapper)
    local dx,dy,dz=x1-x0,y1-y0,z1-z0
    byPlane[key]={dx,dy,dz}
    return dx,dy,dz
end

function NativeSourcePart3Mesh.UpdateRigid(row,recipe,hasTail,dx,dy,dz)
    local state=row.part3Mesh
    if not (state and state.projectionRoot) then return false end
    local tz=dz or 0
    if state.last_pos_x~=dx or state.last_pos_y~=dy or state.last_pos_z~=tz then
        local tr=state.projRootTransform or state.projectionRoot.transform
        tr.localPosition=CS.UnityEngine.Vector3(dx,dy,tz)
        state.last_pos_x=dx;state.last_pos_y=dy;state.last_pos_z=tz
    end
    local vis=row.visible~=false
    local bodyVis=vis and hasTail
    state.body.draw_visible=bodyVis
    setPartActive(state.body,bodyVis)
    local needStyle=(row.slot_ver==nil) or (row.rigid_style_ver~=row.slot_ver) or (row.rigid_tail~=hasTail)
    if bodyVis and needStyle then applyPartStyle(state.body,row.note.body) end
    if state.head then
        state.head.draw_visible=vis
        setPartActive(state.head,vis)
        if vis and needStyle then
            local headSource,_,isChordHead=headBinding(row,recipe,hasTail)
            applyPartStyle(state.head,headSource,isChordHead and row.note.overlap or nil)
        end
    end
    if state.tail then
        if hasTail then
            state.tail.draw_visible=vis
            setPartActive(state.tail,vis)
            if vis and needStyle then
                local tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
                applyPartStyle(state.tail,tailSource)
            end
        else
            state.tail.draw_visible=false;setPartActive(state.tail,false)
        end
    end
    if vis and row.slot_ver~=nil then
        row.rigid_style_ver=row.slot_ver;row.rigid_tail=hasTail
    end
    return true
end

local function headQuadTrim(cx,cy,w,h,c,s,trim)
    local f=scale3float
    local hw,hh=f(w*.5),f(h*.5)
    if s==0 and c==1 and not trim then
        local lx,rx=f(cx-hw),f(cx+hw)
        local ty,by=f(cy+hh),f(cy-hh)
        return lx,ty,rx,ty,lx,by,rx,by
    end
    local hwc,hws,hhc,hhs=hw*c,hw*s,hh*c,hh*s
    local x0,y0=f(cx-hwc-hhs),f(cy-hws+hhc)
    local x1,y1=f(cx+hwc-hhs),f(cy+hws+hhc)
    local x2,y2=f(cx-hwc+hhs),f(cy-hws-hhc)
    local x3,y3=f(cx+hwc+hhs),f(cy+hws-hhc)
    if trim then
        local u0,v0,u1,v1=trim[1],trim[2],trim[3],trim[4]
        local b0x,b0y=x2+(x3-x2)*u0,y2+(y3-y2)*u0
        local b1x,b1y=x2+(x3-x2)*u1,y2+(y3-y2)*u1
        local t0x,t0y=x0+(x1-x0)*u0,y0+(y1-y0)*u0
        local t1x,t1y=x0+(x1-x0)*u1,y0+(y1-y0)*u1
        x0,y0=b0x+(t0x-b0x)*v1,b0y+(t0y-b0y)*v1
        x1,y1=b1x+(t1x-b1x)*v1,b1y+(t1y-b1y)*v1
        x2,y2=b0x+(t0x-b0x)*v0,b0y+(t0y-b0y)*v0
        x3,y3=b1x+(t1x-b1x)*v0,b1y+(t1y-b1y)*v0
    end
    return x0,y0,x1,y1,x2,y2,x3,y3
end

local function part3RectSize(recipe,ratio,fallback)
    local start=recipe.legacy_size_start;local finish=recipe.legacy_size_end
    if not (start and finish and start[1] and start[2] and finish[1] and finish[2]) then
        return fallback[1],fallback[2]
    end
    local f=scale3float;local t=f(ratio)
    return f(f(finish[1]-start[1])*t+start[1]),f(f(finish[2]-start[2])*t+start[2])
end

function NativeSourcePart3Mesh.UpdateProjectedFast(row,recipe,isHold,headRatio,tailRatio,legacyPlane,noteCamera,projectionRoot)
    local ready=row.fast_ready_ver~=nil and row.fast_ready_ver==row.slot_ver and row.part3Mesh~=nil
    local state=ready and row.part3Mesh or NativeSourcePart3Mesh.Ensure(row,recipe,isHold,projectionRoot)
    if state.body and state.body._hw_plain_mat then
        state.body.renderer.sharedMaterial=state.body.material
        state.body._hw_plain_mat=false
    end
    if state.body and state.body._hw_parent~=nil then
        local U=CS.UnityEngine
        local btr=state.body.transform or state.body.object.transform
        btr:SetParent(state.projRootTransform or state.projectionRoot.transform,false)
        btr.localPosition=U.Vector3(0,0,0);btr.localRotation=U.Quaternion.identity;btr.localScale=U.Vector3(1,1,1)
        state.body._hw_parent=nil;state.body._hw_px=0;state.body._hw_py=0;state.body._hw_sx=1;state.body._hw_sy=1;state.body._hw_rot=0
    end
    if state.projectionRoot then resetProjectionOffset(state) end
    local vis=row.visible~=false
    local bodyVis=vis and isHold
    state.body.draw_visible=bodyVis
    setPartActive(state.body,bodyVis)
    if not vis then
        if state.head then state.head.draw_visible=false;setPartActive(state.head,false) end
        if state.tail then state.tail.draw_visible=false;setPartActive(state.tail,false) end
        state._last_vis=false
        return
    end
    local fm=NativeSourcePart3Mesh.frame_mapper
    local time=CS.UnityEngine.Time
    local frame=time and time.frameCount
    local mapper
    if ready and fm and frame~=nil and fm.frame==frame and fm.has_mats and row.cached_mat_ver==fm.mat_ver
            and fm.cam==noteCamera and fm.root==projectionRoot then
        mapper=fm.mapper
    else
        local screenRoot=state.projRootTransform or state.projectionRoot.transform
        local rRange=row.rectNoteRange;if not rRange then rRange=row.note.rectNoteRange;row.rectNoteRange=rRange end
        mapper=cachedMapper(noteCamera,projectionRoot,rRange,screenRoot,row)
        fm=NativeSourcePart3Mesh.frame_mapper
    end
    if ready and fm and fm.has_mats and state._last_mver==fm.mat_ver and state._last_vis==true
            and state._last_hold==isHold and state._last_hr==headRatio and (not isHold or state._last_tr==tailRatio) then
        return
    end
    local f=scale3float
    local sx,ex,sy,ey=recipe.start_x,recipe.end_x,recipe.start_y,recipe.end_y
    local geom=recipe._geom
    local anchor,rotate=recipe.anchor,recipe.rotate
    if not geom or geom.anchor~=anchor or geom.rotate~=rotate
            or geom.sx~=sx or geom.ex~=ex or geom.sy~=sy or geom.ey~=ey then
        local r=f(-rotate*math.pi/180)
        geom={anchor=anchor,rotate=rotate,sx=sx,ex=ex,sy=sy,ey=ey,
            dx=f(sx-ex),dy=f(sy-ey),
            ax=(anchor%3)*.5,ay=1-math.floor(anchor/3)*.5,
            c=f(math.cos(r)),s=f(math.sin(r))}
        recipe._geom=geom
    end
    local dxSpan,dySpan=geom.dx,geom.dy
    local hx=f(f(dxSpan*headRatio)+ex)
    local hy=f(f(dySpan*headRatio)+ey)
    local fixedHead=row.chord and recipe.chord_head_size or isHold and recipe.head_size or recipe.tap_head_size or recipe.head_size
    local hw,hh=part3RectSize(recipe,headRatio,fixedHead)
    local ax,ay,c,s=geom.ax,geom.ay,geom.c,geom.s
    local ox,oy=f((.5-ax)*hw),f((.5-ay)*hh)
    local hcx,hcy=f(hx+ox*c-oy*s),f(hy+ox*s+oy*c)
    local mat=bakedPlaneMatrix(mapper,legacyPlane)
    local headSource,headSort,headTrim
    if ready then
        headSource,headSort,headTrim=state.fast_head_src,state.fast_head_sort,state.fast_head_trim
    else
        local _,isChordHead
        headSource,_,isChordHead,headTrim=headBinding(row,recipe,isHold)
        headSort=isChordHead and row.note.overlap or nil
        state.fast_head_src,state.fast_head_sort,state.fast_head_trim=headSource,headSort,headTrim
    end
    if isHold then
        local tx=f(f(dxSpan*tailRatio)+ex)
        local ty=f(f(dySpan*tailRatio)+ey)
        local tw,th=part3RectSize(recipe,tailRatio,recipe.tail_size or recipe.head_size)
        local tox,toy=f((.5-ax)*tw),f((.5-ay)*th)
        local tcx,tcy=f(tx+tox*c-toy*s),f(ty+tox*s+toy*c)
        local dx,dy=f(tcx-hcx),f(tcy-hcy)
        local length=math.sqrt(dx*dx+dy*dy)
        local nx,ny=0,-1
        if length>0 then nx,ny=f(dy/length),f(-dx/length) end
        local headEdge,tailEdge=hw,tw
        local axis=recipe.body_axis
        if axis==1 then nx,ny=-1,0
        elseif axis==2 then nx,ny=0,-1;headEdge,tailEdge=hh,th end
        local bx0,by0=f(hcx-nx*headEdge*.5),f(hcy-ny*headEdge*.5)
        local bx1,by1=f(hcx+nx*headEdge*.5),f(hcy+ny*headEdge*.5)
        local bx2,by2=f(tcx-nx*tailEdge*.5),f(tcy-ny*tailEdge*.5)
        local bx3,by3=f(tcx+nx*tailEdge*.5),f(tcy+ny*tailEdge*.5)
        local hq,tq=1,1
        if state.body.projective then
            local lx1,ly1=f(bx0-bx1),f(by0-by1)
            local hl=f(math.sqrt(f(f(lx1*lx1)+f(ly1*ly1))))
            local lx2,ly2=f(bx2-bx3),f(by2-by3)
            local tl=f(math.sqrt(f(f(lx2*lx2)+f(ly2*ly2))))
            if hl<=tl and tl>0 then hq=f(hl/tl)
            elseif hl>0 then tq=f(tl/hl) end
        end
        submitQuad4Projected(state.body,row.note.body,bx0,by0,bx1,by1,bx2,by2,bx3,by3,
            legacyPlane,mapper,mat,state.body.projective,hq,tq,nil,false)
        if state.head then
            state.head.draw_visible=true;setPartActive(state.head,true)
            local hx0,hy0,hx1,hy1,hx2,hy2,hx3,hy3=headQuadTrim(hcx,hcy,hw,hh,c,s,headTrim)
            submitQuad4Projected(state.head,headSource,hx0,hy0,hx1,hy1,hx2,hy2,hx3,hy3,
                legacyPlane,mapper,mat,false,nil,nil,headSort,false)
        end
        if state.tail then
            local tailSource
            if ready then
                tailSource=state.fast_tail_src
            else
                tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
                state.fast_tail_src=tailSource
            end
            state.tail.draw_visible=true;setPartActive(state.tail,true)
            local tx0,ty0,tx1,ty1,tx2,ty2,tx3,ty3=headQuadTrim(tcx,tcy,tw,th,c,s,recipe.tail_trim)
            submitQuad4Projected(state.tail,tailSource,tx0,ty0,tx1,ty1,tx2,ty2,tx3,ty3,
                legacyPlane,mapper,mat,false,nil,nil,nil,false)
        end
    else
        if state.head then
            state.head.draw_visible=true;setPartActive(state.head,true)
            local hx0,hy0,hx1,hy1,hx2,hy2,hx3,hy3=headQuadTrim(hcx,hcy,hw,hh,c,s,headTrim)
            submitQuad4Projected(state.head,headSource,hx0,hy0,hx1,hy1,hx2,hy2,hx3,hy3,
                legacyPlane,mapper,mat,false,nil,nil,headSort,false)
        end
        if state.tail then state.tail.draw_visible=false;setPartActive(state.tail,false) end
    end
    local clippedNow=state.body.clipped_mesh
        or (state.head and state.head.clipped_mesh)
        or (state.tail and state.tail.clipped_mesh)
    if not ready and row.slot_ver~=nil and not clippedNow then
        row.fast_ready_ver=row.slot_ver
    end
    if fm and fm.has_mats and mat and not clippedNow then
        state._last_mver=fm.mat_ver;state._last_vis=true;state._last_hold=isHold
        state._last_hr=headRatio;state._last_tr=tailRatio
    else
        state._last_mver=nil
    end
end

function NativeSourcePart3Mesh.Update(row,recipe,geometry,unit,legacyPlane,noteCamera,projectionRoot)
    assert(not recipe.legacy_projected or legacyPlane,
        'Projected Part3 recipe lost its original KeyUIS plane')
    local state=NativeSourcePart3Mesh.Ensure(row,recipe,geometry.has_tail,projectionRoot)
    if recipe.factory=='tile3' then
        local nVerts=#geometry.vertices
        local prevLen=state.body.vertices.Length
        resizeQuads(state.body,nVerts)
        for _,name in ipairs({'vertices','uvs','colors','indices'}) do state[name]=state.body[name] end
        local crops=geometry.body_crops
        local nCrops=#crops
        local lastCrop=crops[nCrops]
        local lc1=lastCrop and lastCrop[1];local lc2=lastCrop and lastCrop[2]
        local lc3=lastCrop and lastCrop[3];local lc4=lastCrop and lastCrop[4]
        local bodySprite=row.note.body.sprite
        if prevLen~=nVerts or state.body._tile_sprite~=bodySprite or state.body._tile_n~=nCrops
                or state.body._tl1~=lc1 or state.body._tl2~=lc2
                or state.body._tl3~=lc3 or state.body._tl4~=lc4 then
            local index=0
            for _,crop in ipairs(crops) do
                writeSpriteCropUvs(state.uvs,index,bodySprite,crop)
                index=index+4
            end
            assert(index==state.vertices.Length,'Tile3 geometry/UV topology differs')
            state.body._tile_sprite=bodySprite;state.body._tile_n=nCrops
            state.body._tl1,state.body._tl2,state.body._tl3,state.body._tl4=lc1,lc2,lc3,lc4
            state.body.uv_dirty=true
        end
    end
    local U=CS.UnityEngine;local rect=row.note.rectNoteRange
    local screenRoot=recipe.legacy_projected and state.projectionRoot.transform or nil
    local meshParent=recipe.legacy_projected and screenRoot or rect
    assert(meshParent,'Projected source geometry requires the stable Key layer root')
    if state.body and state.body._hw_plain_mat then
        state.body.renderer.sharedMaterial=state.body.material
        state.body._hw_plain_mat=false
    end
    if state.object.transform.parent~=meshParent or state.body._hw_parent~=nil then
        state.object.transform:SetParent(meshParent,false)
        state.object.transform.localPosition=U.Vector3(0,0,0)
        state.object.transform.localRotation=U.Quaternion.identity
        state.object.transform.localScale=U.Vector3(1,1,1)
        state.body._hw_parent=nil;state.body._hw_px=0;state.body._hw_py=0;state.body._hw_sx=1;state.body._hw_sy=1;state.body._hw_rot=0
    end
    if state.projectionRoot then resetProjectionOffset(state) end
    state.body.draw_visible=row.visible~=false and geometry.has_tail
    setPartActive(state.body,state.body.draw_visible)
    if legacyPlane then
        assert(noteCamera and geometry.vertices and #geometry.vertices==state.vertices.Length,
            'Projected legacy body requires source quad and original note camera')
        local mapper=cachedMapper(noteCamera,projectionRoot,rect,screenRoot,row)
        assert(screenRoot,'Projected source geometry requires the stable Key layer root')
        if state.body.draw_visible then
            local weights=state.body.projective and NativeSourceGeometry.BodyUvWeights(geometry.vertices) or nil
            submitProjectedPart(state.body,row.note.body,geometry.vertices,legacyPlane,mapper,weights)
        end
        local headSource,_,isChordHead,headTrim=headBinding(row,recipe,geometry.has_tail)
        local tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
        updateProjectedPart(row,state,'head',headSource,trimQuadPoints(geometry.head_vertices,headTrim),
            legacyPlane,mapper,row.visible,isChordHead and row.note.overlap or nil)
        updateProjectedPart(row,state,'tail',tailSource,trimQuadPoints(geometry.tail_vertices,recipe.tail_trim),
            legacyPlane,mapper,row.visible and geometry.has_tail)
    else
        local head=rect:InverseTransformPoint(row.note.head.transform.position)
        local tail=rect:InverseTransformPoint(row.note.tail.transform.position)
        head.x=head.x+(geometry.head_x-recipe.start_x)*unit
        tail.x=tail.x+(geometry.tail_x-recipe.start_x)*unit
        if recipe.factory=='scale3part3' or recipe.factory=='tile3' then
            updateLocalPart(row,state,'body',row.note.body,geometry.vertices,
                head,{geometry.head_x,geometry.head_y},unit,state.body.draw_visible)
        else
            local points=geometry.points
            local hx,hy=head.x,head.y;local tx,ty=tail.x,tail.y
            local nx,ny=points.normal[1],points.normal[2]
            local hw,tw=points.head_edge*unit,points.tail_edge*unit
            state.vertices[0]=U.Vector3(hx-nx*hw/2,hy-ny*hw/2,0)
            state.vertices[1]=U.Vector3(hx+nx*hw/2,hy+ny*hw/2,0)
            state.vertices[2]=U.Vector3(tx-nx*tw/2,ty-ny*tw/2,0)
            state.vertices[3]=U.Vector3(tx+nx*tw/2,ty+ny*tw/2,0)
        end
        if state.body.draw_visible then
            state.mesh.vertices=state.vertices
            if state.body.projective then
                local weights=NativeSourceGeometry.BodyUvWeights(geometry.vertices)
                state.body.weightedUvs:Clear()
                for i,_ in ipairs(geometry.vertices) do
                    local q=weights[i];local uv=state.body.uvs[i-1]
                    state.body.weightedUvs:Add(U.Vector4(uv.x*q,uv.y*q,0,q))
                end
                state.mesh:SetUVs(0,state.body.weightedUvs)
            else state.mesh.uv=state.uvs end
            applyPartStyle(state.body,row.note.body)
            state.mesh:RecalculateBounds()
        end
        local headSource=headBinding(row,recipe,geometry.has_tail)
        local tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
        updateLocalPart(row,state,'head',headSource,geometry.head_vertices,
            head,{geometry.head_x,geometry.head_y},unit,row.visible)
        updateLocalPart(row,state,'tail',tailSource,geometry.tail_vertices,
            tail,{geometry.tail_x,geometry.tail_y},unit,row.visible and geometry.has_tail)
    end
end

local function disposePart(part)
    if not part then return end
    if not detachSharedMaterial(part,true) then
        if part.material and not part.material:Equals(nil) then CS.UnityEngine.Object.Destroy(part.material) end
    end
    if part.mesh and not part.mesh:Equals(nil) then CS.UnityEngine.Object.Destroy(part.mesh) end
    if part.object and not part.object:Equals(nil) then CS.UnityEngine.Object.Destroy(part.object) end
end

-- A 437 bar is one ordinary Sprite, independent of the LN factory. Reuse
-- only the owned mesh/atlas projection primitives, never a note's state.
local function makeAdditiveMaterial(base)
    local U=CS.UnityEngine
    local m=U.Material(base)
    if base and base.shader and base.shader.name=='Live2D/Live2D PremultipliedAlpha' then
        return m
    end
    pcall(function() m:SetFloat('_Additive',1) end)
    pcall(function() m:SetColor('_Color',U.Color(1,1,1,1)) end)
    if m.EnableKeyword then pcall(function() m:EnableKeyword('BLEND_ADDITIVE') end) end
    return m
end
local function acquireQuadMaterial(additiveMaterial,texture)
    if additiveMaterial then
        return acquireSharedMaterial('add',additiveMaterial,texture,function()
            return makeAdditiveMaterial(additiveMaterial)
        end)
    end
    return acquireSharedMaterial('proj',false,texture,function()
        return makeSourceMaterial({sharedMaterial=nil},true)
    end)
end
local function subdividePlaneQuad(points,uvs,nx,ny)
    local pBL,pBR,pTL,pTR=points[1],points[2],points[3],points[4]
    local u0,u1,u2,u3=uvs[0],uvs[1],uvs[2],uvs[3]
    local outPts,outUvs={},{}
    local function lerpP(a,b,t) return {a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t} end
    local function lerpU(a,b,t) return {x=a.x+(b.x-a.x)*t,y=a.y+(b.y-a.y)*t} end
    local function sampleP(tx,ty) return lerpP(lerpP(pBL,pBR,tx),lerpP(pTL,pTR,tx),ty) end
    local function sampleU(tx,ty) return lerpU(lerpU(u0,u1,tx),lerpU(u2,u3,tx),ty) end
    local idx=0
    for iy=0,ny-1 do
        local ty0,ty1=iy/ny,(iy+1)/ny
        for ix=0,nx-1 do
            local tx0,tx1=ix/nx,(ix+1)/nx
            outPts[#outPts+1]=sampleP(tx0,ty0)
            outPts[#outPts+1]=sampleP(tx1,ty0)
            outPts[#outPts+1]=sampleP(tx0,ty1)
            outPts[#outPts+1]=sampleP(tx1,ty1)
            outUvs[idx]=sampleU(tx0,ty0);idx=idx+1
            outUvs[idx]=sampleU(tx1,ty0);idx=idx+1
            outUvs[idx]=sampleU(tx0,ty1);idx=idx+1
            outUvs[idx]=sampleU(tx1,ty1);idx=idx+1
        end
    end
    return outPts,outUvs
end
local function rawRectUvs(r)
    local V2=CS.UnityEngine.Vector2
    local u0,v0,u1,v1=r.x,r.y,r.x+r.width,r.y+r.height
    return {V2(u0,v1),V2(u1,v1),V2(u0,v0),V2(u1,v0)}
end
local baseTryProjLegacy=NativeSourceGeometry and NativeSourceGeometry.TryProjectLegacy
local baseProjLegacy=NativeSourceGeometry and NativeSourceGeometry.ProjectLegacy
local baseScreenToWorld=NativeSourceGeometry and NativeSourceGeometry.ScreenToWorld

function NativeSourcePart3Mesh.EnsureFrameMapper(camera,root)
    if not (camera and root and camera.projectionMatrix~=nil) then
        local z=camera and camera.WorldToScreenPoint and root and camera:WorldToScreenPoint(root.position).z or 10
        return z,0
    end
    local mapper=cachedMapper(camera,root,root,root)
    local rm=NativeSourcePart3Mesh.root_mapper
    return (mapper and mapper.d) or (rm and rm.d) or 10,(rm and rm.mat_ver) or 0
end

function NativeSourcePart3Mesh.NewSprite(root,name,sprite,order,additiveMaterial)
    local entry=acquireQuadMaterial(additiveMaterial,sprite.texture)
    local part=makeMesh({object=root},name,entry.mat,0,order,sourceSpriteUvs(sprite),root.transform,entry)
    part.renderer.sortingLayerName='Notes'
    part.currentSprite=sprite
    part.currentTexture=sprite.texture
    part.additive=additiveMaterial~=nil
    part._add_base=additiveMaterial
    part.weightedUvs=uv4List(4)
    cachePartUvs(part)
    return part
end
function NativeSourcePart3Mesh.NewRaw(root,name,texture,uvRect,order,additiveMaterial)
    local entry=acquireQuadMaterial(additiveMaterial,texture)
    local part=makeMesh({object=root},name,entry.mat,0,order,rawRectUvs(uvRect),root.transform,entry)
    part.renderer.sortingLayerName='Notes'
    part.currentTexture=texture
    part.additive=additiveMaterial~=nil
    part._add_base=additiveMaterial
    part.weightedUvs=uv4List(4)
    if uvRect then
        part._rx,part._ry,part._rw,part._rh=uvRect.x,uvRect.y,uvRect.width,uvRect.height
    end
    cachePartUvs(part)
    return part
end
function NativeSourcePart3Mesh.SetSprite(part,sprite)
    if not sprite or part.currentSprite==sprite then return end
    part.currentSprite=sprite
    local tex=sprite.texture
    if part.currentTexture~=tex then
        detachSharedMaterial(part,false)
        local entry=acquireQuadMaterial(part._add_base,tex)
        part._mat_entry=entry
        part.material=entry.mat
        part.renderer.sharedMaterial=entry.mat
        part.currentTexture=tex
        part.texture=tex
    end
    local uvs=sourceSpriteUvs(sprite)
    for i=1,4 do part.uvs[i-1]=uvs[i] end
    cachePartUvs(part)
    part.uv_dirty=true
end
function NativeSourcePart3Mesh.SetRaw(part,texture,uvRect)
    if texture and part.currentTexture~=texture then
        detachSharedMaterial(part,false)
        local entry=acquireQuadMaterial(part._add_base,texture)
        part._mat_entry=entry
        part.material=entry.mat
        part.renderer.sharedMaterial=entry.mat
        part.currentTexture=texture
        part.texture=texture
    end
    if uvRect then
        local rx,ry,rw,rh=uvRect.x,uvRect.y,uvRect.width,uvRect.height
        if part._rx~=rx or part._ry~=ry or part._rw~=rw or part._rh~=rh then
            part._rx,part._ry,part._rw,part._rh=rx,ry,rw,rh
            local uvs=rawRectUvs(uvRect)
            for i=1,4 do part.uvs[i-1]=uvs[i] end
            cachePartUvs(part)
        end
    end
end
local function buildAdd96UvList(part,U)
    local V4=U.Vector4
    local list=CS.System.Collections.Generic.List(V4)()
    local u0x,u0y,u1x,u1y=part.uv0x,part.uv0y,part.uv1x,part.uv1y
    local u2x,u2y,u3x,u3y=part.uv2x,part.uv2y,part.uv3x,part.uv3y
    if u0x==nil then
        local u0,u1,u2,u3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
        u0x,u0y,u1x,u1y,u2x,u2y,u3x,u3y=u0.x,u0.y,u1.x,u1.y,u2.x,u2.y,u3.x,u3.y
    end
    for iy=0,5 do
        local ty0,ty1=iy/6,(iy+1)/6
        local ul0x,ul0y=u0x+(u2x-u0x)*ty0,u0y+(u2y-u0y)*ty0
        local ur0x,ur0y=u1x+(u3x-u1x)*ty0,u1y+(u3y-u1y)*ty0
        local ul1x,ul1y=u0x+(u2x-u0x)*ty1,u0y+(u2y-u0y)*ty1
        local ur1x,ur1y=u1x+(u3x-u1x)*ty1,u1y+(u3y-u1y)*ty1
        local udx0,udy0=ur0x-ul0x,ur0y-ul0y
        local udx1,udy1=ur1x-ul1x,ur1y-ul1y
        for ix=0,3 do
            local tx0,tx1=ix*.25,(ix+1)*.25
            list:Add(V4(ul0x+udx0*tx0,ul0y+udy0*tx0,0,1))
            list:Add(V4(ul0x+udx0*tx1,ul0y+udy0*tx1,0,1))
            list:Add(V4(ul1x+udx1*tx0,ul1y+udy1*tx0,0,1))
            list:Add(V4(ul1x+udx1*tx1,ul1y+udy1*tx1,0,1))
        end
    end
    return list
end
local function ensureAdd96Buffer(part)
    local buf=part._add96
    if buf then return buf end
    local U=CS.UnityEngine
    local indices=array(CS.System.Int32,144)
    for q=0,23 do
        local bq=q*6;local vq=q*4
        indices[bq]=vq;indices[bq+1]=vq+1;indices[bq+2]=vq+2
        indices[bq+3]=vq+2;indices[bq+4]=vq+1;indices[bq+5]=vq+3
    end
    buf={
        vertices=array(U.Vector3,96),
        weightedUvs=uv4List(96),
        uv_by_sprite=setmetatable({},{__mode='k'}),
        active_wuv=nil,
        colors=array(U.Color32,96),
        indices=indices,
        uv_ver=-1,
        cr=-1,cg=-1,cb=-1,ca=-1,
    }
    for i=0,95 do
        buf.vertices[i]=U.Vector3(0,0,0)
        buf.colors[i]=U.Color32(255,255,255,255)
    end
    part._add96=buf
    return buf
end
local unitQuadUvs={[0]={x=0,y=0},[1]={x=1,y=0},[2]={x=0,y=1},[3]={x=1,y=1}}
local function resolveClippedUvList(part,buf,U)
    local sp=part.currentSprite
    if sp and part._clip_uv_by_sprite then
        local cached=part._clip_uv_by_sprite[sp]
        if cached then return cached end
    end
    local V4=U.Vector4
    local u0x,u0y,u1x,u1y=part.uv0x,part.uv0y,part.uv1x,part.uv1y
    local u2x,u2y,u3x,u3y=part.uv2x,part.uv2y,part.uv3x,part.uv3y
    if u0x==nil then
        local u0,u1,u2,u3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
        u0x,u0y,u1x,u1y,u2x,u2y,u3x,u3y=u0.x,u0.y,u1.x,u1.y,u2.x,u2.y,u3.x,u3.y
    end
    local stq=part._clip_stq
    local n=part._clip_vcount or 0
    local list
    if sp and part._clip_uv_by_sprite then
        list=CS.System.Collections.Generic.List(V4)()
    else
        list=buf.weightedUvs
        list:Clear()
    end
    local dux0,duy0=u1x-u0x,u1y-u0y
    local dux1,duy1=u3x-u2x,u3y-u2y
    for i=1,n do
        local base=i*3
        local s,t,q=stq[base-2],stq[base-1],stq[base]
        local bx,by=u0x+dux0*s,u0y+duy0*s
        local tx,ty=u2x+dux1*s,u2y+duy1*s
        local u=bx+(tx-bx)*t
        local v=by+(ty-by)*t
        list:Add(V4(u*q,v*q,0,q))
    end
    if sp and part._clip_uv_by_sprite then
        part._clip_uv_by_sprite[sp]=list
    end
    return list
end
local cachedV3,cachedV4,cachedQId,cachedQEuler,cachedHwBounds
local function hwV3()
    if not cachedV3 then cachedV3=CS.UnityEngine.Vector3 end
    return cachedV3
end
local function hwV4()
    if not cachedV4 then cachedV4=CS.UnityEngine.Vector4 end
    return cachedV4
end
local function hwEnsureHugeBounds(part)
    if part._hw_bounds_set then return end
    local U=CS.UnityEngine
    if U and U.Bounds then
        if not cachedHwBounds then
            local V3=hwV3()
            cachedHwBounds=U.Bounds(V3(0,0,0),V3(1e5,1e5,1e5))
        end
        part.mesh.bounds=cachedHwBounds
        part._hw_bounds_set=true
    else
        part.mesh:RecalculateBounds()
    end
end
local function retireLanePlane(hw,lp)
    if not lp.go or (lp.go.Equals and lp.go:Equals(nil)) then return end
    -- Drawables live longer than a projection. Inactive ones may not bind
    -- again this frame. Keep their meshes out of the destroyed hierarchy.
    local tr=lp.tr
    if tr then
        for i=(tr.childCount or 0)-1,0,-1 do
            tr:GetChild(i):SetParent(hw.tr,false)
        end
    end
    CS.UnityEngine.Object.Destroy(lp.go)
end
local function ensureHwPlane(camera,plane,root,fc)
    if not (camera and plane and plane.matrix and plane.source_projection) then return nil end
    local T,P=plane.matrix,plane.source_projection
    if #T~=16 or #P~=16 then return nil end
    local hw=NativeSourcePart3Mesh._hw_plane
    if hw then
        if hw.verified and hw.cam==camera and hw.plane==plane then
            local frame=fc
            if frame==nil then local U=CS.UnityEngine;local time=U and U.Time;frame=time and time.frameCount end
            if frame~=nil and hw.frame==frame then return hw end
            if hw.p1==P[1] and hw.p6==P[6] and hw.t1==T[1] and hw.t6==T[6] and hw.t7==T[7] then
                if frame~=nil and hw.check_frame~=nil and (frame-hw.check_frame)>=0 and (frame-hw.check_frame)<60 then
                    hw.frame=frame
                    return hw
                end
                if hw.go and not (hw.go.Equals and hw.go:Equals(nil)) then
                    local W,H=camera.pixelWidth,camera.pixelHeight
                    if hw.w==W and hw.h==H then
                        hw.frame=frame;hw.check_frame=frame
                        return hw
                    end
                end
            end
        elseif hw.failed and hw.cam==camera and hw.plane==plane and hw.w==camera.pixelWidth and hw.h==camera.pixelHeight and hw.p1==P[1] then
            return nil
        end
    end
    local U=CS.UnityEngine
    if not (U and U.GameObject and U.Vector3 and U.Quaternion and U.Quaternion.Euler) then return nil end
    if not (NativeSourceGeometry and NativeSourceGeometry.ProjectLegacy==baseProjLegacy
            and NativeSourceGeometry.TryProjectLegacy==baseTryProjLegacy
            and NativeSourceGeometry.ScreenToWorld==baseScreenToWorld
            and NativeSourceGeometry.ProjectMapped==baseProjMapped
            and NativeSourceGeometry.TryProjectMapped==baseTryMapped) then
        return nil
    end
    local frame=fc
    if frame==nil then local time=U.Time;frame=time and time.frameCount end
    if not (camera.projectionMatrix~=nil and camera.nearClipPlane~=nil and camera.farClipPlane~=nil
            and camera.transform~=nil and camera.pixelRect~=nil and camera.WorldToScreenPoint~=nil) then
        return nil
    end
    local W,H=camera.pixelWidth,camera.pixelHeight
    if not (W and H and W>0 and H>0) then return nil end
    local vp=camera.pixelRect
    local Q=camera.projectionMatrix
    local near,far=camera.nearClipPlane,camera.farClipPlane
    if not (vp and Q and near and far and near>0 and far>near) then return nil end
    local isPersp=math.abs(Q.m30)<1e-6 and math.abs(Q.m31)<1e-6 and Q.m32<-0.999 and math.abs(Q.m33)<1e-6
        and math.abs(Q.m03)<1e-5 and math.abs(Q.m13)<1e-5
    local isOrtho=math.abs(Q.m30)<1e-6 and math.abs(Q.m31)<1e-6 and math.abs(Q.m32)<1e-6 and math.abs(Q.m33-1)<1e-5
    local okGeom=math.abs(vp.x)<0.01 and math.abs(vp.y)<0.01
        and math.abs(vp.width-W)<0.01 and math.abs(vp.height-H)<0.01
        and (isPersp or isOrtho)
        and math.abs(Q.m01)<1e-6 and math.abs(Q.m10)<1e-6
        and math.abs(Q.m02)<1e-5 and math.abs(Q.m12)<1e-5
        and Q.m00>1e-6 and Q.m11>1e-6
    local s=(plane.logical_height or 600)/720
    local ax=s*(P[1]*T[1]+P[5]*T[2]+P[9]*T[3]+P[13]*T[4])
    local bx=s*(P[1]*T[5]+P[5]*T[6]+P[9]*T[7]+P[13]*T[8])
    local cx0=  P[1]*T[13]+P[5]*T[14]+P[9]*T[15]+P[13]*T[16]
    local ay=s*(P[2]*T[1]+P[6]*T[2]+P[10]*T[3]+P[14]*T[4])
    local by=s*(P[2]*T[5]+P[6]*T[6]+P[10]*T[7]+P[14]*T[8])
    local cy0=  P[2]*T[13]+P[6]*T[14]+P[10]*T[15]+P[14]*T[16]
    local mw0=s*(P[4]*T[1]+P[8]*T[2]+P[12]*T[3]+P[16]*T[4])
    local mw1=s*(P[4]*T[5]+P[8]*T[6]+P[12]*T[7]+P[16]*T[8])
    local mw2=   P[4]*T[13]+P[8]*T[14]+P[12]*T[15]+P[16]*T[16]
    if not (okGeom and math.abs(bx)<1e-6 and math.abs(ay)<1e-6 and math.abs(mw0)<1e-6
            and ax>0 and by>0 and mw2>0 and (isPersp or math.abs(mw1)<1e-7)) then
        NativeSourcePart3Mesh._hw_plane={failed=true,cam=camera,plane=plane,w=W,h=H,p1=P[1]}
        return nil
    end
    local lambda,ox,oy,oz,ux,sy,rx
    if isOrtho then
        local depth=root and root.position and camera:WorldToScreenPoint(root.position).z or ((near+far)*0.1)
        if depth<=near*1.05 or depth>=far*0.95 then depth=math.min(far*0.5,math.max(near*2,10)) end
        lambda=1/mw2
        ox=(cx0*lambda-Q.m03)/Q.m00
        oy=(cy0*lambda-Q.m13)/Q.m11
        oz=depth
        ux=(ax*lambda)/Q.m00
        sy=(by*lambda)/Q.m11
        rx=0
    else
        if math.abs(mw1)<1e-7 then
            local depth=root and root.position and camera:WorldToScreenPoint(root.position).z or ((near+far)*0.1)
            if depth<=near*1.05 or depth>=far*0.95 then depth=math.min(far*0.5,math.max(near*2,10)) end
            lambda=depth/mw2
        else
            local nearW=(plane.clip_depth and plane.clip_depth.near_w) or 1e-4
            local farW=(plane.clip_depth and plane.clip_depth.far_w) or (mw2+math.abs(mw1)*2000)
            local visMinW=(plane.clip_depth and plane.clip_depth.visible_w_min) or nearW
            local topW=mw2+math.max(0,mw1*1800)
            lambda=near/nearW
            if math.max(farW,topW)*lambda>far*0.95 then
                lambda=(near*1.001)/visMinW
                if topW*lambda>far*0.95 then
                    NativeSourcePart3Mesh._hw_plane={failed=true,cam=camera,plane=plane,w=W,h=H,p1=P[1]}
                    return nil
                end
            end
        end
        ox=lambda*cx0/Q.m00
        oy=lambda*cy0/Q.m11
        oz=lambda*mw2
        ux=lambda*ax/Q.m00
        local vy=lambda*by/Q.m11
        local vz=lambda*mw1
        sy=math.sqrt(vy*vy+vz*vz)
        rx=math.atan(vz,vy)*(180/math.pi)
    end
    local go=hw and hw.go
    local reusedGo=go~=nil and not (go.Equals and go:Equals(nil))
    if not reusedGo then
        go=U.GameObject('legacy-hw-plane')
        local layer=root and root.gameObject and root.gameObject.layer or 0
        go.layer=layer
        go.transform:SetParent(camera.transform,false)
    end
    local tr=go.transform
    tr.localPosition=U.Vector3(ox,oy,oz)
    tr.localRotation=U.Quaternion.Euler(rx,0,0)
    tr.localScale=U.Vector3(ux,sy,1)
    local verified=false
    local okVer=pcall(function()
        local testPts={{200,100},{600,100},{400,500}}
        for i=1,3 do
            local px,py=testPts[i][1],testPts[i][2]
            local ex,ey=NativeSourceGeometry.ProjectLegacyXY(px,py,plane,W,H)
            local world=tr:TransformPoint(U.Vector3(px,py,0))
            local sp=camera:WorldToScreenPoint(world)
            local topY=H-sp.y
            if not (sp.z>near and sp.z<far and math.abs(sp.x-ex)<0.05 and math.abs(topY-ey)<0.05) then
                return
            end
        end
        verified=true
    end)
    if not (okVer and verified) then
        if not reusedGo and go and not (go.Equals and go:Equals(nil)) then U.Object.Destroy(go) end
        NativeSourcePart3Mesh._hw_plane={failed=true,cam=camera,plane=plane,w=W,h=H,p1=P[1]}
        return nil
    end
    if hw and hw.lane_planes then
        for _,lp in pairs(hw.lane_planes) do retireLanePlane(hw,lp) end
    end
    if not hw or not hw.verified then
        hw={go=go,tr=tr,groups={},has_groups=false,ver=0}
    end
    hw.cam=camera;hw.plane=plane;hw.w=W;hw.h=H;hw.frame=frame;hw.check_frame=frame
    hw.p1=P[1];hw.p6=P[6];hw.t1=T[1];hw.t6=T[6];hw.t7=T[7]
    hw.near=near;hw.far=far;hw.q00=Q.m00;hw.q11=Q.m11
    hw.ax=ax;hw.cx0=cx0;hw.by=by;hw.cy0=cy0;hw.mw1=mw1;hw.mw2=mw2;hw.lambda=lambda;hw.is_ortho=isOrtho
    -- The verified plane has no X contribution to clip Y or W. Entire
    -- quads below Y + W = 0 or above Y - W = 0 cannot reach the viewport.
    -- Leave two source units of slack for Transform float rounding.
    local wy=isOrtho and 0 or mw1
    hw.bottomY=by+wy>1e-6 and -(cy0+mw2)/(by+wy)-2 or nil
    hw.topY=by-wy>1e-6 and (mw2-cy0)/(by-wy)+2 or nil
    hw.lane_planes={}
    hw.groups_by_recipe={}
    hw.verified=true;hw.failed=false;hw.ver=(hw.ver or 0)+1
    NativeSourcePart3Mesh._hw_plane=hw
    return hw
end

function NativeSourcePart3Mesh.EnsureHwPlane(camera,plane,root,fc)
    return ensureHwPlane(camera,plane,root,fc)
end

function NativeSourcePart3Mesh.ClearHwPlane()
    local hw=NativeSourcePart3Mesh._hw_plane
    if hw and hw.lane_planes then
        for _,lp in pairs(hw.lane_planes) do
            if lp.go and not (lp.go.Equals and lp.go:Equals(nil)) then
                CS.UnityEngine.Object.Destroy(lp.go)
            end
        end
    end
    if hw and hw.go and not (hw.go.Equals and hw.go:Equals(nil)) then
        CS.UnityEngine.Object.Destroy(hw.go)
    end
    NativeSourcePart3Mesh._hw_plane=nil
    cachedV3=nil;cachedV4=nil;cachedQId=nil;cachedQEuler=nil;cachedHwBounds=nil
end

local function ensureHwGroup(hw,dx,dy,current,distance,recipe)
    local byRec=hw.groups_by_recipe
    if recipe and byRec then
        local g=byRec[recipe]
        if g and g.dx==dx and g.dy==dy then return g end
    end
    local key=(recipe and recipe._hw_gkey_dx==dx and recipe._hw_gkey_dy==dy and recipe._hw_gkey)
    if not key then
        key=tostring(dx)..'|'..tostring(dy)
        if recipe then recipe._hw_gkey=key;recipe._hw_gkey_dx=dx;recipe._hw_gkey_dy=dy end
    end
    local group=hw.groups[key]
    if not group then
        local U=CS.UnityEngine
        local go=U.GameObject('legacy-hw-group-'..key)
        go.layer=hw.go.layer
        local tr=go.transform
        tr:SetParent(hw.tr,false)
        tr.localPosition=U.Vector3(0,0,0)
        tr.localRotation=U.Quaternion.identity
        tr.localScale=U.Vector3(1,1,1)
        group={go=go,tr=tr,dx=dx,dy=dy,originY=current,dist=distance,epoch=1,lx=0,ly=0}
        hw.groups[key]=group
        hw.has_groups=true
    end
    if recipe and byRec then byRec[recipe]=group end
    return group
end

function NativeSourcePart3Mesh.UpdateHwGroups(hw,current,distance)
    if not (hw and hw.verified and hw.has_groups) then return end
    local V3=hwV3()
    for _,group in pairs(hw.groups) do
        if group.dist~=distance or math.abs(current-group.originY)>distance*16 then
            group.originY=current;group.dist=distance;group.epoch=group.epoch+1
            if group.lx~=0 or group.ly~=0 then
                local v=group._v3_pos
                if not v then v=V3(0,0,0);group._v3_pos=v else v.x=0;v.y=0 end
                group.tr.localPosition=v
                group.lx=0;group.ly=0
            end
        else
            local t=-(current-group.originY)/distance
            local lx,ly=group.dx*t,group.dy*t
            if group.lx~=lx or group.ly~=ly then
                local v=group._v3_pos
                if not v then v=V3(lx,ly,0);group._v3_pos=v
                else
                    if group.lx~=lx then v.x=lx end
                    if group.ly~=ly then v.y=ly end
                end
                group.tr.localPosition=v
                group.lx=lx;group.ly=ly
            end
        end
    end
end

local function ensureHwLanePlane(hw,recipe)
    if not (hw and hw.verified and not hw.is_ortho and hw.lane_planes and recipe
            and recipe.body_axis==1 and recipe.anchor==4 and (recipe.rotate or 0)==0) then
        return nil
    end
    local ex,sx,ey,sy=recipe.end_x,recipe.start_x,recipe.end_y,recipe.start_y
    if not (ex and sx and ey and sy) then return nil end
    local ls,le=recipe.legacy_size_start,recipe.legacy_size_end
    local w0,w1
    if ls and le and ls[1] and le[1] then
        w0,w1=ls[1],le[1]
    else
        w0=(recipe.head_size and recipe.head_size[1]) or 0
        w1=w0
    end
    local lp=hw.lane_planes[recipe]
    if lp and lp.sx==sx and lp.ex==ex and lp.sy==sy and lp.ey==ey and lp.w0==w0 and lp.w1==w1 then
        return lp.verified and lp or nil
    end
    local U=CS.UnityEngine
    if lp then retireLanePlane(hw,lp) end
    if not (w0>1e-4 and w1>1e-4) then
        hw.lane_planes[recipe]={failed=true,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1}
        return nil
    end
    local dx,dy=sx-ex,sy-ey
    local alpha=(w1-w0)/w0
    local ax,cx0,by,cy0,mw1,mw2=hw.ax,hw.cx0,hw.by,hw.cy0,hw.mw1,hw.mw2
    local q00,q11,near,far=hw.q00,hw.q11,hw.near,hw.far
    local c0x,c0y,c0w=cx0+ax*ex,cy0+by*ey,mw2+mw1*ey
    local d1x,d1y,d1w=ax*dx-alpha*c0x,by*dy-alpha*c0y,mw1*dy-alpha*c0w
    local c1w=mw2+mw1*sy
    local denom1=1+alpha
    if denom1<=0.05 or c0w<=0 or c1w<=0 then
        hw.lane_planes[recipe]={failed=true,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1}
        return nil
    end
    local c1wt=c1w/denom1
    local lam=hw.lambda
    local maxCw=math.max(c0w,c1wt)
    local minCw=math.min(c0w,c1wt)
    if maxCw*lam>far*0.85 then lam=(far*0.6)/maxCw end
    if minCw*lam<=near*1.1 or maxCw*lam>=far*0.95 then
        hw.lane_planes[recipe]={failed=true,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1}
        return nil
    end
    local ox,oy,oz=lam*c0x/q00,lam*c0y/q11,lam*c0w
    local ux=lam*ax*w0/q00
    local vx,vy,vz=lam*d1x/q00,lam*d1y/q11,lam*d1w
    local syL=math.sqrt(vy*vy+vz*vz)
    if ux<=1e-6 or syL<=1e-6 then
        hw.lane_planes[recipe]={failed=true,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1}
        return nil
    end
    local rx=math.atan(vz,vy)*(180/math.pi)
    local aa,bb,ab=ux*ux,vx*vx+syL*syL,ux*vx
    local phi=0.5*math.atan(2*ab,aa-bb)
    local disc=math.sqrt((aa-bb)*(aa-bb)+4*ab*ab)
    local s1=math.sqrt(0.5*(aa+bb+disc))
    local s2=(ux*syL)/s1
    local cp,sp=math.cos(phi),math.sin(phi)
    local theta=math.atan(syL*sp/s1,(ux*cp+vx*sp)/s1)
    local degOut=theta*(180/math.pi)
    local degIn=-phi*(180/math.pi)
    local V3=hwV3()
    if not cachedQId then cachedQId=U.Quaternion.identity;cachedQEuler=U.Quaternion.Euler end
    local layer=hw.go.layer
    local goBase=U.GameObject('legacy-hw-lane');goBase.layer=layer
    local trBase=goBase.transform
    trBase:SetParent(hw.cam.transform,false)
    trBase.localPosition=V3(ox,oy,oz)
    trBase.localRotation=cachedQEuler(rx,0,0)
    trBase.localScale=V3(1,1,1)
    local goOut=U.GameObject('legacy-hw-lane-out');goOut.layer=layer
    local trOut=goOut.transform
    trOut:SetParent(trBase,false)
    trOut.localPosition=V3(0,0,0)
    trOut.localRotation=cachedQEuler(0,0,degOut)
    trOut.localScale=V3(1,1,1)
    local goScale=U.GameObject('legacy-hw-lane-scale');goScale.layer=layer
    local trScale=goScale.transform
    trScale:SetParent(trOut,false)
    trScale.localPosition=V3(0,0,0)
    trScale.localRotation=cachedQId
    trScale.localScale=V3(s1,s2,1)
    local goIn=U.GameObject('legacy-hw-lane-in');goIn.layer=layer
    local trIn=goIn.transform
    trIn:SetParent(trScale,false)
    trIn.localPosition=V3(0,0,0)
    trIn.localRotation=cachedQEuler(0,0,degIn)
    trIn.localScale=V3(1,1,1)
    local verified=false
    local dw=w1-w0
    local W,H=hw.w,hw.h
    local okVer=pcall(function()
        local testPts={{-0.5,0},{0.5,0},{-0.5,0.8},{0.5,0.8}}
        for i=1,4 do
            local u,r=testPts[i][1],testPts[i][2]
            local t=r/(1+alpha*r)
            local px=ex+dx*r+u*(w0+dw*r)
            local py=ey+dy*r
            local exS,eyS=NativeSourceGeometry.ProjectLegacyXY(px,py,hw.plane,W,H)
            local world=trIn:TransformPoint(V3(u,t,0))
            local sp2=hw.cam:WorldToScreenPoint(world)
            local topY=H-sp2.y
            if not (sp2.z>near and sp2.z<far and math.abs(sp2.x-exS)<0.05 and math.abs(topY-eyS)<0.05) then
                return
            end
        end
        verified=true
    end)
    if not (okVer and verified) then
        if goBase and not (goBase.Equals and goBase:Equals(nil)) then U.Object.Destroy(goBase) end
        hw.lane_planes[recipe]={failed=true,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1}
        return nil
    end
    lp={verified=true,go=goBase,tr=trIn,sx=sx,ex=ex,sy=sy,ey=ey,w0=w0,w1=w1,
        alpha=alpha,oz=oz,vz=vz,zMin=near*1.05,zMax=far*0.95}
    hw.lane_planes[recipe]=lp
    return lp
end

local function hwEnsureUnitBodyQuad(part,flipX)
    local mode=flipX and 'unit_flip' or 'unit'
    if part._hw_mode==mode and not part.clipped_mesh then return end
    local V3=hwV3()
    local verts=part.vertices
    if flipX then
        verts[0]=V3(0.5,0,0)
        verts[1]=V3(-0.5,0,0)
        verts[2]=V3(0.5,1,0)
        verts[3]=V3(-0.5,1,0)
    else
        verts[0]=V3(-0.5,0,0)
        verts[1]=V3(0.5,0,0)
        verts[2]=V3(-0.5,1,0)
        verts[3]=V3(0.5,1,0)
    end
    if part.clipped_mesh then restoreUnclippedMesh(part)
    else part.mesh.vertices=verts end
    hwEnsureHugeBounds(part)
    part._hw_mode=mode
    part._hw_qkey=nil
end

local function hwEnsureCenteredQuad(part,w,h,rotate,trim,bakeSize)
    local t0=trim and trim[1] or 0;local t1=trim and trim[2] or 0
    local t2=trim and trim[3] or 1;local t3=trim and trim[4] or 1
    local V3=hwV3()
    local tr=part.transform or part.object.transform
    if bakeSize then
        if not (part._hw_mode=='baked_center' and not part.clipped_mesh
                and part._hw_bw==w and part._hw_bh==h
                and part._hw_t0==t0 and part._hw_t1==t1 and part._hw_t2==t2 and part._hw_t3==t3) then
            local verts=part.vertices
            local x0,x1=(t0-0.5)*w,(t2-0.5)*w
            local y0,y1=(t1-0.5)*h,(t3-0.5)*h
            verts[0]=V3(x0,y1,0)
            verts[1]=V3(x1,y1,0)
            verts[2]=V3(x0,y0,0)
            verts[3]=V3(x1,y0,0)
            if part.clipped_mesh then restoreUnclippedMesh(part)
            else part.mesh.vertices=verts end
            if part.uv_dirty then part.mesh.uv=part.uvs;part.uv_dirty=false end
            hwEnsureHugeBounds(part)
            part._hw_mode='baked_center'
            part._hw_bw=w;part._hw_bh=h
            part._hw_t0=t0;part._hw_t1=t1;part._hw_t2=t2;part._hw_t3=t3
        end
        if part._hw_sx~=1 or part._hw_sy~=1 then
            local sv=part._v3_scale
            if not sv then sv=V3(1,1,1);part._v3_scale=sv
            else sv.x=1;sv.y=1 end
            tr.localScale=sv
            part._hw_sx=1;part._hw_sy=1
        end
    else
        if not (part._hw_mode=='unit_center' and not part.clipped_mesh
                and part._hw_t0==t0 and part._hw_t1==t1 and part._hw_t2==t2 and part._hw_t3==t3) then
            local verts=part.vertices
            verts[0]=V3(t0-0.5,t3-0.5,0)
            verts[1]=V3(t2-0.5,t3-0.5,0)
            verts[2]=V3(t0-0.5,t1-0.5,0)
            verts[3]=V3(t2-0.5,t1-0.5,0)
            if part.clipped_mesh then restoreUnclippedMesh(part)
            else part.mesh.vertices=verts end
            if part.uv_dirty then part.mesh.uv=part.uvs;part.uv_dirty=false end
            hwEnsureHugeBounds(part)
            part._hw_mode='unit_center'
            part._hw_t0=t0;part._hw_t1=t1;part._hw_t2=t2;part._hw_t3=t3
        end
        if part._hw_sx~=w or part._hw_sy~=h then
            local sv=part._v3_scale
            if not sv then
                sv=V3(w,h,1);part._v3_scale=sv
            else
                if part._hw_sx~=w then sv.x=w end
                if part._hw_sy~=h then sv.y=h end
            end
            tr.localScale=sv
            part._hw_sx=w;part._hw_sy=h
        end
    end
    local rot=rotate or 0
    if (part._hw_rot or 0)~=rot then
        if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
        tr.localRotation=(rot==0) and cachedQId or cachedQEuler(0,0,-rot)
        part._hw_rot=rot
    end
end

local function hwSyncBodyWeightedUv(part,hq,tq)
    if not part.projective then
        if part.uv_dirty then part.mesh.uv=part.uvs;part.uv_dirty=false end
        return
    end
    local uver=part.uv_ver or 0
    if hq==1 and tq==1 and part.sourceMaterial~=nil then
        if not part._hw_plain_mat then
            local pe=part._plain_mat_entry
            if not pe or pe.tk~=part.texture or pe.bk~=part.sourceMaterial then
                if pe then
                    pe.refs=pe.refs-1
                    part._plain_mat_entry=nil
                end
                pe=acquirePartMaterial({sharedMaterial=part.sourceMaterial},false,part.texture)
                part._plain_mat_entry=pe
            end
            part.renderer.sharedMaterial=pe.mat
            part._hw_plain_mat=true
        end
        if part.uv_dirty or part._hw_wuv_used then
            part.mesh.uv=part.uvs
            part.uv_dirty=false
            part._hw_wuv_used=false
        end
        part._hw_wuv_ver=uver;part._hw_hq=1;part._hw_tq=1
        return
    end
    if part._hw_plain_mat then
        part.renderer.sharedMaterial=part.material
        part._hw_plain_mat=false
    end
    if part._hw_wuv_ver==uver and part._hw_hq~=nil and part._hw_tq~=nil
            and math.abs(part._hw_hq-hq)<2e-4 and math.abs(part._hw_tq-tq)<2e-4 then
        return
    end
    local wuv=part.weightedUvs
    local V4=hwV4()
    if wuv.Count==4 and part.uv0x~=nil then
        local w0,w1,w2,w3=part._v4_w0,part._v4_w1,part._v4_w2,part._v4_w3
        if not w0 then
            w0=V4(part.uv0x*hq,part.uv0y*hq,0,hq);w1=V4(part.uv1x*hq,part.uv1y*hq,0,hq)
            w2=V4(part.uv2x*tq,part.uv2y*tq,0,tq);w3=V4(part.uv3x*tq,part.uv3y*tq,0,tq)
            part._v4_w0,part._v4_w1,part._v4_w2,part._v4_w3=w0,w1,w2,w3
        else
            w0.x=part.uv0x*hq;w0.y=part.uv0y*hq;w0.w=hq
            w1.x=part.uv1x*hq;w1.y=part.uv1y*hq;w1.w=hq
            w2.x=part.uv2x*tq;w2.y=part.uv2y*tq;w2.w=tq
            w3.x=part.uv3x*tq;w3.y=part.uv3y*tq;w3.w=tq
        end
        wuv[0]=w0;wuv[1]=w1;wuv[2]=w2;wuv[3]=w3
    else
        wuv:Clear()
        local uv0,uv1,uv2,uv3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
        wuv:Add(V4(uv0.x*hq,uv0.y*hq,0,hq))
        wuv:Add(V4(uv1.x*hq,uv1.y*hq,0,hq))
        wuv:Add(V4(uv2.x*tq,uv2.y*tq,0,tq))
        wuv:Add(V4(uv3.x*tq,uv3.y*tq,0,tq))
    end
    part.mesh:SetUVs(0,wuv)
    part._hw_wuv_used=true
    part._hw_wuv_ver=uver;part._hw_hq=hq;part._hw_tq=tq
end

local function hwSetPartPos(part,x,y)
    if part._hw_px~=x or part._hw_py~=y then
        local tr=part.transform or part.object.transform
        local pv=part._v3_pos
        if not pv then
            pv=hwV3()(x,y,0);part._v3_pos=pv
        else
            if part._hw_px~=x then pv.x=x end
            if part._hw_py~=y then pv.y=y end
        end
        tr.localPosition=pv
        part._hw_px=x;part._hw_py=y
    end
end

local function hwSetPartScale(part,sx,sy)
    if part._hw_sx~=sx or part._hw_sy~=sy then
        local tr=part.transform or part.object.transform
        local sv=part._v3_scale
        if not sv then
            sv=hwV3()(sx,sy,1);part._v3_scale=sv
        else
            if part._hw_sx~=sx then sv.x=sx end
            if part._hw_sy~=sy then sv.y=sy end
        end
        tr.localScale=sv
        part._hw_sx=sx;part._hw_sy=sy
    end
end

local function holdExtent(w,h,trim,axis)
    -- Horizontal body edges stay at the cap centre. Other axes can
    -- extend vertically by up to half the corresponding body edge.
    local radius=math.abs(h)*.5
    if trim then radius=radius*math.max(1,math.abs(2*(trim[2] or 0)-1),math.abs(2*(trim[4] or 1)-1)) end
    if axis~=1 and axis~=2 then radius=math.max(radius,math.abs(w)*.5) end
    return radius
end
local function outsideSide(hw,axis,y,w,h,trim)
    local lo,hi=hw.bottomY,hw.topY
    if lo and y<lo and y+holdExtent(w,h,trim,axis)<lo then return -1 end
    if hi and y>hi and y-holdExtent(w,h,trim,axis)>hi then return 1 end
end
-- A vertical hold with one fixed size keeps the same X and anchor
-- offsets even when a held head advances independently of its tail.
-- Cache scalars, not ratios or time. Aspect selection can edit the size
-- arrays in place, and a lane can use different chord and single art.
local function verticalHold(geom,recipe,headSize)
    local a,b=recipe.legacy_size_start,recipe.legacy_size_end
    local w,h
    if a and b and a[1] and a[2] and b[1] and b[2] then
        if a[1]~=b[1] or a[2]~=b[2] then return nil end
        w,h=a[1],a[2]
    else
        local tailSize=recipe.tail_size or recipe.head_size
        w,h=headSize[1],headSize[2]
        if w~=tailSize[1] or h~=tailSize[2] then return nil end
        a=nil
    end
    local fixed=geom.fixed
    if fixed and fixed.width==w and fixed.height==h and fixed.interpolated==(a~=nil) then
        return fixed
    end
    local f=scale3float
    fixed={width=w,height=h,interpolated=a~=nil}
    if a then w=f(w);h=f(h) end
    fixed.w=w;fixed.h=h
    fixed.x=f(geom.ex)
    if geom.anchor~=4 then
        fixed.x=f(fixed.x+f((.5-geom.ax)*w))
        fixed.oy=f((.5-geom.ay)*h)
    end
    geom.fixed=fixed
    return fixed
end
local function hwPlacePart3(row,state,recipe,isHold,headRatio,tailRatio,needStyle,hw,canRigid)
    if not needStyle and state._hw_last_hr==headRatio and state._hw_last_tr==tailRatio
            and state._hw_last_hold==isHold and state._hw_last_ver==row.slot_ver
            and state._hw_last_plane==hw.ver and state._hw_last_rigid==canRigid then
        return
    end
    local f=scale3float
    local sx,ex,sy,ey=recipe.start_x,recipe.end_x,recipe.start_y,recipe.end_y
    local geom=recipe._geom
    local anchor,rotate=recipe.anchor,recipe.rotate
    if not geom or geom.anchor~=anchor or geom.rotate~=rotate
            or geom.sx~=sx or geom.ex~=ex or geom.sy~=sy or geom.ey~=ey then
        local r=f(-rotate*math.pi/180)
        geom={anchor=anchor,rotate=rotate,sx=sx,ex=ex,sy=sy,ey=ey,
            dx=f(sx-ex),dy=f(sy-ey),
            ax=(anchor%3)*.5,ay=1-math.floor(anchor/3)*.5,
            centered=(anchor==4),
            c=f(math.cos(r)),s=f(math.sin(r))}
        recipe._geom=geom
    end
    local dxSpan,dySpan=geom.dx,geom.dy
    local fixedHead=row.chord and recipe.chord_head_size or isHold and recipe.head_size or recipe.tap_head_size or recipe.head_size
    local fixed=isHold and dxSpan==0 and rotate==0 and verticalHold(geom,recipe,fixedHead)
    local hwW,hwH,hcx,hcy
    local hy=f(f(dySpan*headRatio)+ey)
    if fixed then
        hwW,hwH=fixed.w,fixed.h
        hcx,hcy=fixed.x,fixed.oy and f(hy+fixed.oy) or hy
    else
        local hx=f(f(dxSpan*headRatio)+ex)
        hwW,hwH=part3RectSize(recipe,headRatio,fixedHead)
        if geom.centered then
            hcx,hcy=hx,hy
        else
            local ox,oy=f((.5-geom.ax)*hwW),f((.5-geom.ay)*hwH)
            hcx,hcy=f(hx+ox*geom.c-oy*geom.s),f(hy+ox*geom.s+oy*geom.c)
        end
    end
    local headSource,headSort,headTrim
    if state.fast_head_ver==row.slot_ver and state.fast_head_hold==isHold then
        headSource,headSort,headTrim=state.fast_head_src,state.fast_head_sort,state.fast_head_trim
    else
        local _,isChordHead
        headSource,_,isChordHead,headTrim=headBinding(row,recipe,isHold)
        headSort=isChordHead and row.note.overlap or nil
        state.fast_head_src,state.fast_head_sort,state.fast_head_trim=headSource,headSort,headTrim
        state.fast_head_ver=row.slot_ver;state.fast_head_hold=isHold
    end
    local tcx,tcy,tw,th,headOff,tailOff
    if isHold then
        local ty=f(f(dySpan*tailRatio)+ey)
        if fixed then
            tw,th=hwW,hwH
            tcx,tcy=hcx,fixed.oy and f(ty+fixed.oy) or ty
        else
            local tx=f(f(dxSpan*tailRatio)+ex)
            tw,th=part3RectSize(recipe,tailRatio,recipe.tail_size or recipe.head_size)
            if geom.centered then
                tcx,tcy=tx,ty
            else
                local tox,toy=f((.5-geom.ax)*tw),f((.5-geom.ay)*th)
                tcx,tcy=f(tx+tox*geom.c-toy*geom.s),f(ty+tox*geom.s+toy*geom.c)
            end
        end
        -- A long hold at the FIFO head keeps later, already off-screen
        -- holds alive. Only skip mesh work, never retire a slot or freeze
        -- its retained head. Group-relative coordinates are not screen Y.
        if not canRigid and not needStyle and rotate==0 and hw.verified then
            headOff=outsideSide(hw,recipe.body_axis,hcy,hwW,hwH,headTrim)
            tailOff=outsideSide(hw,recipe.body_axis,tcy,tw,th,recipe.tail_trim)
        end
        if headOff and headOff==tailOff then
            state.body.draw_visible=false;setPartActive(state.body,false)
            if state.head then state.head.draw_visible=false;setPartActive(state.head,false) end
            if state.tail then state.tail.draw_visible=false;setPartActive(state.tail,false) end
            -- Reverse scroll can return to the exact last drawn ratios.
            state._hw_last_hr=nil
            return
        end
    end
    local head=state.head
    if head and headOff then
        head.draw_visible=false;setPartActive(head,false)
    elseif head then
        head.draw_visible=true
        if head.last_active~=true then setPartActive(head,true) end
        hwEnsureCenteredQuad(head,hwW,hwH,rotate,headTrim,canRigid)
        hwSetPartPos(head,hcx,hcy)
        if needStyle then applyPartStyle(head,headSource,headSort) end
    end
    if isHold then
        local dx,dy=f(tcx-hcx),f(tcy-hcy)
        local axis=recipe.body_axis
        local body=state.body
        body.draw_visible=true
        if body.last_active~=true then setPartActive(body,true) end
        if math.abs(dx)<1e-5 and math.abs(hwW-tw)<1e-5 and axis~=2 then
            if body._hw_parent~=nil then
                if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
                local btr=body.transform or body.object.transform
                btr:SetParent(state.projRootTransform or state.projectionRoot.transform,false)
                btr.localRotation=cachedQId
                body._hw_parent=nil;body._hw_px=nil;body._hw_py=nil;body._hw_sx=nil;body._hw_sy=nil
            end
            local negX=(axis==1 or (axis==0 and dy<0))
            hwEnsureUnitBodyQuad(body,negX)
            hwSyncBodyWeightedUv(body,1,1)
            hwSetPartPos(body,hcx,hcy)
            hwSetPartScale(body,hwW,dy)
        else
            local lp=(not canRigid and body.projective and axis==1 and geom.centered and (rotate or 0)==0 and hw)
                and ensureHwLanePlane(hw,recipe) or nil
            local usedLanePlane=false
            if lp then
                local dH=1+lp.alpha*headRatio
                local dT=1+lp.alpha*tailRatio
                if dH>0.05 and dT>0.05 then
                    local tH=headRatio/dH
                    local tT=tailRatio/dT
                    local zH=lp.oz+lp.vz*tH
                    local zT=lp.oz+lp.vz*tT
                    if zH>lp.zMin and zH<lp.zMax and zT>lp.zMin and zT<lp.zMax then
                        if body._hw_parent~=lp.tr then
                            if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
                            local btr=body.transform or body.object.transform
                            btr:SetParent(lp.tr,false)
                            btr.localRotation=cachedQId
                            body._hw_parent=lp.tr;body._hw_px=nil;body._hw_py=nil;body._hw_sx=nil;body._hw_sy=nil
                        end
                        hwEnsureUnitBodyQuad(body,true)
                        hwSyncBodyWeightedUv(body,1,1)
                        hwSetPartPos(body,0,tH)
                        hwSetPartScale(body,1,tT-tH)
                        usedLanePlane=true
                    end
                end
            end
            if not usedLanePlane then
            if body._hw_parent~=nil then
                if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
                local btr=body.transform or body.object.transform
                btr:SetParent(state.projRootTransform or state.projectionRoot.transform,false)
                btr.localRotation=cachedQId
                body._hw_parent=nil;body._hw_px=nil;body._hw_py=nil;body._hw_sx=nil;body._hw_sy=nil
            end
            local nx,ny,headEdge,tailEdge
            if axis==1 then
                nx,ny,headEdge,tailEdge=-1,0,hwW,tw
            elseif axis==2 then
                nx,ny,headEdge,tailEdge=0,-1,hwH,th
            else
                local length=math.sqrt(dx*dx+dy*dy)
                if length>0 then nx,ny=f(dy/length),f(-dx/length) else nx,ny=0,-1 end
                headEdge,tailEdge=hwW,tw
            end
            local bx0,by0,bx1,by1,bx2,by2,bx3,by3
            if axis==1 then
                local hh,th2=f(headEdge*.5),f(tailEdge*.5)
                bx0,by0=f(hcx+hh),hcy
                bx1,by1=f(hcx-hh),hcy
                bx2,by2=f(tcx+th2),tcy
                bx3,by3=f(tcx-th2),tcy
            else
                bx0,by0=f(hcx-nx*headEdge*.5),f(hcy-ny*headEdge*.5)
                bx1,by1=f(hcx+nx*headEdge*.5),f(hcy+ny*headEdge*.5)
                bx2,by2=f(tcx-nx*tailEdge*.5),f(tcy-ny*tailEdge*.5)
                bx3,by3=f(tcx+nx*tailEdge*.5),f(tcy+ny*tailEdge*.5)
            end
            local hq,tq=1,1
            if body.projective then
                local hl,tl
                if axis==1 or axis==2 then
                    hl,tl=headEdge<0 and -headEdge or headEdge,tailEdge<0 and -tailEdge or tailEdge
                else
                    local lx1,ly1=f(bx0-bx1),f(by0-by1)
                    hl=f(math.sqrt(f(f(lx1*lx1)+f(ly1*ly1))))
                    local lx2,ly2=f(bx2-bx3),f(by2-by3)
                    tl=f(math.sqrt(f(f(lx2*lx2)+f(ly2*ly2))))
                end
                if hl<=tl and tl>0 then hq=f(hl/tl)
                elseif hl>0 then tq=f(tl/hl) end
            end
            hwSetPartPos(body,0,0);hwSetPartScale(body,1,1)
            local verts=body.vertices
            local b0,b1,b2,b3=body._v3_b0,body._v3_b1,body._v3_b2,body._v3_b3
            if not b0 then
                local V3=hwV3()
                b0=V3(bx0,by0,0);b1=V3(bx1,by1,0);b2=V3(bx2,by2,0);b3=V3(bx3,by3,0)
                body._v3_b0,body._v3_b1,body._v3_b2,body._v3_b3=b0,b1,b2,b3
            else
                b0.x=bx0;b0.y=by0;b1.x=bx1;b1.y=by1
                b2.x=bx2;b2.y=by2;b3.x=bx3;b3.y=by3
            end
            verts[0]=b0;verts[1]=b1;verts[2]=b2;verts[3]=b3
            if body.clipped_mesh then restoreUnclippedMesh(body)
            else body.mesh.vertices=verts end
            hwSyncBodyWeightedUv(body,hq,tq)
            hwEnsureHugeBounds(body)
            body._hw_mode='raw'
            end
        end
        if needStyle then applyPartStyle(body,row.note.body) end
        local tail=state.tail
        if tail and tailOff then
            tail.draw_visible=false;setPartActive(tail,false)
        elseif tail then
            local tailSource
            if state.fast_tail_ver==row.slot_ver then
                tailSource=state.fast_tail_src
            else
                tailSource=boundSource(row,row.note.rearOverlap,recipe.tail_file)
                state.fast_tail_src=tailSource;state.fast_tail_ver=row.slot_ver
            end
            tail.draw_visible=true
            if tail.last_active~=true then setPartActive(tail,true) end
            hwEnsureCenteredQuad(tail,tw,th,rotate,recipe.tail_trim,canRigid)
            hwSetPartPos(tail,tcx,tcy)
            if needStyle then applyPartStyle(tail,tailSource) end
        end
    else
        state.body.draw_visible=false
        if state.body.last_active~=false then setPartActive(state.body,false) end
        if state.tail then
            state.tail.draw_visible=false
            if state.tail.last_active~=false then setPartActive(state.tail,false) end
        end
    end
    state._hw_last_hr=headRatio;state._hw_last_tr=tailRatio
    state._hw_last_hold=isHold;state._hw_last_ver=row.slot_ver
    state._hw_last_plane=hw.ver;state._hw_last_rigid=canRigid
end

function NativeSourcePart3Mesh.UpdateHwNote(row,recipe,n,isHold,headRatio,tailRatio,hidden,canRigid,srcHeadY,current,distance,plane,camera,root,hwPre)
    local hw=hwPre or ensureHwPlane(camera,plane,root)
    if not hw then return false end
    local ready=row.fast_ready_ver~=nil and row.fast_ready_ver==row.slot_ver and row.part3Mesh~=nil
    local state=ready and row.part3Mesh or NativeSourcePart3Mesh.Ensure(row,recipe,isHold,hw.tr)
    local vis=row.visible~=false and not hidden
    if not vis then
        state.body.draw_visible=false;if state.body.last_active~=false then setPartActive(state.body,false) end
        if state.head then state.head.draw_visible=false;if state.head.last_active~=false then setPartActive(state.head,false) end end
        if state.tail then state.tail.draw_visible=false;if state.tail.last_active~=false then setPartActive(state.tail,false) end end
        state._hw_last_hr=nil
        row.hwRigid=nil
        row.hwTapFast=nil
        return true
    end
    local V3=hwV3()
    local ptr=state.projRootTransform or state.projectionRoot.transform
    if canRigid then
        local f=scale3float
        local dxSpan=f(recipe.start_x-recipe.end_x)
        local dySpan=f(recipe.start_y-recipe.end_y)
        local group=ensureHwGroup(hw,dxSpan,dySpan,current,distance,recipe)
        local hr=row.hwRigid
        if hr and hr.group==group and hr.epoch==group.epoch and hr.carrier==row.carrier
                and hr.recipe==recipe and hr.dist==distance and hr.chord==row.chord
                and hr.has_tail==isHold and hr.slot_ver==row.slot_ver and hr.src_head==srcHeadY then
            return true
        end
        if state._hw_parent~=group.tr then
            if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
            ptr:SetParent(group.tr,false)
            ptr.localPosition=V3(0,0,0)
            ptr.localRotation=cachedQId
            ptr.localScale=V3(1,1,1)
            state._hw_parent=group.tr
            state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
        elseif state.last_pos_x~=0 or state.last_pos_y~=0 or state.last_pos_z~=0 then
            ptr.localPosition=V3(0,0,0)
            state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
        end
        local baseHeadRatio=f((srcHeadY-group.originY)/distance)
        local baseTailRatio=isHold and f((n.end_y-group.originY)/distance) or baseHeadRatio
        local needStyle=(row.hw_style_ver~=row.slot_ver) or (row.hw_style_tail~=isHold)
        hwPlacePart3(row,state,recipe,isHold,baseHeadRatio,baseTailRatio,needStyle,hw,true)
        row.hw_style_ver=row.slot_ver;row.hw_style_tail=isHold
        if not ready and row.slot_ver~=nil then row.fast_ready_ver=row.slot_ver end
        if not hr then hr={};row.hwRigid=hr end
        hr.group=group;hr.epoch=group.epoch;hr.carrier=row.carrier;hr.recipe=recipe
        hr.dist=distance;hr.chord=row.chord;hr.has_tail=isHold;hr.slot_ver=row.slot_ver;hr.src_head=srcHeadY
        row.hwTapFast=nil
        return true
    end
    row.hwRigid=nil
    if state._hw_parent~=hw.tr then
        if not cachedQId then cachedQId=CS.UnityEngine.Quaternion.identity;cachedQEuler=CS.UnityEngine.Quaternion.Euler end
        ptr:SetParent(hw.tr,false)
        ptr.localPosition=V3(0,0,0)
        ptr.localRotation=cachedQId
        ptr.localScale=V3(1,1,1)
        state._hw_parent=hw.tr
        state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
    elseif state.last_pos_x~=0 or state.last_pos_y~=0 or state.last_pos_z~=0 then
        ptr.localPosition=V3(0,0,0)
        state.last_pos_x=0;state.last_pos_y=0;state.last_pos_z=0
    end
    local needStyle=(row.hw_style_ver~=row.slot_ver) or (row.hw_style_tail~=isHold)
    hwPlacePart3(row,state,recipe,isHold,headRatio,tailRatio,needStyle,hw,false)
    row.hw_style_ver=row.slot_ver;row.hw_style_tail=isHold
    if not ready and row.slot_ver~=nil then row.fast_ready_ver=row.slot_ver end
    local head=state.head
    local ls,le=recipe.legacy_size_start,recipe.legacy_size_end
    if not isHold and head and head.last_active==true and head._hw_mode=='unit_center'
            and state._hw_parent==hw.tr and (recipe.rotate or 0)==0
            and head._v3_pos and head._v3_scale
            and ls and le and ls[1] and ls[2] and le[1] and le[2] then
        local f=scale3float
        local ft=row.hwTapFast
        if not ft then ft={};row.hwTapFast=ft end
        local anchor=recipe.anchor or 4
        ft.hw=hw;ft.hw_ver=hw.ver;ft.slot_ver=row.slot_ver;ft.recipe=recipe;ft.chord=row.chord
        ft.head=head;ft.tr=head.transform or head.object.transform
        ft.pv=head._v3_pos;ft.sv=head._v3_scale
        ft.ex=recipe.end_x;ft.ey=recipe.end_y
        ft.dx=f(recipe.start_x-recipe.end_x);ft.dy=f(recipe.start_y-recipe.end_y)
        ft.w0=ls[1];ft.h0=ls[2]
        ft.dw=f(le[1]-ls[1]);ft.dh=f(le[2]-ls[2])
        ft.ox=0.5-(anchor%3)*0.5
        ft.oy=math.floor(anchor/3)*0.5-0.5
    else
        row.hwTapFast=nil
    end
    return true
end

local function submitQuadMesh(part,points,plane,camera,root,depth,tint,frameHw)
    local U=CS.UnityEngine
    local alpha=tint[4]~=nil and tint[4] or 255
    if alpha<=0 then
        if part.last_active~=false then
            part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false
        end
        return
    end
    local rCol,gCol,bCol=tint[1],tint[2],tint[3]
    if #points==4 then
        local hw=frameHw or ensureHwPlane(camera,plane,root)
        if hw then
            local p1,p2,p3,p4=points[1],points[2],points[3],points[4]
            local x0,y0,x1,y1=p1[1],p1[2],p2[1],p2[2]
            local x2,y2,x3,y3=p3[1],p3[2],p4[1],p4[2]
            local uver=part.uv_ver or 0
            if part._hw_parent~=hw.tr then
                local tr=part.transform or part.object.transform
                tr:SetParent(hw.tr,false)
                tr.localPosition=U.Vector3(0,0,0)
                tr.localRotation=U.Quaternion.identity
                tr.localScale=U.Vector3(1,1,1)
                part._hw_parent=hw.tr
            end
            if part.last_active==true and part._hw_uver==uver
                    and part._sq_x0==x0 and part._sq_y0==y0 and part._sq_x1==x1 and part._sq_y1==y1
                    and part._sq_x2==x2 and part._sq_y2==y2 and part._sq_x3==x3 and part._sq_y3==y3
                    and part._sq_r==rCol and part._sq_g==gCol and part._sq_b==bCol and part._sq_a==alpha then
                return
            end
            local switched=false
            if part.clipped_mesh or part._add96_active then
                part.mesh:Clear()
                part.mesh.vertices=part.vertices
                part.mesh.triangles=part.indices
                part.mesh.uv=part.uvs
                part.mesh.colors32=part.colors
                part.clipped_mesh=false;part._add96_active=false;part.cr=nil;part._hw_uver=nil
                switched=true
            end
            local dx1,dy1=x1-x0,y1-y0
            local dx2,dy2=x2-x0,y2-y0
            local dx3,dy3=x3-x0,y3-y0
            local shapeSame=(not switched) and part._hw_mode=='quad_tr'
                and part._hw_dx1==dx1 and part._hw_dy1==dy1
                and part._hw_dx2==dx2 and part._hw_dy2==dy2
                and part._hw_dx3==dx3 and part._hw_dy3==dy3
            if not shapeSame then
                local V3=U.Vector3;local verts=part.vertices
                verts[0]=V3(0,0,0);verts[1]=V3(dx1,dy1,0);verts[2]=V3(dx2,dy2,0);verts[3]=V3(dx3,dy3,0)
                part.mesh.vertices=verts
                part.mesh:RecalculateBounds()
                part._hw_mode='quad_tr'
                part._hw_dx1,part._hw_dy1=dx1,dy1
                part._hw_dx2,part._hw_dy2=dx2,dy2
                part._hw_dx3,part._hw_dy3=dx3,dy3
            end
            hwSetPartPos(part,x0,y0)
            if part._hw_uver~=uver then
                if part.additive then
                    part.mesh.uv=part.uvs
                else
                    local wuv=part.weightedUvs
                    local V4=U.Vector4
                    if wuv.Count==4 and part.uv0x~=nil then
                        wuv[0]=V4(part.uv0x,part.uv0y,0,1)
                        wuv[1]=V4(part.uv1x,part.uv1y,0,1)
                        wuv[2]=V4(part.uv2x,part.uv2y,0,1)
                        wuv[3]=V4(part.uv3x,part.uv3y,0,1)
                    else
                        wuv:Clear()
                        local uv0,uv1,uv2,uv3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
                        wuv:Add(V4(uv0.x,uv0.y,0,1));wuv:Add(V4(uv1.x,uv1.y,0,1))
                        wuv:Add(V4(uv2.x,uv2.y,0,1));wuv:Add(V4(uv3.x,uv3.y,0,1))
                    end
                    part.mesh:SetUVs(0,wuv)
                end
                part.uv_dirty=false
                part._hw_uver=uver
            end
            if part.cr~=rCol or part.cg~=gCol or part.cb~=bCol or part.ca~=alpha then
                local rgba=U.Color32(rCol,gCol,bCol,alpha)
                for i=0,3 do part.colors[i]=rgba end
                part.mesh.colors32=part.colors
                part.cr,part.cg,part.cb,part.ca=rCol,gCol,bCol,alpha
            end
            if part.last_active~=true then
                part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
            end
            part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
            part._sq_x0,part._sq_y0,part._sq_x1,part._sq_y1=x0,y0,x1,y1
            part._sq_x2,part._sq_y2,part._sq_x3,part._sq_y3=x2,y2,x3,y3
            return
        end
    end
    local wMin=(plane.clip_depth and plane.clip_depth.near_w) or 1e-4
    local canBake=camera and camera.projectionMatrix~=nil and root and root.InverseTransformPoint~=nil
        and #points==4 and NativeSourceGeometry
        and NativeSourceGeometry.ProjectLegacy==baseProjLegacy
        and NativeSourceGeometry.TryProjectLegacy==baseTryProjLegacy
        and NativeSourceGeometry.ScreenToWorld==baseScreenToWorld
    if canBake then
        local mapper=cachedMapper(camera,root,root,root)
        local mat=bakedPlaneMatrix(mapper,plane)
        if mat then
            local rm=NativeSourcePart3Mesh.root_mapper
            local mver=(rm and rm.mat_ver) or 0
            local p1,p2,p3,p4=points[1],points[2],points[3],points[4]
            local x0,y0,x1,y1=p1[1],p1[2],p2[1],p2[2]
            local x2,y2,x3,y3=p3[1],p3[2],p4[1],p4[2]
            local uver=part.uv_ver or 0
            local rawGeomSame=part._sq_mver==mver
                and part._sq_x0==x0 and part._sq_y0==y0 and part._sq_x1==x1 and part._sq_y1==y1
                and part._sq_x2==x2 and part._sq_y2==y2 and part._sq_x3==x3 and part._sq_y3==y3
            if part.last_active==true and rawGeomSame and part._sq_uver==uver
                    and part._sq_r==rCol and part._sq_g==gCol and part._sq_b==bCol and part._sq_a==alpha then
                return
            end
            local geomSame=(not part.clipped_mesh) and rawGeomSame
            local mw0,mw1,mw2=mat.mw0,mat.mw1,mat.mw2
            local cw0=mw0*x0+mw1*y0+mw2
            local cw1=mw0*x1+mw1*y1+mw2
            local cw2=mw0*x2+mw1*y2+mw2
            local cw3=mw0*x3+mw1*y3+mw2
            local m00,m01,m02=mat.m00,mat.m01,mat.m02
            local m10,m11,m12=mat.m10,mat.m11,mat.m12
            local m20,m21,m22=mat.m20,mat.m21,mat.m22
            local V3,V4=U.Vector3,U.Vector4
            if cw0>wMin and cw1>wMin and cw2>wMin and cw3>wMin then
                if part.additive then
                    local buf=ensureAdd96Buffer(part)
                    local needFullSwitch=part.clipped_mesh or not part._add96_active
                    local vertsDirty=needFullSwitch or not geomSame
                    local verts=buf.vertices
                    if vertsDirty then
                        local idx=0
                        for iy=0,5 do
                            local ty0,ty1=iy/6,(iy+1)/6
                            local l0x,l0y=x0+(x2-x0)*ty0,y0+(y2-y0)*ty0
                            local r0x,r0y=x1+(x3-x1)*ty0,y1+(y3-y1)*ty0
                            local l1x,l1y=x0+(x2-x0)*ty1,y0+(y2-y0)*ty1
                            local r1x,r1y=x1+(x3-x1)*ty1,y1+(y3-y1)*ty1
                            local dx0,dy0=r0x-l0x,r0y-l0y
                            local dx1,dy1=r1x-l1x,r1y-l1y
                            for ix=0,3 do
                                local tx0,tx1=ix*.25,(ix+1)*.25
                                local px,py,inv
                                px,py=l0x+dx0*tx0,l0y+dy0*tx0;inv=1/(mw0*px+mw1*py+mw2)
                                verts[idx]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
                                px,py=l0x+dx0*tx1,l0y+dy0*tx1;inv=1/(mw0*px+mw1*py+mw2)
                                verts[idx+1]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
                                px,py=l1x+dx1*tx0,l1y+dy1*tx0;inv=1/(mw0*px+mw1*py+mw2)
                                verts[idx+2]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
                                px,py=l1x+dx1*tx1,l1y+dy1*tx1;inv=1/(mw0*px+mw1*py+mw2)
                                verts[idx+3]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
                                idx=idx+4
                            end
                        end
                    end
                    if buf.uv_ver~=uver or not buf.active_wuv then
                        local sp=part.currentSprite
                        if sp then
                            local cachedList=buf.uv_by_sprite[sp]
                            if not cachedList then
                                cachedList=buildAdd96UvList(part,U)
                                buf.uv_by_sprite[sp]=cachedList
                            end
                            buf.active_wuv=cachedList
                        else
                            local u0x,u0y,u1x,u1y=part.uv0x,part.uv0y,part.uv1x,part.uv1y
                            local u2x,u2y,u3x,u3y=part.uv2x,part.uv2y,part.uv3x,part.uv3y
                            if u0x==nil then
                                local u0,u1,u2,u3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
                                u0x,u0y,u1x,u1y,u2x,u2y,u3x,u3y=u0.x,u0.y,u1.x,u1.y,u2.x,u2.y,u3.x,u3.y
                            end
                            local wuv=buf.weightedUvs
                            local uidx=0
                            for iy=0,5 do
                                local ty0,ty1=iy/6,(iy+1)/6
                                local ul0x,ul0y=u0x+(u2x-u0x)*ty0,u0y+(u2y-u0y)*ty0
                                local ur0x,ur0y=u1x+(u3x-u1x)*ty0,u1y+(u3y-u1y)*ty0
                                local ul1x,ul1y=u0x+(u2x-u0x)*ty1,u0y+(u2y-u0y)*ty1
                                local ur1x,ur1y=u1x+(u3x-u1x)*ty1,u1y+(u3y-u1y)*ty1
                                local udx0,udy0=ur0x-ul0x,ur0y-ul0y
                                local udx1,udy1=ur1x-ul1x,ur1y-ul1y
                                for ix=0,3 do
                                    local tx0,tx1=ix*.25,(ix+1)*.25
                                    wuv[uidx]=V4(ul0x+udx0*tx0,ul0y+udy0*tx0,0,1)
                                    wuv[uidx+1]=V4(ul0x+udx0*tx1,ul0y+udy0*tx1,0,1)
                                    wuv[uidx+2]=V4(ul1x+udx1*tx0,ul1y+udy1*tx0,0,1)
                                    wuv[uidx+3]=V4(ul1x+udx1*tx1,ul1y+udy1*tx1,0,1)
                                    uidx=uidx+4
                                end
                            end
                            buf.active_wuv=wuv
                        end
                        buf.uv_ver=uver
                        if not needFullSwitch then part.mesh:SetUVs(0,buf.active_wuv) end
                    end
                    local colorDirty=buf.cr~=rCol or buf.cg~=gCol or buf.cb~=bCol or buf.ca~=alpha
                    if colorDirty then
                        local rgba=U.Color32(rCol,gCol,bCol,alpha)
                        local cols=buf.colors
                        for i=0,95 do cols[i]=rgba end
                        buf.cr,buf.cg,buf.cb,buf.ca=rCol,gCol,bCol,alpha
                    end
                    if needFullSwitch then
                        part.mesh:Clear()
                        part.mesh.vertices=verts
                        part.mesh.triangles=buf.indices
                        part.mesh:SetUVs(0,buf.active_wuv)
                        part.mesh.colors32=buf.colors
                        part.mesh:RecalculateBounds()
                        part.clipped_mesh=false;part._add96_active=true
                    else
                        if vertsDirty then
                            part.mesh.vertices=verts
                            part.mesh:RecalculateBounds()
                        end
                        if colorDirty then part.mesh.colors32=buf.colors end
                    end
                else
                    local switched=false
                    if part.clipped_mesh or part._add96_active then
                        part.mesh:Clear()
                        part.mesh.vertices=part.vertices
                        part.mesh.triangles=part.indices
                        part.mesh.uv=part.uvs
                        part.mesh.colors32=part.colors
                        part.mesh:RecalculateBounds()
                        part.clipped_mesh=false;part._add96_active=false
                        part.cr=nil;switched=true
                    end
                    local inv0,inv1,inv2,inv3=1/cw0,1/cw1,1/cw2,1/cw3
                    if switched or not geomSame then
                        local verts=part.vertices
                        verts[0]=V3((m00*x0+m01*y0+m02)*inv0,(m10*x0+m11*y0+m12)*inv0,(m20*x0+m21*y0+m22)*inv0)
                        verts[1]=V3((m00*x1+m01*y1+m02)*inv1,(m10*x1+m11*y1+m12)*inv1,(m20*x1+m21*y1+m22)*inv1)
                        verts[2]=V3((m00*x2+m01*y2+m02)*inv2,(m10*x2+m11*y2+m12)*inv2,(m20*x2+m21*y2+m22)*inv2)
                        verts[3]=V3((m00*x3+m01*y3+m02)*inv3,(m10*x3+m11*y3+m12)*inv3,(m20*x3+m21*y3+m22)*inv3)
                        part.mesh.vertices=verts
                        part.mesh:RecalculateBounds()
                    end
                    local wuv=part.weightedUvs
                    local q1,q2,q3=cw0*inv1,cw0*inv2,cw0*inv3
                    if wuv.Count==4 and part.uv0x~=nil then
                        if part.lq0==nil or part._lq_uver~=uver or math.abs(q1-part.lq1)>1e-6
                                or math.abs(q2-part.lq2)>1e-6 or math.abs(q3-part.lq3)>1e-6 then
                            wuv[0]=V4(part.uv0x,part.uv0y,0,1)
                            wuv[1]=V4(part.uv1x*q1,part.uv1y*q1,0,q1)
                            wuv[2]=V4(part.uv2x*q2,part.uv2y*q2,0,q2)
                            wuv[3]=V4(part.uv3x*q3,part.uv3y*q3,0,q3)
                            part.lq0,part.lq1,part.lq2,part.lq3=1,q1,q2,q3;part._lq_uver=uver
                            part.mesh:SetUVs(0,wuv)
                        end
                    else
                        wuv:Clear()
                        local uv0,uv1,uv2,uv3=part.uvs[0],part.uvs[1],part.uvs[2],part.uvs[3]
                        wuv:Add(V4(uv0.x,uv0.y,0,1))
                        wuv:Add(V4(uv1.x*q1,uv1.y*q1,0,q1))
                        wuv:Add(V4(uv2.x*q2,uv2.y*q2,0,q2))
                        wuv:Add(V4(uv3.x*q3,uv3.y*q3,0,q3))
                        part.lq0=nil
                        part.mesh:SetUVs(0,wuv)
                    end
                    if part.cr~=rCol or part.cg~=gCol or part.cb~=bCol or part.ca~=alpha then
                        local rgba=U.Color32(rCol,gCol,bCol,alpha)
                        for i=0,3 do part.colors[i]=rgba end
                        part.mesh.colors32=part.colors
                        part.cr,part.cg,part.cb,part.ca=rCol,gCol,bCol,alpha
                    end
                end
                if part.last_active~=true then
                    part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
                end
                part._sq_mver=mver;part._sq_uver=uver
                part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
                part._sq_x0,part._sq_y0,part._sq_x1,part._sq_y1=x0,y0,x1,y1
                part._sq_x2,part._sq_y2,part._sq_x3,part._sq_y3=x2,y2,x3,y3
                return
            end
            -- Near-plane clipped fallback using bakedPlaneMatrix (cached topology + per-Sprite UV list)
            if part.clipped_mesh and rawGeomSame then
                if part._clip_empty then
                    if part.last_active~=false then
                        part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false
                    end
                    part._sq_uver=uver;part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
                    return
                end
                local buf=part._clip_buf
                local vcount=part._clip_vcount or 0
                if buf and vcount>0 and part._clip_stq then
                    if part._sq_uver~=uver then
                        local wuv=resolveClippedUvList(part,buf,U)
                        part.mesh:SetUVs(0,wuv)
                    end
                    if part._sq_r~=rCol or part._sq_g~=gCol or part._sq_b~=bCol or part._sq_a~=alpha then
                        local rgba=U.Color32(rCol,gCol,bCol,alpha)
                        local cols=buf.colors
                        for i=0,vcount-1 do cols[i]=rgba end
                        part.mesh.colors32=cols
                    end
                    if part.last_active~=true then
                        part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
                    end
                    part._sq_uver=uver
                    part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
                    return
                end
            end
            local srcPts,srcUvs=points,unitQuadUvs
            if part.additive then srcPts,srcUvs=subdividePlaneQuad(points,unitQuadUvs,4,6) end
            local outVerts,outIndices=clipQuadsToWPlane(srcPts,srcUvs,nil,plane,wMin)
            if #outVerts==0 then
                if part.last_active~=false then
                    part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false
                end
                part.clipped_mesh=true;part._add96_active=false;part._clip_empty=true;part._clip_buf=nil
                part._sq_mver=mver;part._sq_uver=uver
                part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
                part._sq_x0,part._sq_y0,part._sq_x1,part._sq_y1=x0,y0,x1,y1
                part._sq_x2,part._sq_y2,part._sq_x3,part._sq_y3=x2,y2,x3,y3
                return
            end
            local nClip=#outVerts
            local buf=clipMeshBuffer(part,nClip,#outIndices,true)
            local rgba=U.Color32(rCol,gCol,bCol,alpha)
            local reference
            local stq=part._clip_stq
            if not stq then stq={};part._clip_stq=stq end
            for i=1,nClip do
                local v=outVerts[i]
                local px,py=v.x,v.y
                local cw=mw0*px+mw1*py+mw2
                if cw<1e-6 then cw=1e-6 end
                local inv=1/cw
                buf.vertices[i-1]=V3((m00*px+m01*py+m02)*inv,(m10*px+m11*py+m12)*inv,(m20*px+m21*py+m22)*inv)
                buf.colors[i-1]=rgba
                local q=1
                if not part.additive then
                    reference=reference or cw
                    q=reference*inv
                end
                local base=i*3
                stq[base-2]=v.u;stq[base-1]=v.v;stq[base]=q
            end
            for i=nClip*3+1,#stq do stq[i]=nil end
            for i,index in ipairs(outIndices) do buf.indices[i-1]=index end
            part._clip_buf=buf;part._clip_vcount=nClip;part._clip_empty=false
            part._clip_uv_by_sprite=setmetatable({},{__mode='k'})
            local wuv=resolveClippedUvList(part,buf,U)
            part.mesh:Clear()
            part.mesh.vertices=buf.vertices;part.mesh.triangles=buf.indices
            part.mesh:SetUVs(0,wuv)
            part.mesh.colors32=buf.colors
            part.mesh:RecalculateBounds()
            part.clipped_mesh=true;part._add96_active=false;part.cr=nil;part.lq0=nil
            if part.last_active~=true then
                part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
            end
            part._sq_mver=mver;part._sq_uver=uver
            part._sq_r,part._sq_g,part._sq_b,part._sq_a=rCol,gCol,bCol,alpha
            part._sq_x0,part._sq_y0,part._sq_x1,part._sq_y1=x0,y0,x1,y1
            part._sq_x2,part._sq_y2,part._sq_x3,part._sq_y3=x2,y2,x3,y3
            return
        end
    end
    local tryProj=NativeSourceGeometry.TryProjectLegacy
    local rgba=U.Color32(rCol,gCol,bCol,alpha)
    if part.additive then
        local subPts,subUvs=subdividePlaneQuad(points,part.uvs,4,6)
        local outVerts,outIndices=clipQuadsToWPlane(subPts,subUvs,nil,plane,wMin)
        if #outVerts==0 then
            part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false;return
        end
        local buf=clipMeshBuffer(part,#outVerts,#outIndices,true)
        buf.weightedUvs:Clear()
        for i,v in ipairs(outVerts) do
            local screen=NativeSourceGeometry.ProjectLegacy({v.x,v.y},plane,camera.pixelWidth,camera.pixelHeight)
            local world=NativeSourceGeometry.ScreenToWorld(camera,screen[1],screen[2],depth,camera.pixelWidth,camera.pixelHeight)
            buf.vertices[i-1]=root:InverseTransformPoint(world)
            buf.weightedUvs:Add(U.Vector4(v.u,v.v,0,1))
            buf.colors[i-1]=rgba
        end
        for i,index in ipairs(outIndices) do buf.indices[i-1]=index end
        part.mesh:Clear()
        part.mesh.vertices=buf.vertices;part.mesh.triangles=buf.indices
        part.mesh:SetUVs(0,buf.weightedUvs)
        part.mesh.colors32=buf.colors;part.mesh:RecalculateBounds()
        part.clipped_mesh=true;part._add96_active=false;part.cr=nil
        part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
        return
    end
    local screens,ws={},{}
    local clipped=false
    for i,point in ipairs(points) do
        local screen,w
        if tryProj then
            screen,w=tryProj(point,plane,camera.pixelWidth,camera.pixelHeight,wMin)
        elseif NativeSourceGeometry.ClipW and NativeSourceGeometry.ClipW(point[1],point[2],plane)<=wMin then
            screen,w=nil,0
        else
            screen,w=NativeSourceGeometry.ProjectLegacy(point,plane,camera.pixelWidth,camera.pixelHeight)
            if w and w<=wMin then screen=nil end
        end
        if not screen then clipped=true;break end
        screens[i]=screen;ws[i]=w
    end
    if not clipped then
        restoreUnclippedMesh(part)
        local reference
        part.weightedUvs:Clear()
        for i=1,#points do
            local screen,w=screens[i],ws[i]
            local world=NativeSourceGeometry.ScreenToWorld(camera,screen[1],screen[2],depth,camera.pixelWidth,camera.pixelHeight)
            part.vertices[i-1]=root:InverseTransformPoint(world)
            reference=reference or w
            local q=reference/w;local uv=part.uvs[i-1]
            part.weightedUvs:Add(U.Vector4(uv.x*q,uv.y*q,0,q))
            part.colors[i-1]=rgba
        end
        part.mesh.vertices=part.vertices;part.mesh:SetUVs(0,part.weightedUvs)
        part.mesh.colors32=part.colors;part.mesh:RecalculateBounds()
        part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
        return
    end
    local outVerts,outIndices=clipQuadsToWPlane(points,part.uvs,nil,plane,wMin)
    if #outVerts==0 then
        part.object:SetActive(false);part.renderer.enabled=false;part.last_active=false;return
    end
    local buf=clipMeshBuffer(part,#outVerts,#outIndices,true)
    local reference
    buf.weightedUvs:Clear()
    for i,v in ipairs(outVerts) do
        local screen,w=NativeSourceGeometry.ProjectLegacy({v.x,v.y},plane,camera.pixelWidth,camera.pixelHeight)
        local world=NativeSourceGeometry.ScreenToWorld(camera,screen[1],screen[2],depth,camera.pixelWidth,camera.pixelHeight)
        buf.vertices[i-1]=root:InverseTransformPoint(world)
        reference=reference or w
        local q=reference/w
        buf.weightedUvs:Add(U.Vector4(v.u*q,v.v*q,0,q))
        buf.colors[i-1]=rgba
    end
    for i,index in ipairs(outIndices) do buf.indices[i-1]=index end
    part.mesh:Clear()
    part.mesh.vertices=buf.vertices;part.mesh.triangles=buf.indices
    part.mesh:SetUVs(0,buf.weightedUvs)
    part.mesh.colors32=buf.colors;part.mesh:RecalculateBounds()
    part.clipped_mesh=true;part._add96_active=false;part.cr=nil
    part.object:SetActive(true);part.renderer.enabled=true;part.last_active=true
end
function NativeSourcePart3Mesh.UpdateSprite(part,points,plane,camera,root,depth,tint,sprite,frameHw)
    if sprite then NativeSourcePart3Mesh.SetSprite(part,sprite) end
    submitQuadMesh(part,points,plane,camera,root,depth,tint,frameHw)
end
function NativeSourcePart3Mesh.UpdateRaw(part,points,plane,camera,root,depth,tint,texture,uvRect)
    NativeSourcePart3Mesh.SetRaw(part,texture,uvRect)
    submitQuadMesh(part,points,plane,camera,root,depth,tint)
end
NativeSourcePart3Mesh.DisposeSprite=disposePart

function NativeSourcePart3Mesh.Dispose(row)
    local state=row.part3Mesh
    if not state then return end
    row.note.body.enabled=state.saved.body
    row.note.head.enabled=state.saved.head
    row.note.overlap.enabled=state.saved.overlap
    row.note.rearOverlap.enabled=state.saved.rearOverlap
    row.note.tail.enabled=state.saved.tail
    disposePart(state.head);disposePart(state.tail);disposePart(state.body)
    if state.projectionRoot and not state.projectionRoot:Equals(nil) then
        CS.UnityEngine.Object.Destroy(state.projectionRoot)
    end
    row.part3Mesh=nil
    row.fast_ready_ver=nil;row.cached_depth=nil;row.cached_mat_ver=nil
    row.hwRigid=nil;row.hw_style_ver=nil;row.hw_style_tail=nil
end
end

