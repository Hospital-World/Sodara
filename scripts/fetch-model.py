"""Build/test cache only. The Mac app uses its own Swift downloader."""
import concurrent.futures, hashlib, json, os, pathlib, subprocess, sys
Path=pathlib.Path
root=Path(os.getenv('SODARA_BUILD',Path.home()/'Library/Caches/SodaraBuild'))
manifest=json.loads((Path(__file__).resolve().parents[1]/'resources/manifests/models.json').read_text())
def good(f,item):
    if not f.is_file() or f.stat().st_size!=item['size']:return False
    checksum=hashlib.sha256()
    with open(f,'rb') as h:
        for block in iter(lambda:h.read(1<<20),b''):checksum.update(block)
    return checksum.hexdigest()==item['sha256']
def download(pair):
    name,item=pair
    target=root/'cache'/name/item['name']
    target.parent.mkdir(parents=True,exist_ok=True)
    if good(target,item):return
    part=target.with_suffix(target.suffix+'.part')
    for domain,rev in [('modelscope.cn/models',item['msRevision']),('huggingface.co',item['revision']),('hf-mirror.com',item['revision'])]:
        url='https://'+domain+'/PaddlePaddle/'+item['repo']+'/resolve/'+rev+'/'+item['path']
        if part.exists() and part.stat().st_size>=item['size'] and not good(part,item):part.unlink()
        print(domain, target.name,flush=True)
        if not good(part,item):
            subprocess.run(['curl','-fsSL','--proto','=https','--retry','2','--speed-limit','8192','--speed-time','35','--connect-timeout','12','-C','-','-o',str(part),url])
        if good(part,item):
            part.replace(target)
            return
    raise RuntimeError('Unable to verify model file '+str(target))
with concurrent.futures.ThreadPoolExecutor(3) as pool:
    list(pool.map(download,[(name,item) for name in (sys.argv[1:] or ['small']) for item in manifest[name]]))
