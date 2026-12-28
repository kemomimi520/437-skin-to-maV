import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import zipfile

from PIL import Image

from converter.native_note_images import hold_body_canvas,hold_body_slice_edges,projected_body_texture
from converter.assets import cocos_premultiplied
from converter.common import skin_class
from converter.msz import convert_msz


class NativeBodyGeometryTests(unittest.TestCase):
    def test_projected_body_checks_both_gutters_and_preserves_single_pixel(self):
        for size in ((16383,1),(1,16383),(0,1),(1,0)):
            with self.subTest(size=size),self.assertRaisesRegex(ValueError,'纹理尺寸'):
                projected_body_texture(Image.new('RGBA',size))
        padded,uv=projected_body_texture(Image.new('RGBA',(1,1),(5,41,200,76)))
        self.assertEqual(padded.size,(3,3))
        self.assertEqual(padded.getcolors(),[(9,(5,41,200,76))])
        self.assertEqual(uv,[1/3,1/3,2/3,2/3])

    def test_offcentre_projected_art_keeps_distinct_head_anchors_on_shared_texture(self):
        with TemporaryDirectory() as tmp:
            src=Path(tmp)/'offcentre.msz'
            img=io.BytesIO();Image.new('RGBA',(6,2),(20,32,184,204)).save(img,format='PNG')
            with zipfile.ZipFile(src,'w') as z:
                z.writestr('art.png',img.getvalue())
                z.writestr('script-key-4K.mui','''@version 4.0.0
note-[1-4]
    type=2
    tex=art.png
    tex2=art.png
    tex3=art.png
    tex4=art.png
    tex5=art.png
    pos=50%-150$100,720
    pos2=50%-150$100,18%
    size=90,30
    anchor=6
note-2
    anchor=8
note-3
    anchor=7
''')
            with zipfile.ZipFile(convert_msz(src)) as z:
                ui=json.loads(z.read('native_ui.json'))
                for branch in ui.get('native_multikey_branches') or [{'data':ui}]:
                    a,b,c,d=branch['data']['scale3_recipes']
                    self.assertEqual([r['anchor'] for r in (a,b,c,d)],[6,8,7,6])
                    self.assertEqual({r['lane_width_720'] for r in (a,b,c,d)},{100})
                    self.assertEqual(a['body_file'],b['body_file'])
                    self.assertNotEqual(a['body_file'],c['body_file'])
                    self.assertGreater(a['head_uv'][0],b['head_uv'][0])
                    self.assertNotEqual(a['head_file'],b['head_file'])
                    self.assertEqual(a['head_file'],d['head_file'])
                    for r in (a,b,c,d):
                        self.assertEqual(r['head_uv'],r['chord_head_uv'])
                        self.assertEqual(r['head_uv'],r['tail_uv'])

    def test_wide_part3_keeps_all_pixels_and_the_original_judgement_spacing(self):
        with TemporaryDirectory() as tmp:
            src=Path(tmp)/'wide.msz'
            pixels=Image.new('RGBA',(7,3))
            pixels.putdata([(x*29,y*80,230-x*9,20+11*x+60*y) for y in range(3) for x in range(7)])
            img=io.BytesIO();pixels.save(img,format='PNG')
            with zipfile.ZipFile(src,'w') as z:
                z.writestr('art.png',img.getvalue())
                for keys in (5,6,7):
                    pos='8%$14%' if keys==7 else f'50%-{80*(keys-1)}$160'
                    z.writestr(f'script-key-{keys}K.mui',f'''@version 4.0.0
note-[1-{keys}]
    type=2
    anchor=7
    toggle=1+2
    tex=art.png
    tex2=art.png
    tex3=art.png
    pos={pos},720
    pos2={pos},18%
    size=168,28.8
    size2=168,28.8
@include >1.74 wide.mui
''')
                z.writestr('wide.mui','note-[1-7]\n size=210,36\n size2=210,36\n')
            with zipfile.ZipFile(convert_msz(src))as z:
                m=json.loads(z.read('conversion-report.json'))
                self.assertFalse(m['free'] or m['custom_judge'] or m['score_eligibility_modified'])
                self.assertFalse(skin_class().FromString(z.read('info.asm')).meta.free)
                ui=json.loads(z.read('native_ui.json'))
                branches=ui['native_multikey_branches']
                self.assertEqual(len(branches),12)
                expected=cocos_premultiplied(pixels)
                for b in branches:
                    data=b['data']
                    self.assertTrue(data['source_visual_pool'] and data['native_frame_driver'])
                    recipes=data['scale3_recipes']
                    self.assertEqual(len(recipes),b['keys'])
                    for i,r in enumerate(recipes):
                        self.assertTrue(r['legacy_projected'])
                        self.assertEqual(r['factory'],'part3')
                        self.assertEqual(r['toggle'],3)
                        self.assertEqual(r['anchor'],7)
                        self.assertEqual(r['head_size'][0],168 if b['aspect_tag']=='a0' else 210)
                        if i:self.assertAlmostEqual(r['end_x']-recipes[i-1]['end_x'],r['lane_width_720'],places=3)
                        if b['keys']!=7:self.assertEqual(r['lane_width_720'],160)
                        self.assertEqual(r['head_size'],r['tail_size'])
                        if b['keys']==7 and b['aspect_tag']=='a0':
                            # 14% at the compiler's 1024/600 sample fits the
                            # fixed canvas. Runtime still scales the centres.
                            self.assertAlmostEqual(r['lane_width_720'],172.032)
                            self.assertIn('x_affine',r)
                            continue
                        self.assertGreater(r['head_size'][0],r['lane_width_720'])
                        with Image.open(io.BytesIO(z.read(r['body_file'])))as body:
                            u,v,x,y=r['body_uv']
                            crop=tuple(round(a*s) for a,s in zip((u,1-y,x,1-v),body.size*2))
                            self.assertEqual(body.crop(crop).size,expected.size)
                            self.assertEqual(body.crop(crop).tobytes(),expected.tobytes())
                            for px in range(body.width):
                                for py in range(body.height):
                                    xy=(max(0,min(6,px-crop[0])),max(0,min(2,py-crop[1])))
                                    self.assertEqual(body.getpixel((px,py)),expected.getpixel(xy))

    def test_native_slice_caps_repeat_edges_without_resampling_original_content(self):
        source=Image.new('RGBA',(2,2))
        source.putdata([(20,100,50,255),(200,12,60,128),(100,10,20,0),(12,14,150,200)])
        result=hold_body_slice_edges(source)
        self.assertEqual(result.size,(2,4))
        self.assertEqual(result.crop((0,1,2,3)).tobytes(),source.tobytes())
        self.assertEqual(result.crop((0,0,2,1)).tobytes(),source.crop((0,0,2,1)).tobytes())
        self.assertEqual(result.crop((0,3,2,4)).tobytes(),source.crop((0,1,2,2)).tobytes())

    def test_two_pixel_body_is_not_rounded_from_ninety_to_one_hundred_units(self):
        image=hold_body_canvas(Image.new('RGBA',(2,2),'white'),width=90,lane_width=100,anchor_x=.5)
        box=image.getbbox()
        self.assertAlmostEqual((box[2]-box[0])/image.width*100,90,delta=.25)
        self.assertEqual(box[0]+box[2],image.width)

    def test_already_exact_texture_is_kept_at_original_density(self):
        original=Image.new('RGBA',(240,10),'white')
        image=hold_body_canvas(original,width=120,lane_width=135,anchor_x=.5)
        self.assertEqual(image.size,(270,10))
        self.assertEqual(image.crop((15,0,255,10)).tobytes(),original.tobytes())

    def test_horizontal_anchor_offset_is_encoded_only_when_it_fits_native_geometry(self):
        image=hold_body_canvas(Image.new('RGBA',(2,2),'white'),width=30,lane_width=100,anchor_x=0)
        box=image.getbbox()
        centre=((box[0]+box[2])/2/image.width-.5)*100
        self.assertAlmostEqual(centre,15,delta=.25)
        with self.assertRaisesRegex(ValueError,'固定轨道矩形'):
            hold_body_canvas(Image.new('RGBA',(2,2),'white'),width=90,lane_width=100,anchor_x=0)

    def test_incommensurate_stepmania_lane_width_does_not_explode_lcm(self):
        image=hold_body_canvas(Image.new('RGBA',(250,202),'white'),width=157.5,lane_width=332.96,anchor_x=.5)
        self.assertLessEqual(max(image.size),16384)
        box=image.getbbox()
        self.assertAlmostEqual((box[2]-box[0])/image.width*332.96,157.5,delta=.25)
        self.assertEqual(box[0]+box[2],image.width)


if __name__=='__main__':unittest.main()
