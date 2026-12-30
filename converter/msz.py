"""MSZ in, one MSP beside it. Intermediate extraction is always temporary."""
from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
import stat
import tempfile
import zipfile

from .common import FROZEN, ROOT, font_bank, lua, skin_class, skin_info_payload
from .mui import parse,is_key_scene_definition
from .contracts import audit as audit_contracts
from .output_contract import check_output, require_native_key_backend, validate_native_key_package
from .package_resources import (member_parts, record_path, rewrite_runtime_files,
                                runtime_resources, validate_resources)

CALLBACKS = ('CanPlay', 'OnProcessNote', 'Init', 'Update', 'OnRetry', 'OnInput',
             'OnHit', 'OnDrawNote', 'OnNoteMove', 'ReportCustomInfo')

# These have an emitted implementation but still lack full equivalence proof.
# Everything else is a conversion failure, including future unknown errors.
# In particular parser/include/directive errors must never become a partial MSP.
ACCEPTANCE_GATES = frozenset({
    'lifetime-research-only','scene-draw-order','native-key-judge',
    'chart-time-quantization','note-lifecycle','number-value-lifecycle',
    'hp-clock','touch-runtime','font-face','text-player-semantics',
    'sound-clock','bar-travel','fixed-uv-runtime','chord-runtime',
    'musicbar-lifecycle','text-variable-semantics','play-plane-runtime',
})


def extract_skin(source, destination):
    check_output(destination)
    with zipfile.ZipFile(source) as archive:
        seen = {};paths={}
        entries = []
        total = 0
        for info in archive.infolist():
            name = info.orig_filename
            if not info.flag_bits & 0x800:
                # Old exporters sometimes wrote UTF-8/GBK without the ZIP UTF-8 flag.
                raw = name.encode('cp437')
                for encoding in ('utf-8', 'gb18030'):
                    try:
                        name = raw.decode(encoding)
                        break
                    except UnicodeError:
                        continue
            name = name.replace('\\', '/')
            parts = PurePosixPath(name).parts
            if (not parts or name.startswith('/') or PureWindowsPath(name).drive or
                    any(p in ('.', '..') or any(c in '<>:"|?*' or ord(c)<32 for c in p) or p.endswith((' ', '.')) or
                        re.fullmatch(r'(?i)(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?', p)
                        for p in parts)):
                raise ValueError(f'MSZ 内含非法路径：{name}')
            if (stat.S_ISLNK(info.external_attr >> 16)
                    or info.flag_bits & 1 or info.external_attr & stat.FILE_ATTRIBUTE_REPARSE_POINT):
                raise ValueError(f'MSZ 内含链接或加密文件，无法读取：{name}')
            member_parts('/'.join(parts))
            identity=record_path(paths,parts,info.is_dir(),allow_duplicate=True)
            previous=seen.get(identity)
            if previous is not None and previous[1]!=info.is_dir():
                raise ValueError(f'MSZ 内含文件与目录冲突：{name}')
            target=previous[0] if previous is not None else destination.joinpath(*parts)
            seen[identity]=(target,info.is_dir())
            total += info.file_size
            if total > 2 * 1024**3 or len(entries) >= 50000:
                raise ValueError('MSZ 解包超过 2 GiB 或 50000 文件，已停止')
            entries.append((info, target))
        if shutil.disk_usage(destination).free < total + 256 * 1024**2:
            raise ValueError('工作磁盘可用空间不足，未开始解包')
        written=set()
        for info, target in entries:
            if not target.resolve().is_relative_to(destination.resolve()):
                raise ValueError('MSZ 解包路径越界')
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                # Original 0x6124cd..0x612510 opens each entry with "wb";
                # later archive entries replace earlier files. Only overwrite
                # files created in THIS extraction; preexisting files retain
                # the original exclusive-create protection.
                with archive.open(info) as incoming, target.open('wb' if target in written else 'xb') as outgoing:
                    shutil.copyfileobj(incoming, outgoing)
                written.add(target)
    return _locate_skin_root(destination)


def rewrite_message(message, replacements):
    for field, value in message.ListFields():
        repeated=field.is_repeated if hasattr(field,'is_repeated') else field.label==field.LABEL_REPEATED
        if field.type == field.TYPE_MESSAGE:
            for item in value if repeated else (value,):
                rewrite_message(item, replacements)
        elif field.type == field.TYPE_STRING and field.name in ('file','filebase','cover'):
            if repeated:
                for i, item in enumerate(value):
                    value[i] = replacements.get(item, item)
            else:
                setattr(message, field.name, replacements.get(value, value))


