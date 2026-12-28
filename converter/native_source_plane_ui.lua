-- Projects @apply 3d PlayField UI (1 <= zindex <= 98) onto legacy_play_plane
-- using each module's live Canvas RectTransform so animations, frames,
-- events, strips, anchors and aspect ratios stay aligned with 3D notes.
local NativeSourcePlaneUI={items={}}
local whiteSprite,additiveBaseMaterial,dstBlendBaseMaterial
local function ensureUiAssembly()
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UI') end
end
local function ensureWhiteSprite(U)
    if whiteSprite and not (whiteSprite.Equals and whiteSprite:Equals(nil)) then return whiteSprite end
    whiteSprite=nil
    local tex=U.Texture2D.whiteTexture
    whiteSprite=U.Sprite.Create(tex,U.Rect(0,0,tex.width,tex.height),U.Vector2(0.5,0.5))
    return whiteSprite
end
local function findBlendMaterial(U,img,cfg)
    if cfg.blend==2 then
        if dstBlendBaseMaterial and not (dstBlendBaseMaterial.Equals and dstBlendBaseMaterial:Equals(nil)) then return dstBlendBaseMaterial end
        dstBlendBaseMaterial=nil
        local shader=U.Shader.Find('Live2D/Live2D PremultipliedAlpha')
        if shader then
            local m=U.Material(shader)
            m:SetFloat('_SrcColor',4)
            m:SetFloat('_DstColor',1)
            m:SetFloat('_SrcAlpha',8)
            m:SetFloat('_DstAlpha',1)
            m:SetFloat('_Cull',0)
            dstBlendBaseMaterial=m
            return m
        end
        return nil
    end
    if not cfg.additive then return nil end
    if img and img.material and not (img.material.Equals and img.material:Equals(nil)) and img.material.shader and img.material.shader.name=='Malody/UI/Additive' then
        additiveBaseMaterial=img.material
        return img.material
    end
    if additiveBaseMaterial and not (additiveBaseMaterial.Equals and additiveBaseMaterial:Equals(nil)) then return additiveBaseMaterial end
    additiveBaseMaterial=nil
    local shader=U.Shader.Find('Malody/UI/Additive')
    if shader then
        local m=U.Material(shader)
        if m.EnableKeyword then pcall(function() m:EnableKeyword('BLEND_ADDITIVE') end) end
        pcall(function() m:SetFloat('_Additive',1) end)
        pcall(function() m:SetColor('_Color',U.Color(1,1,1,1)) end)
        additiveBaseMaterial=m
        return m
    end
    return nil
end
local function hideCanvasModule(go)
    if not go then return end
    if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'UnityEngine.UIModule') end
    local U=CS.UnityEngine
    local ok,cg=pcall(function()
        return go:GetComponent(typeof(U.CanvasGroup)) or go:AddComponent(typeof(U.CanvasGroup))
    end)
    if ok and cg then
        cg.alpha=0
        cg.blocksRaycasts=false
        cg.interactable=false
        return cg
    end
    return nil
