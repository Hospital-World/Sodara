"""Prepare pinned native build dependencies outside the source checkout."""
import hashlib, json, os, pathlib, subprocess, zipfile
root=pathlib.Path(os.getenv('SODARA_BUILD',pathlib.Path.home()/'Library/Caches/SodaraBuild'))
deps=root/'deps'
deps.mkdir(parents=True,exist_ok=True)

def digest(path):
    with open(path,'rb') as f:
        h=hashlib.sha256()
        for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
        return h.hexdigest()

def fetch(path,url,expected):
    if path.exists() and digest(path)==expected:return
    temp=path.with_suffix(path.suffix+'.tmp')
    subprocess.check_call(['curl','-fsSL','--proto','=https','--retry','3',url,'-o',str(temp)])
    if digest(temp)!=expected:raise RuntimeError('Checksum mismatch '+path.name)
    temp.replace(path)

for name,sha in {
    'onnxruntime_c_api.h':'d683537d0fdc29e977b5520f7f15d87a0ac212ae6d94fa9be8893a52655621ae',
    'onnxruntime_cxx_api.h':'28b21dfc371fb53d1ba67356adeb124f36643ee5ab6f1ad2e9afbf09eb4bf305',
    'onnxruntime_cxx_inline.h':'c41b9a11aac46851f68f4bd888bb2444a0e1eb6b37eadb41bf15f5154b48ea31',
    'onnxruntime_float16.h':'6c4db3d1954b266c4febe413351af86cac922e3448538e7e452e51d646e56a4a'
}.items():
    fetch(deps/name,'https://raw.githubusercontent.com/microsoft/onnxruntime/v1.22.1/include/onnxruntime/core/session/'+name,sha)
ort=deps/'libonnxruntime.1.dylib'
ort_hash='fa585fabbea65b823b9a8f7e27d46aee3989d1be7e36b528203d3a1fd613aae7'
if not ort.is_file() or digest(ort)!=ort_hash:
    data=json.loads(subprocess.check_output(['curl','-fsSL','https://pypi.org/pypi/onnxruntime/1.32.0/json']))
    file=next(x for x in data['urls'] if 'cp312-cp312-macosx_14_0_arm64.whl' in x['filename'])
    wheel=deps/'ort.whl'
    fetch(wheel,file['url'],file['digests']['sha256'])
    binary=zipfile.ZipFile(wheel).read('onnxruntime/capi/libonnxruntime.1.32.0.dylib')
    if hashlib.sha256(binary).hexdigest()!=ort_hash:raise RuntimeError('Unexpected ONNX Runtime binary')
    ort.write_bytes(binary)
fetch(deps/'llama.tar.gz','https://codeload.github.com/ggml-org/llama.cpp/tar.gz/refs/tags/v1.2.0','37b7738ab4410424bc0534720c39b9cfd0157f2ee99f971b2428f512c386f895')
if not (deps/'llama.cpp-1.2.0'/'CMakeLists.txt').exists():
    subprocess.check_call(['tar','-xzf','llama.tar.gz'],cwd=deps)