def combine(compiled, target, title, platform_entries=None):
    """One native SkinFile; separate handles/resources and a per-chart dispatcher."""
    require_native_key_backend()
    target.mkdir()
    SkinFile = skin_class()
    merged = SkinFile()
    runtimes = []
    runtime_factories = {}
    runtime_definitions = []
    all_handles = []
    platform_handles = {'windows': [], 'android': []}
    shared_resources = {}
    for keys, folder, report in compiled:
        entry_platforms = [p for p, entries in (platform_entries or {}).items() if keys in entries.values()]
        skin = SkinFile.FromString((folder / 'info.asm').read_bytes())
        if not runtimes:
            merged.CopyFrom(skin)
            del merged.modules[:]
        prefix = f'k{keys}_'
        excluded = {'info.asm', 'info.json', 'info.decoded.json', 'legacy.lua',
                    'legacy-ir.json', 'conversion-report.json', '测试说明.txt'}
        omitted=set(report.get('omitted_package_resources',[]))
        replacements = {}
        for resource in folder.rglob('*'):
            if not resource.is_file() or resource.name in excluded:
                continue
            relative = resource.relative_to(folder).as_posix()
            if relative in omitted:continue
            # Equal bytes with equal extensions are interchangeable resources.
            # Keep handles separate, but share font banks, PNGs and audio across
            # Key entries instead of multiplying them by the number of modes.
            identity = (resource.suffix.lower(), hashlib.sha256(resource.read_bytes()).digest())
            renamed = shared_resources.get(identity, prefix + relative)
            replacements[relative] = renamed
            if identity in shared_resources:
                continue
            shared_resources[identity] = renamed
            output = target / renamed
            output.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(resource), output)
        for module in skin.modules:
            replacements[module.meta.desc] = prefix + module.meta.desc
        rewrite_message(skin, replacements)
        for module in skin.modules:
            # Only the selected Key entry's Init/Update may make visuals visible.
            module.param.alpha = 0
            # Hidden native value/fill helpers are instantiated components
            # too. Leaving them active keeps other Key/platform branches
            # running even though their visible graphics are disabled.
            all_handles.append(module.meta.desc)
            for platform in entry_platforms:
                platform_handles[platform].append(module.meta.desc)
            if len(entry_platforms) == 1:
                # SkinRuntime.Prepare filters scene Platform before factories,
                # watchers and canvases are created. Hiding another platform's
                # GameObjects in Init is too late to avoid that native work.
                module.scenes.add(source=6, flag=0, valint={'windows': 1, 'android': 3}[entry_platforms[0]])
            merged.modules.add().CopyFrom(module)
        header, original = (folder / 'legacy.lua').read_text(encoding='utf-8').split('\n', 1)
        # Retain the emitted Lua's numeric keys (notes/glyphs) and string keys
        # (texture states). A JSON round trip would turn both into strings.
        literals = {lua(k): lua(v) for k, v in replacements.items()}
        header = re.sub(r'"(?:\\.|[^"\\])*"', lambda m: literals.get(m[0], m[0]), header)
        if not runtimes:
            merged.meta.cover = replacements.get(merged.meta.cover, merged.meta.cover)
        # Every entry needs its own mutable state, not another copy of the
        # same program. Share only byte-identical runtime code; PROFILE and
        # callback locals are created afresh inside each constructor call.
        # Runtime variants (e.g. bar/musicbar) remain separate constructors.
        constructor = runtime_factories.get(original)
        if constructor is None:
            constructor = f'buildRuntime{len(runtime_factories) + 1}'
            runtime_factories[original] = constructor
            runtime_definitions.append('local function ' + constructor + '(PROFILE)\nlocal ' +
                ','.join(CALLBACKS) + '\n' + original + '\nreturn {' +
                ','.join(f'{name}={name}' for name in CALLBACKS) + '}\nend\n')
        factory = (f'builders[{lua(keys)}]=function()\n' + header +
                   '\nreturn ' + constructor + '(PROFILE)\nend\n')
        runtimes.append(factory)
    merged.meta.title = title + ' · Key 移植'
    # Native SupportPlayMode treats key=0 as a wildcard. Do not mislabel 4K as 6K.
    merged.meta.key.keys = 0
    merged.meta.script = 'legacy.lua'
    (target / 'info.asm').write_bytes(merged.SerializeToString(deterministic=True))
    (target / 'info.json').write_text(json.dumps({'title': merged.meta.title, 'desc': merged.meta.desc,
        'creator': merged.meta.creator, 'version': merged.meta.minver, 'mode': 0, 'key': 0,
        'feature': 3, 'cover': merged.meta.cover, 'skinid': 0, 'updatedTime': 0, 'special': None}, ensure_ascii=False), encoding='utf-8')
    dispatcher = (Path(__file__).parent / 'multi_key.lua').read_text(encoding='utf-8')
    (target / 'legacy.lua').write_text('local builders={}\nlocal platformEntries='+lua(platform_entries)+'\nlocal platformHandles='+lua(platform_handles if platform_entries else None)+'\nlocal handles=' + lua(all_handles) + '\n' +
        '\n'.join(runtime_definitions) + '\n' + '\n'.join(runtimes) + '\n' + dispatcher, encoding='utf-8')