end
local function collectStripGraphics(transform,rootImage)
    ensureUiAssembly()
    local out={}
    local U=CS.UnityEngine
    for i=0,transform.childCount-1 do
        local child=transform:GetChild(i)
        local r=child.gameObject:GetComponent(typeof(U.UI.RawImage))
        if r then
            out[#out+1]={raw=r,rect=r.rectTransform,is_raw=true}
        else
            local g=child.gameObject:GetComponent(typeof(U.UI.Image))
            if g and g~=rootImage then out[#out+1]={image=g,rect=g.rectTransform} end
        end
    end
    return out
end
local function collectNumberSlots(item,U)
    local parent=item.numberTransform or item.transform
    if not parent then return item.slots end
    local count=parent.childCount
    if item.last_child_count==count then return item.slots end
    item.last_child_count=count
    local prevByGo={}
    for _,s in ipairs(item.slots) do
        if s.go then prevByGo[s.go]=s end
    end
    local nextSlots={}
    for i=0,count-1 do
        local child=parent:GetChild(i)
        local img=child.gameObject:GetComponent(typeof(U.UI.Image))
        if img then
            local old=prevByGo[child.gameObject]
            if old then
                old.image=img;old.rect=img.rectTransform
                nextSlots[#nextSlots+1]=old
                prevByGo[child.gameObject]=nil
            else
                nextSlots[#nextSlots+1]={go=child.gameObject,image=img,rect=img.rectTransform,part=nil}
            end
        end
    end
    for _,orphan in pairs(prevByGo) do
        if orphan.part then pcall(NativeSourcePart3Mesh.DisposeSprite,orphan.part) end
    end
    item.slots=nextSlots
    return item.slots
end
function NativeSourcePlaneUI.Clear()
    NativeSourcePlaneUI.Reset()
    NativeSourcePlaneUI.items={}
end
function NativeSourcePlaneUI.Reset()
    for _,item in ipairs(NativeSourcePlaneUI.items) do
        item._settled_ok=false;item._num_ok=false;item._last_ns_ver=nil
        for _,slot in ipairs(item.slots or {}) do
            slot._pts_valid=false;slot._last_fs_frame=nil
            if slot.part then pcall(NativeSourcePart3Mesh.DisposeSprite,slot.part);slot.part=nil end
        end
    end
end
function NativeSourcePlaneUI.Bind(module,entry)
    local cfg=entry.source_plane_ui
    if not cfg then return end
    ensureUiAssembly()
    local U=CS.UnityEngine
    local img=module.transform.gameObject:GetComponent(typeof(U.UI.Image))
    if not img and not cfg.number then return end
    if img then img.raycastTarget=false end
    local canvas=img and img.canvas or (module.transform.gameObject.GetComponentInParent and module.transform.gameObject:GetComponentInParent(typeof(U.Canvas)))
    local rootCanvas=canvas and canvas.rootCanvas or canvas
    local uiCam=rootCanvas and rootCanvas.worldCamera or (canvas and canvas.worldCamera) or nil
    local cg=hideCanvasModule(module.gameObject)
    local numTransform
    if cfg.number then
        if xlua and xlua.load_assembly then pcall(xlua.load_assembly,'Assembly-CSharp') end
        local function findNum(tr)
            if CS.Malody and CS.Malody.UI and CS.Malody.UI.UIDynamicNumber then
                local ok,comp=pcall(function() return tr.gameObject:GetComponent(typeof(CS.Malody.UI.UIDynamicNumber)) end)
                if ok and comp then return tr end
            end
            for i=0,tr.childCount-1 do
                local res=findNum(tr:GetChild(i))
                if res then return res end
            end
            return nil
        end
        numTransform=findNum(module.transform) or module.transform
    end
    local slots={}
    if cfg.number then
        -- Collected dynamically on Update as UIDynamicNumber grows its digit pool.
    elseif entry.source_strip then
        slots=collectStripGraphics(module.transform,img)
    else
        slots={{image=img,rect=img.rectTransform,part=nil}}
    end
    local hasInlineMotion=false
    if not entry.source_motion and entry.motions~=nil then
        for _,m in ipairs(entry.motions) do
            if not m.instant then hasInlineMotion=true;break end
        end
    end
    local canSettle=(not hasInlineMotion) and (not entry.source_events) and (not entry.source_frames)
        and (not entry.source_number) and (not entry.source_meter)
        and (not entry.source_text) and (not entry.source_judge_counter)
        and (not entry.source_musicbar) and (not cfg.number)
    local canCacheRect=(not hasInlineMotion) and (not cfg.number) and (not entry.source_meter)
        and (not entry.source_musicbar) and (not entry.source_text) and (not entry.source_judge_counter)
    NativeSourcePlaneUI.items[#NativeSourcePlaneUI.items+1]={
        handle=entry.handle,
        cfg=cfg,
        transform=module.transform,
        go=module.transform and module.transform.gameObject,
        numberTransform=numTransform,
        rootImage=img,
        uiCam=uiCam,
        cg=cg,
        slots=slots,
        can_settle=canSettle,
        can_cache_rect=canCacheRect,
        has_inline_motion=hasInlineMotion,
        is_strip=entry.source_strip~=nil,
        motion_state=entry.motion_state,
        frame_state=entry.frame_state,
        number_state=entry.number_state,
    }
end
local function rectToPlanePoints(rt,uiCam,screenH,U,pts)
    local r=rt.rect
    if (r.xMax-r.xMin)<=0 or (r.yMax-r.yMin)<=0 then return nil end
    local wtp=U.RectTransformUtility.WorldToScreenPoint
    local pBL=wtp(uiCam,rt:TransformPoint(U.Vector3(r.xMin,r.yMin,0)))
    local pBR=wtp(uiCam,rt:TransformPoint(U.Vector3(r.xMax,r.yMin,0)))
    local pTL=wtp(uiCam,rt:TransformPoint(U.Vector3(r.xMin,r.yMax,0)))
    local pTR=wtp(uiCam,rt:TransformPoint(U.Vector3(r.xMax,r.yMax,0)))
    local s=720/screenH
    if pts then
        local q1,q2,q3,q4=pts[1],pts[2],pts[3],pts[4]
        q1[1]=pTL.x*s;q1[2]=pTL.y*s
        q2[1]=pTR.x*s;q2[2]=pTR.y*s
        q3[1]=pBL.x*s;q3[2]=pBL.y*s
        q4[1]=pBR.x*s;q4[2]=pBR.y*s
        return pts
    end
    return {
        {pTL.x*s,pTL.y*s},
        {pTR.x*s,pTR.y*s},
        {pBL.x*s,pBL.y*s},
        {pBR.x*s,pBR.y*s},
    }
end
local function hidePart(part)
    if part and part.last_active~=false then
        part.object:SetActive(false)
        part.renderer.enabled=false
        part.last_active=false
    end
end
function NativeSourcePlaneUI.Update(pool)
    if #NativeSourcePlaneUI.items==0 then return end
    if not (pool and pool.root and pool.noteCamera and pool.config and pool.config.motion and pool.config.motion.legacy_play_plane) then
        return
    end
    local U=CS.UnityEngine
    local plane=pool.config.motion.legacy_play_plane
    local cam=pool.noteCamera
    local screenH=cam.pixelHeight
    if not screenH or screenH<=0 then return end
    local screenW=cam.pixelWidth or 0
    local rootT=pool.rootTransform or pool.root.transform
    local T=U.Time
    local hasTime=T~=nil
    local fc=T and T.frameCount or 0
    local depth,camVer
    if NativeSourcePart3Mesh and NativeSourcePart3Mesh.EnsureFrameMapper then
        depth,camVer=NativeSourcePart3Mesh.EnsureFrameMapper(cam,rootT)
    else
        depth=cam:WorldToScreenPoint(rootT.position).z;camVer=0
    end
    for itemIdx,item in ipairs(NativeSourcePlaneUI.items) do
        local cfg=item.cfg
        local fs=item.frame_state
        local ms=item.motion_state
        local ns=item.number_state
        local motionDone=(not item.has_inline_motion) and (not ms or ms.all_done==true)
        local skipItem=false
        if hasTime and item.can_settle and motionDone and item._settled_ok
                and item._sw==screenW and item._sh==screenH and item._cver==camVer then
            local period=(fc+itemIdx)//30
            if item._check_period==period then
                skipItem=true
            else
                item._check_period=period
                if item.cg and item.cg.alpha~=0 then item.cg.alpha=0 end
                local g=item.rootImage
                local go=item.go
                if (item.is_strip or (g and g.enabled))
                        and (not go or go.activeInHierarchy~=false) then
                    skipItem=true
                else
                    item._settled_ok=false
                end
            end
        else
            if item.cg and item.cg.alpha~=0 then item.cg.alpha=0 end
            if hasTime and fs and motionDone and not fs.static_start and #item.slots==1 then
                local slot=item.slots[1]
                if not fs.visible then
                    if not slot.part or slot.part.last_active==false then
                        skipItem=true
                    end
                else
                    local curFrame=fs.drawn or fs.index
                    if slot.part and slot.part.last_active==true and slot._last_fs_frame==curFrame
                            and item._sw==screenW and item._sh==screenH and item._cver==camVer
                            and slot.image and slot.image.enabled then
                        skipItem=true
                    end
                end
            elseif hasTime and cfg.number and ns and motionDone and item._num_ok
                    and item._last_ns_ver==ns.layout_ver
                    and item._sw==screenW and item._sh==screenH and item._cver==camVer then
                local parent=item.numberTransform or item.transform
                if parent and parent.childCount==item.last_child_count then
                    skipItem=true
                end
            end
        end
        if not skipItem then
            local additiveMat=item._mat
            if additiveMat==nil then
                additiveMat=findBlendMaterial(U,item.rootImage,cfg) or false
                item._mat=additiveMat
            end
            local useMat=additiveMat or nil
            local parentActive=true
            if item.transform and item.transform.gameObject and item.transform.gameObject.activeInHierarchy==false then
                parentActive=false
            elseif item.rootImage and item.rootImage.gameObject and item.rootImage.gameObject.activeInHierarchy==false then
                parentActive=false
            end
            if cfg.number then collectNumberSlots(item,U) end
            local allVisibleOk=parentActive
            local mGeomVer=(ms and ms.geom_ver) or 0
            local fSizeVer=(fs and fs.size_ver) or 0
            local pVer=(NativeUiProjection and NativeUiProjection._stable) or 0
            local projReady=(not NativeUiProjection) or (#NativeUiProjection.items==0) or pVer>2
            for sIdx,slot in ipairs(item.slots) do
                local g=slot.is_raw and slot.raw or slot.image
                local goActive=true
                if cfg.number and slot.go and not slot.go.activeSelf then goActive=false end
                if not parentActive or not goActive or not g or not g.enabled then
                    hidePart(slot.part)
                    slot._last_fs_frame=nil
                    if not cfg.number then allVisibleOk=false end
                else
                    local c=g.color
                    local a=math.max(0,math.min(255,math.floor(c.a*255+0.5)))
                    if a<=0 then
                        hidePart(slot.part)
                        slot._last_fs_frame=nil
                        if not cfg.number then allVisibleOk=false end
                    else
                        local ptsBuf=slot._pts
                        if not ptsBuf then ptsBuf={{0,0},{0,0},{0,0},{0,0}};slot._pts=ptsBuf end
                        local points
                        if hasTime and item.can_cache_rect and slot._pts_valid
                                and slot._pts_sw==screenW and slot._pts_sh==screenH and slot._pts_cver==camVer
                                and slot._pts_mver==mGeomVer and slot._pts_fver==fSizeVer and slot._pts_pver==pVer then
                            points=ptsBuf
                        else
                            points=rectToPlanePoints(slot.rect,item.uiCam,screenH,U,ptsBuf)
                            if points and hasTime and item.can_cache_rect and projReady then
                                slot._pts_valid=true
                                slot._pts_sw=screenW;slot._pts_sh=screenH;slot._pts_cver=camVer
                                slot._pts_mver=mGeomVer;slot._pts_fver=fSizeVer;slot._pts_pver=pVer
                            else
                                slot._pts_valid=false
                            end
                        end
                        local tint=slot._tint
                        if not tint then tint={255,255,255,255};slot._tint=tint end
                        tint[1]=math.max(0,math.min(255,math.floor(c.r*255+0.5)))
                        tint[2]=math.max(0,math.min(255,math.floor(c.g*255+0.5)))
                        tint[3]=math.max(0,math.min(255,math.floor(c.b*255+0.5)))
                        tint[4]=a
                        if slot.is_raw then
                            local tex=g.texture
                            if not points or not tex then
                                hidePart(slot.part)
                                allVisibleOk=false
                            else
                                local uvr=g.uvRect
                                if not slot.part then
                                    slot.part=NativeSourcePart3Mesh.NewRaw(
                                        pool.root,
                                        'legacy-plane-ui-'..tostring(item.handle)..'-'..sIdx,
                                        tex,uvr,cfg.order,useMat
                                    )
                                end
                                NativeSourcePart3Mesh.UpdateRaw(slot.part,points,plane,cam,rootT,depth,tint,tex,uvr)
                            end
                        else
                            local sprite=cfg.solid and ensureWhiteSprite(U) or g.sprite
                            if not points or not sprite then
                                hidePart(slot.part)
                                slot._last_fs_frame=nil
                                if not cfg.number then allVisibleOk=false end
                            else
                                if not slot.part then
                                    slot.part=NativeSourcePart3Mesh.NewSprite(
                                        pool.root,
                                        'legacy-plane-ui-'..tostring(item.handle)..'-'..sIdx,
                                        sprite,
                                        cfg.order,
                                        useMat
                                    )
                                end
                                NativeSourcePart3Mesh.UpdateSprite(slot.part,points,plane,cam,rootT,depth,tint,sprite)
                                if fs then slot._last_fs_frame=fs.drawn or fs.index end
                            end
                        end
                    end
                end
            end
            item._sw=screenW;item._sh=screenH;item._cver=camVer
            if item.can_settle and motionDone then item._settled_ok=allVisibleOk end
            if cfg.number and ns and motionDone then
                item._num_ok=parentActive
                item._last_ns_ver=ns.layout_ver
            end
        end
    end
end
