"""Create synthetic test data in a dedicated, external build directory."""
import os
import subprocess
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

repo = Path(__file__).resolve().parents[1]
build = Path(os.environ["SODARA_BUILD"]).resolve()
if repo in (build, *build.parents):
    raise ValueError("Choose an external build directory")
root = build / "samples"
root.mkdir(exist_ok=True)
os.chdir(root)
im = Image.new("RGB", (1290, 940), "white")
draw = ImageDraw.Draw(im)
lines = ["本地文档识别测试", "文档编号  OCR-2026-1217", "项目名称  中文文字提取",
         "会议时间  2026年12月17日", "合计金额  1,280.50 元", "Offline OCR Test 1234567890"]
for i, line in enumerate(lines):
    font = ImageFont.truetype("/System/Library/Fonts/PingFang.ttc", 62 if not i else 47)
    draw.text((80, 80 + 130 * i), line, fill="#101920", font=font)
im.save("test.png")
im.save("test.pdf", save_all=True, append_images=[im], resolution=150)
Path("text.txt").write_text("本地文档提取验证\nDocument 88888\n", encoding="utf-8")
subprocess.run(["textutil", "-convert", "docx", "text.txt"], check=True)
with open("layer.pdf", "wb") as output:
    subprocess.run(["cupsfilter", "-m", "application/pdf", "text.txt"], stdout=output, check=True)
subprocess.run(["sips", "-s", "format", "heic", "test.png", "--out", "test.heic"], check=True)
subprocess.run(["swift", "-module-cache-path", str(build / "build/icon-cache"),
                str(repo / "scripts/fixtures.swift")], check=True)
from zipfile import ZipFile,ZIP_DEFLATED
im=Image.open('test.png')
im.save("pages.tiff",save_all=True,append_images=[im])
im.save('test.jpg')
im.save('test.webp')
with ZipFile('grid.docx','w',ZIP_DEFLATED) as z:
 z.writestr('word/document.xml','<w:document xmlns:w="w" xmlns:a="a" xmlns:r="r"><w:body><w:tbl><w:tr><w:tc><w:p><w:r><w:t>项目</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>金额</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p><a:blip r:embed="item"/></w:p></w:body></w:document>')
 z.writestr('word/_rels/document.xml.rels','<Relationships><Relationship Id="item" Target="media/1.png"/></Relationships>')
 z.write("test.png","word/media/1.png")
def img(w,h,lines,name,mode='page',table=False):
 im=Image.new('RGB',(w,h),'white');d=ImageDraw.Draw(im)
 for x,y,s in lines:
  d.text((x,y),s,fill='black',font=ImageFont.truetype('/System/Library/Fonts/PingFang.ttc',40))
 if table:
  for x in [10,300,530,790]: d.line((x,10,x,280),fill='black',width=3)
  for y in [10,100,190,280]:d.line((10,y,790,y),fill='black',width=3)
 im.save(name+'.png')
img(800,290,[(40+250*(i%3),25+90*(i//3),s) for i,s in enumerate(['项目','数量','金额','图书','12','360.00','文具','20','150.00'])],'table','table',True)
img(560,140,[(30,35,'E = mc² + 123')],'formula','formula')
img(1100,580,[(30+c*530,25+r*90,('左栏文档内容' if c==0 else '右栏测试信息')+str(r+1)) for c in [0,1] for r in range(5)],'columns')