def compile_package(skin, counts, base, *, input_name, input_sha256, progress=lambda message: None, runtime_phase_profile=False, native_musicbar_camera_local_candidate=False,native_ui_atlas_candidate=False,native_packed_mesh_candidate=False,native_canvas_text_candidate=False,native_numeric_float_candidate=False,native_combined_position_candidate=False,native_frame_mesh_candidate=False,native_dynamic_mesh_candidate=False,native_carrier_window_candidate=False,native_instruction_profile_candidate=False,native_ui_schedule_candidate=False,native_note_layout_candidate=False,native_math_module=None,native_transform_submit_candidate=False,native_vertex_upload_candidate=False,native_text_read_candidate=False,native_ui_submit_candidate=False,native_retained_text_candidate=False,native_stable_text_basis_candidate=False,native_plane_text_candidate=False,native_font_outline_candidate=False):
    """One post-extraction compiler for the MSZ app and immutable corpus probes."""
    require_native_key_backend()
    compiled = []
    declared_counts=list(counts);omitted=[];plans=[]
    platform_entries={'windows':{},'android':{}};windows_documents={};entry_metadata={}
    for platform in platform_entries:
        for keys in counts:
            document=parse(skin,keys,1024/600,logical_height=600,platform=platform)
            if platform=='windows':windows_documents[keys]=document
            if not any(is_key_scene_definition(e) for e in document.elements.values()) and not any(i.severity=='error' for i in document.issues):
                omitted.append({'keys':keys,'platform':platform,'reason':f'no-active-{platform}-elements','files':document.files,
                    'issues':[vars(i) for i in document.issues],
                    'message':f'{keys}K 在 {platform} 分支没有皮肤元素，未生成该入口'})
                progress('提示：'+omitted[-1]['message'])
                continue
            if platform=='android' and document==windows_documents[keys] and keys in platform_entries['windows']:
                platform_entries[platform][keys]=keys
                continue
            entry_id=keys if platform=='windows' else f'android_{keys}'
            platform_entries[platform][keys]=entry_id
            entry_metadata[entry_id]=(keys,platform)
            plans.append((entry_id,platform,keys,document))
    # Audit every platform before compiling font banks or image resources.
    for _,platform,keys,document in plans:
        audit_contracts(document)
        fatal=[i for i in document.issues if i.severity=='error' and i.code not in ACCEPTANCE_GATES]
        if fatal:raise ValueError(f'{platform} {keys}K 无法转换：'+'\n'.join(i.message for i in fatal))
    font_build_context=None
    if not native_font_outline_candidate:
        from .font_storage import plan_font_storage
        font_build_context=plan_font_storage([row[3] for row in plans],font_bank(),base/'font-storage-plan',progress=progress)
    for entry_id,platform,keys,document in plans:
        from .preview import compile_preview
        progress(f'正在转换 {platform} {keys}K…')
        folder = base / f'key-{entry_id}'
        report = compile_preview(skin, folder, keys, archive_input=True, runtime_phase_profile=runtime_phase_profile,native_musicbar_camera_local_candidate=native_musicbar_camera_local_candidate,native_ui_atlas_candidate=native_ui_atlas_candidate,native_packed_mesh_candidate=native_packed_mesh_candidate,native_canvas_text_candidate=native_canvas_text_candidate,native_numeric_float_candidate=native_numeric_float_candidate,native_combined_position_candidate=native_combined_position_candidate,native_frame_mesh_candidate=native_frame_mesh_candidate,native_dynamic_mesh_candidate=native_dynamic_mesh_candidate,native_carrier_window_candidate=native_carrier_window_candidate,native_instruction_profile_candidate=native_instruction_profile_candidate,native_ui_schedule_candidate=native_ui_schedule_candidate,native_note_layout_candidate=native_note_layout_candidate,native_math_module=native_math_module,native_transform_submit_candidate=native_transform_submit_candidate,native_vertex_upload_candidate=native_vertex_upload_candidate,native_text_read_candidate=native_text_read_candidate,native_ui_submit_candidate=native_ui_submit_candidate,native_retained_text_candidate=native_retained_text_candidate,native_stable_text_basis_candidate=native_stable_text_basis_candidate,native_plane_text_candidate=native_plane_text_candidate,source_platform=platform,native_font_outline_candidate=native_font_outline_candidate,font_build_context=font_build_context,progress=progress)
        # Structural/resource failures must not be packaged as a usable skin.
        fatal = [issue for issue in report['issues']
                 if issue['severity'] == 'error' and issue['code'] not in ACCEPTANCE_GATES]
        if fatal:
            raise ValueError(f'{platform} {keys}K 无法转换：' + '\n'.join(i['message'] for i in fatal))
        compiled.append((entry_id, folder, report))
    if not compiled:
        raise ValueError('此 MSZ 的 Windows / Android 分支没有任何可用 Key 皮肤入口')
    counts=sorted({entry_metadata[entry_id][0] for entry_id,_,_ in compiled})
    platform_dispatch=platform_entries['windows']!=platform_entries['android']
    package = base / 'package'
    if len(compiled) == 1 and not platform_dispatch:
        package = compiled[0][1]
        metadata = skin_class().FromString((package / 'info.asm').read_bytes())
        if not (skin / 'preview.json').is_file():
            metadata.meta.title = Path(input_name).stem + f' · {counts[0]}K 移植'
            (package / 'info.asm').write_bytes(metadata.SerializeToString(deterministic=True))
            info = json.loads((package / 'info.json').read_text(encoding='utf-8'))
            info['title'] = metadata.meta.title
            (package / 'info.json').write_text(json.dumps(info, ensure_ascii=False), encoding='utf-8')
    else:
        combine(compiled, package, Path(input_name).stem, platform_entries if platform_dispatch else None)
    entries = []
    for entry_id, _, report in compiled:
        keys,platform=entry_metadata[entry_id]
        entry = {k: v for k, v in report.items() if k not in ('archive', 'source', 'files')}
        entry['source'] = input_name + f'!/script-key-{keys}K.mui'
        entry['platforms']=[p for p,m in platform_entries.items() if m.get(keys)==entry_id]
        entries.append(entry)
    receipt = {'input_name': input_name, 'input_sha256':input_sha256, 'keys': counts, 'one_to_one_verified': False,
               'declared_source_keys':declared_counts,'omitted_source_entries':omitted,
               'platform_keys':{p:sorted(m) for p,m in platform_entries.items()},
               'info_sha256': hashlib.sha256((package / 'info.asm').read_bytes()).hexdigest(),
               'diagnostic_phase_profiling':bool(runtime_phase_profile or native_instruction_profile_candidate),
               'native_render_verified_for_this_package': False,
               'limitations': 'MC / mania OSU，最多 16384 个音符',
               'entries': entries,
               'font_storage_plan':font_build_context['report'] if font_build_context else None}
    (package / 'conversion-report.json').write_text(json.dumps(receipt, ensure_ascii=False, indent=2), encoding='utf-8', newline='\n')
    return package


def merge_native_ui_branch(data, branch, platform, expected_config=None):
    """Keep the runtime configuration as well as the platform UI entries.

    Source queues and LN hit handlers are selected by these top-level keys.
    Dropping them emits event code without its required native adapter. Refuse
    different platform configurations instead of silently choosing one.
    """
    if not isinstance(data,dict) or not isinstance(branch,dict):
        raise ValueError('Native UI merge requires mapping data and branch')
    config={key:value for key,value in branch.items() if key not in ('entries','configs')}
    if expected_config is not None and config!=expected_config:
        raise ValueError('Windows/Android 原生 UI 配置不一致，不能静默丢弃')
    data.update(copy.deepcopy(config))
    prefix=platform+'_'
    entries=data.setdefault('entries',[])
    for row in branch.get('entries',[]):
        clone=copy.deepcopy(row)
        clone['handle']=prefix+clone['handle']
        entries.append(clone)
    return copy.deepcopy(config)


def _aspect_intervals(thresholds):
    points=sorted({round(float(t),6) for _,t in thresholds if t>0})
    if not points:
        return [((),1024/600,'')]
    boundaries=[p+1e-4 for p in points]
    def pick_sample(low,high):
        for candidate in (1024/600,16/9,4/3,16/10,19.5/9):
            if (low is None or candidate>low+1e-6) and (high is None or candidate<=high):
                return candidate
        if low is None:return max(0.75,high*0.9)
        if high is None:return low+0.15
        return (low+high)*0.5
    rows=[]
    for idx in range(len(points)+1):
        low=None if idx==0 else points[idx-1]
        high=None if idx==len(points) else points[idx]
        conds=[]
        if idx>0:conds.append(('large',boundaries[idx-1]))
        if idx<len(points):conds.append(('less',boundaries[idx]))
        rows.append((tuple(conds),pick_sample(low,high),f'a{idx}'))
    return rows


def _tag_package_title(package, input_name, label):
    combined=skin_class()()
    combined.ParseFromString((package/'info.asm').read_bytes())
    combined.meta.title=f'{Path(input_name).stem} ({label})'
    binary=combined.SerializeToString(deterministic=True)
    (package/'info.asm').write_bytes(binary)
    info=json.loads((package/'info.json').read_text(encoding='utf-8'))
    info['title']=combined.meta.title
    (package/'info.json').write_text(json.dumps(info,ensure_ascii=False),encoding='utf-8')
    receipt=json.loads((package/'conversion-report.json').read_text(encoding='utf-8'))
    receipt['info_sha256']=hashlib.sha256(binary).hexdigest()
    (package/'conversion-report.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2),encoding='utf-8',newline='\n')


def _assemble_single_key_package(branch_entries, package, keys, input_name, input_sha256, *, basic_script, title_suffix=''):
    package.mkdir(parents=True,exist_ok=True)
    combined=type(branch_entries[0][6])();data={'entries':[],'configs':[]};reports=[];configurations=[]
    ui_branches=[]
    for index,(platform,platform_id,aspect_conds,aspect_tag,folder,report,entry) in enumerate(branch_entries):
        if index==0:combined.meta.CopyFrom(entry.meta)
        renames=merge_native_resources(entry,folder,package)
        if index==0 and combined.meta.cover:
            combined.meta.cover=renames.get(combined.meta.cover,combined.meta.cover)
        elif not combined.meta.cover and entry.meta.cover:
            combined.meta.cover=renames.get(entry.meta.cover,entry.meta.cover)
        prefix=f'{platform}_{aspect_tag}_' if aspect_tag else f'{platform}_'
        for module in entry.modules:
            clone=combined.modules.add();clone.CopyFrom(module);rewrite_message(clone,renames)
            clone.meta.desc=prefix+clone.meta.desc
            clone.scenes.add(source=6,valint=platform_id)
            for op,boundary in aspect_conds:
                clone.scenes.add(source=5,flag=2 if op=='large' else 3,valdbl=boundary)
        for definition in entry.defs:
            prior=next((d for d in combined.defs if d.type==definition.type),None)
            if prior is None:combined.defs.add().CopyFrom(definition)
            elif prior.SerializeToString()!=definition.SerializeToString():
                raise ValueError('原生默认组件的平台定义不一致，不能静默丢弃：'+str(definition.type))
        for value in entry.disabled:
            if value not in combined.disabled:combined.disabled.append(value)
        branch_cfg=None
        if (folder/'native_ui.json').is_file():
            handle_renames={module.meta.desc:prefix+module.meta.desc for module in entry.modules}
            branch=rewrite_native_ui_resources(json.loads((folder/'native_ui.json').read_text(encoding='utf-8')),renames)
            branch=rewrite_native_ui_handles(branch,handle_renames)
            branch_cfg={key:value for key,value in branch.items() if key not in ('entries','configs')}
            for row in branch.get('entries',[]):
                data['entries'].append(copy.deepcopy(row))
            ui_branches.append(index)
        configurations.append((platform,platform_id,aspect_conds,prefix,entry.meta.key,branch_cfg))
        reports.append(report)
    if ui_branches and len(ui_branches)!=len(branch_entries):
        raise ValueError('Windows/Android 原生 UI 分支缺失，不能静默合并')
    if len({c[4].use3_d for c in configurations})>1:
        from .native_multikey import configure_mixed_projection
        configure_mixed_projection(combined,[c[5] for c in configurations])
    if ui_branches:
        first_cfg=configurations[0][5]
        data.update(copy.deepcopy(first_cfg))
        configs_differ=any(c[5]!=first_cfg for c in configurations)
    else:
        configs_differ=False
    combined.meta.title=Path(input_name).stem+title_suffix
    meta_differs=len({meta.SerializeToString() for _,_,_,_,meta,_ in configurations})>1
    if meta_differs or configs_differ:
        if meta_differs:
            combined.meta.key.lock_scale=False;combined.meta.key.lock3_d=False
        for platform,platform_id,aspect_conds,prefix,meta,branch_cfg in configurations:
            marker=combined.modules.add(usage=99,type=5004);marker.meta.desc=prefix+'configuration'
            marker.param.alpha=0;marker.param.layer=4;marker.image.color='#FFFFFF';marker.image.width=marker.image.height=1
            marker.scenes.add(source=6,valint=platform_id)
            for op,boundary in aspect_conds:
                marker.scenes.add(source=5,flag=2 if op=='large' else 3,valdbl=boundary)
            cfg_row={'marker':marker.meta.desc,'scale':meta.scale,'judge':meta.judge_pos,'angle':meta.angle}
            if configs_differ and branch_cfg is not None:
                cfg_row['branch_config']=branch_cfg
            data['configs'].append(cfg_row)
    combined.meta.ClearField('script')
    if data['entries'] or data['configs'] or any(key not in ('entries','configs') for key in data):
        combined.meta.script='native_ui.lua'
        (package/'native_ui.json').write_text(json.dumps(data,ensure_ascii=False,allow_nan=False),encoding='utf-8')
        (package/'native_ui.lua').write_bytes(basic_script(data))
    (package/'info.asm').write_bytes(combined.SerializeToString(deterministic=True))
    (package/'info.json').write_text(json.dumps(skin_info_payload(combined.meta,keys),ensure_ascii=False),encoding='utf-8')
    receipt={'input_name':input_name,'input_sha256':input_sha256,'keys':[keys],
             'platform_keys':{platform:[keys] for platform,*_ in configurations},
             'render_backend':'native_key','free':False,'script':'ordinary UI only',
             'chart_source_read_by_skin':any(r.get('chart_source_read_by_skin',False) for r in reports),
             'private_visual_fields_used':any(r.get('private_visual_fields_used',False) for r in reports),
             'custom_note_clock':False,'custom_judge':False,
             'score_eligibility_modified':False,'full_acceptance':False,
             'one_to_one_verified':False,'native_render_verified_for_this_package':False,
             'skin_upload_verified':False,'normal_score_submission_verified':False,
             'entries':reports,'info_sha256':hashlib.sha256((package/'info.asm').read_bytes()).hexdigest()}
    (package/'conversion-report.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2),encoding='utf-8',newline='\n')
    return package


def compile_normal_packages(skin, counts, base, *, input_name, input_sha256, progress=lambda message: None):
    """Compile every source-defined Key, platform and aspect into a single MSP."""
    from .assets import PngEncoder
    from .native_key import compile_native_key_skin, basic_script
    from .native_multikey import assemble_native_branches
    counts=list(counts)
    if not counts or any(type(k) is not int or not 1 <= k <= 64 for k in counts):
        raise ValueError('Key 键数必须在 1 到 64 之间')
    if len(set(counts))!=len(counts):raise ValueError('重复的 Key 入口')
    check_output(base)
    base=Path(base);base.mkdir(parents=True,exist_ok=True)
    compiled={};errors={};font_context={}
    encode_png=PngEncoder()
    platforms=('windows','android')
    def compile_branch(keys,platform,ratio,tag):
        folder=base/f'native-{keys}-{platform}{tag}'
        kwargs={'source_platform':platform,'progress':progress,'font_build_context':font_context,
                'encode_png':encode_png}
        if platform=='android':kwargs['phone_predicate']=True
        report=compile_native_key_skin(skin,folder,keys,ratio,**kwargs)
        issues=native_export_issues(report)
        if issues:raise ValueError('; '.join(i['message'] for i in issues))
        return folder,report

    total = len(counts) * len(platforms)
    for key_index, keys in enumerate(counts):
        for platform_index, platform in enumerate(platforms):
            current = key_index * len(platforms) + platform_index + 1
            progress(f'转换 {keys}K {platform} ({current}/{total})')
            try:
                default=compile_branch(keys,platform,1024/600,'')
                variants=[]
                for conditions,ratio,tag in _aspect_intervals(default[1].get('aspect_thresholds',())):
                    folder,report=default
                    if tag and abs(ratio-1024/600)>1e-9:
                        try:folder,report=compile_branch(keys,platform,ratio,'-'+tag)
                        except (ValueError,FileNotFoundError) as exc:
                            if '原定义缺少 note-1' not in str(exc):raise
                            report=copy.deepcopy(report)
                            report['aspect_fallback']=True
                            progress(f'提示：{keys}K {platform} {tag} 缺少音符定义，沿用该平台默认宽高比配置')
                    variants.append((conditions,tag,folder,report))
                compiled[keys,platform]=variants
            except (ValueError,FileNotFoundError) as exc:
                errors[keys,platform]=str(exc)

    # A platform missing its note definition can share the other platform's
    # compiled resources. Metadata and UI names are rewritten only in memory.
    for (keys,platform),reason in list(errors.items()):
        other='android' if platform=='windows' else 'windows'
        if '原定义缺少 note-1' in reason and (keys,other) in compiled:
            compiled[keys,platform]=[(cond,tag,folder,dict(report,mirrored_from=other))
                for cond,tag,folder,report in compiled[keys,other]]
            del errors[keys,platform]
            progress(f'提示：{keys}K {platform} 缺少音符定义，沿用 {other} 配置')
    if errors:
        raise ValueError('转换失败：'+'\n'.join(f'{p} {k}K: {msg}' for (k,p),msg in sorted(errors.items())))

    rows=[]
    for keys in counts:
        for platform in platforms:
            for conditions,tag,folder,report in compiled[keys,platform]:
                branch=dict(report,source_platform=platform,keys=keys)
                if tag:branch['aspect_tag']=tag
                rows.append((keys,platform,conditions,tag,folder,branch))
    progress('合并皮肤资源')
    if len(counts)>1:
        package=assemble_native_branches(rows,base/'native-package',input_name=input_name,input_sha256=input_sha256)
    else:
        skin_type=skin_class()
        entries=[(platform,1 if platform=='windows' else 3,conditions,tag,folder,report,
                  skin_type.FromString((folder/'info.asm').read_bytes()))
                 for _,platform,conditions,tag,folder,report in rows]
        package=_assemble_single_key_package(entries,base/'native-package',counts[0],input_name,input_sha256,
                                             basic_script=basic_script)
    return [('',package)]


def compile_normal_package(skin, counts, base, *, input_name, input_sha256, progress=lambda message: None):
    """The ordinary drag/drop compiler, returning one MSP package directory."""
    packages=compile_normal_packages(skin,counts,base,input_name=input_name,input_sha256=input_sha256,progress=progress)
    if len(packages)!=1:
        raise ValueError('原生 Key 转换应生成一个 MSP，实际生成数量异常')
    return packages[0][1]


def native_export_issues(report):
    """Collect blocking issues from each Key branch."""
    blocked={'native-chord-appearance','native-key-projection','native-ui-motion',
        'native-touch-regions','native-musicbar','native-progress-style',
        'native-hold-hit-effect','native-blend-difference'}
    return [issue for issue in report['issues'] if issue['severity']=='error' or issue['code'] in blocked]


def rewrite_native_ui_resources(value, replacements):
    """Rename exact resource values, including runtime-only font/frame files."""
    return rewrite_runtime_files(value,replacements)


def rewrite_native_ui_handles(data, handle_renames):
    """Rewrite only explicit module-handle fields without touching config keywords."""
    if not isinstance(data,dict) or not handle_renames:return copy.deepcopy(data)
    out=copy.deepcopy(data)
    for entry in out.get('entries',()):
        if isinstance(entry,dict):
            h=entry.get('handle')
            if isinstance(h,str) and h in handle_renames:
                entry['handle']=handle_renames[h]
            jc=entry.get('source_judge_counter')
            if isinstance(jc,dict):
                nh=jc.get('number_handle')
                if isinstance(nh,str) and nh in handle_renames:
                    jc['number_handle']=handle_renames[nh]
    for hs in out.get('hitsounds',()):
        if isinstance(hs,dict):
            h=hs.get('handle')
            if isinstance(h,str) and h in handle_renames:
                hs['handle']=handle_renames[h]
    for cfg in out.get('configs',()):
        if isinstance(cfg,dict):
            m=cfg.get('marker')
            if isinstance(m,str) and m in handle_renames:
                cfg['marker']=handle_renames[m]
            bc=cfg.get('branch_config')
            if isinstance(bc,dict):
                cfg['branch_config']=rewrite_native_ui_handles(bc,handle_renames)
    return out


def merge_native_resources(skin, source, destination):
    """Keep referenced resources once, including content-identical frame banks.

    Renaming a frame's file without its filebase breaks the native provider.
    Bank identity includes the numeric suffix, so sparse number fonts retain
    the game's glyph indices. No original source or game files are changed.
    """
    replacements={};wanted=set()
    if skin.meta.cover:wanted.add(skin.meta.cover)
    for module in skin.modules:
        images=[*module.note.images,*module.images.items]
        if module.HasField('image'):images.append(module.image)
        if module.HasField('number'):images.append(module.number)
        for image in images:
            if image.file:wanted.add(image.file)
            if image.filebase:
                prefix=image.filebase
                members=sorted((p for p in source.iterdir() if p.is_file() and
                    re.fullmatch(re.escape(prefix)+r'\d+\.png',p.name)),key=lambda p:p.name)
                if not members:raise ValueError('原生序列资源为空：'+prefix)
                digest=hashlib.sha256()
                for path in members:
                    digest.update(path.name[len(prefix):].encode('utf-8')+b'\0')
                    digest.update(hashlib.sha256(path.read_bytes()).digest())
                canonical='bank-'+digest.hexdigest()[:24]+'-'
                replacements[prefix]=canonical
                for path in members:
                    replacements[path.name]=canonical+path.name[len(prefix):]
                    wanted.add(path.name)
        if module.HasField('sound') and module.sound.file:wanted.add(module.sound.file)
    ui_path=source/'native_ui.json'
    if ui_path.is_file():
        ordinary=json.loads(ui_path.read_text(encoding='utf-8'))
        wanted.update(runtime_resources(ordinary))
    for name in sorted(wanted):
        if len(member_parts(name))!=1:raise ValueError('原生资源名称必须为单个文件名')
        path=source/name
        blob=path.read_bytes()
        target=replacements.setdefault(name,hashlib.sha256(blob).hexdigest()[:24]+path.suffix.lower())
        output=destination/target
        if output.exists():
            if output.read_bytes()!=blob:raise ValueError('原生资源标识冲突：'+target)
        else:output.write_bytes(blob)
    return replacements


def write_package(package, destination):
    """Identical archive contents for the app and corpus validation."""
    check_output(destination)
    package=Path(package)
    resources={file.relative_to(package).as_posix():file for file in _skin_files(package)}
    skin=skin_class().FromString((package/'info.asm').read_bytes())
    scripts={name:resources[name].read_bytes() for name in ('native_ui.lua','native_ui.json') if name in resources}
    validate_native_key_package(skin,resources,scripts)
    if Path(destination).resolve().is_relative_to(package.resolve()):
        raise ValueError('MSP 输出不能放在待打包的目录中')
    receipt=json.loads((package/'conversion-report.json').read_text(encoding='utf-8'))
    # A combined package already excluded each entry's superseded copies.
    # Only a single entry still points at the compiler's original directory.
    omitted=set(receipt['entries'][0].get('omitted_package_resources',[])) if len(receipt['entries'])==1 else set()
    files={name:file for name,file in resources.items()
           if file.name not in {'legacy-ir.json','info.decoded.json','测试说明.txt'} and name not in omitted}
    paths={}
    for name in files:record_path(paths,member_parts(name),False)
    validate_resources(skin,files,scripts,files['info.json'].read_bytes() if 'info.json' in files else None)
    # Never inherit temporary-file mtimes, platform flags or enumeration order.
    # Stream large assets to keep peak memory bounded in the browser too.
    with zipfile.ZipFile(destination, 'w', zipfile.ZIP_DEFLATED) as archive:
        for name, file in sorted(files.items()):
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.create_system = 0
            info.external_attr = 0x20
            info.compress_type = zipfile.ZIP_DEFLATED
            info.file_size = file.stat().st_size
            with file.open('rb') as src, archive.open(info, 'w') as dst:
                shutil.copyfileobj(src, dst, length=1024 * 1024)
    with zipfile.ZipFile(destination) as archive:
        if archive.testzip() is not None:
            raise ValueError('MSP 压缩校验失败')


def _normalized_stem(name: str) -> str:
    stem = name.replace(' ', '_')
    if stem.endswith('.'):
        stem = stem[:-1] + '_'
    return stem or 'skin'


def _temp_work_dir():
    if FROZEN:
        check_output(tempfile.gettempdir())
        return tempfile.TemporaryDirectory(prefix='msz-')
    work = ROOT / 'output'
    check_output(work)
    work.mkdir(exist_ok=True)
    return tempfile.TemporaryDirectory(prefix='msz-', dir=work)


def _skin_files(folder):
    """Inspect links before descending, including Windows directory junctions."""
    pending = [folder]
    while pending:
        for path in pending.pop().iterdir():
            attrs = path.lstat()
            if stat.S_ISLNK(attrs.st_mode) or getattr(attrs, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT:
                raise ValueError(f'皮肤目录包含链接或重解析点：{path.relative_to(folder)}')
            if stat.S_ISDIR(attrs.st_mode):
                pending.append(path)
            elif stat.S_ISREG(attrs.st_mode):
                yield path


def _locate_skin_root(folder: Path):
    roots = {p.parent for p in _skin_files(folder) if re.fullmatch(r'script-key-\d+K\.mui', p.name, re.I)}
    if len(roots) != 1:
        raise ValueError('目录中未找到 Key 皮肤入口（script-key-*K.mui）' if not roots else '目录包含多个皮肤子目录，无法确定要转换的皮肤')
    root = roots.pop()
    counts = sorted({int(p.name.rsplit('-', 1)[1][:-5]) for p in root.iterdir()
                     if p.is_file() and re.fullmatch(r'script-key-\d+K\.mui', p.name, re.I)})
    if not counts:
        raise ValueError('未找到 script-key-*K.mui 入口')
    if counts[0] < 1 or counts[-1] > 64:
        raise ValueError('Key 键数必须在 1 到 64 之间')
    return root, counts


def _file_sha256(path):
    with path.open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256')


def _directory_sha256(root: Path, *, staged=None) -> str:
    digest = hashlib.sha256()
    # Keep the Windows input identity on POSIX (including the browser MEMFS).
    def path_key(path):
        parts = path.relative_to(root).parts
        return tuple(part.lower() for part in parts), parts
    for p in sorted(_skin_files(root), key=path_key):
        if p == staged:
            continue
        rel = p.relative_to(root).as_posix().encode('utf-8')
        digest.update(rel + b'\0')
        digest.update(_file_sha256(p).digest())
    return digest.hexdigest()


def _resolve_msp_target(default_dir: Path, stem: str, suffix: str, output_opt, total_packages: int) -> Path:
    target = default_dir if output_opt is None else Path(output_opt).absolute()
    if output_opt is None or total_packages > 1 or target.is_dir() or target.suffix.lower() != '.msp':
        target = target / f'{stem}{suffix}.msp'
    check_output(target)
    if target.is_dir():
        raise ValueError(f'MSP 输出与现有目录冲突：{target}')
    return target


def batch_conflicts(paths):
    """Plan drag/drop names before the first replacement, including folder inputs."""
    by_target = {}
    for idx, path in enumerate(paths):
        try:
            source = path.resolve(strict=True)
            if not source.is_dir() and source.suffix.lower() != '.msz':
                continue
            stem = _normalized_stem(source.name if source.is_dir() else source.stem)
            target = source.parent / (stem + '.msp')
            by_target.setdefault(target, []).append(idx)
        except (OSError, RuntimeError, ValueError):
            continue  # The normal per-input error includes the original path.
    return {idx: target for target, group in by_target.items() if len(group) > 1 for idx in group}


def _publish(packages, source, stem, output, progress, *, input_sha256, skin_folder=None):
    targets = [(_resolve_msp_target(source.parent, stem, suffix, output, len(packages)), package)
               for suffix, package in packages]
    progress('正在生成 MSP…')
    outputs = []
    for dest, package in targets:
        check_output(dest)
        dest.parent.mkdir(parents=True, exist_ok=True)
        descriptor, name = tempfile.mkstemp(prefix='.msz-', suffix='.tmp', dir=dest.parent)
        os.close(descriptor)
        staged = Path(name)
        try:
            write_package(package, staged)
            if skin_folder is not None:
                current = _directory_sha256(skin_folder, staged=staged)
            else:
                current = _file_sha256(source).hexdigest()
            if current != input_sha256:
                raise ValueError('转换期间输入内容发生变化，未替换已有 MSP')
            check_output(dest)
            os.replace(staged, dest)
        finally:
            staged.unlink(missing_ok=True)
        outputs.append(dest)
    return outputs[0] if len(outputs) == 1 else outputs


def convert_msz(source, progress=lambda message: None, *, output=None):
    source = Path(source).resolve(strict=True)
    if source.suffix.lower() != '.msz' or not source.is_file():
        raise ValueError('请拖入旧版 .msz 皮肤文件')
    # maV ImportFromFile calculates the Setup path from the MSP basename,
    # while UnzipFileWithName replaces ASCII spaces and a final dot. Both
    # paths must match; preserve the source archive and normalize the output.
    stem = _normalized_stem(source.stem)
    _resolve_msp_target(source.parent, stem, '', output, 1)
    input_sha256 = _file_sha256(source).hexdigest()
    progress('正在读取 MSZ…')
    with _temp_work_dir() as temporary:
        base = Path(temporary)
        extracted = base / 'input'
        extracted.mkdir()
        skin, counts = extract_skin(source, extracted)
        package = compile_normal_package(skin, counts, base, input_name=source.name,
                                         input_sha256=input_sha256, progress=progress)
        packages = [('', package)]
        return _publish(packages, source, stem, output, progress, input_sha256=input_sha256)


def convert_skin_folder(source, progress=lambda message: None, *, output=None):
    source = Path(source).resolve(strict=True)
    if not source.is_dir():
        raise ValueError('请拖入 4.3.7 皮肤文件夹或 .msz 文件')
    stem = _normalized_stem(source.name)
    _resolve_msp_target(source.parent, stem, '', output, 1)
    progress('正在扫描皮肤文件夹…')
    skin, counts = _locate_skin_root(source)
    input_sha256 = _directory_sha256(skin)
    with _temp_work_dir() as temporary:
        base = Path(temporary)
        package = compile_normal_package(skin, counts, base, input_name=source.name,
                                         input_sha256=input_sha256, progress=progress)
        packages = [('', package)]
        return _publish(packages, source, stem, output, progress, input_sha256=input_sha256, skin_folder=skin)


def convert_input(source, progress=lambda message: None, *, output=None):
    path = Path(source).resolve(strict=True)
    if path.is_dir():
        return convert_skin_folder(path, progress=progress, output=output)
    return convert_msz(path, progress=progress, output=output)


def main(argv=None):
    parser = argparse.ArgumentParser(description='将 MSZ 转为同目录 MSP；文件名空格替换为 _ 以兼容原生导入')
    parser.add_argument('files', nargs='+', type=Path)
    args = parser.parse_args(argv)
    from .app import run_batch
    return run_batch(args.files)


if __name__ == '__main__':
    raise SystemExit(main())
