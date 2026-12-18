#pragma once
#include <onnxruntime_cxx_api.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <fstream>
#include <iostream>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

namespace sodara {
using namespace std;
struct Image {
    int w,h;
    vector<unsigned char> rgba;
    Image(int w, int h):w(w),h(h),rgba(size_t(w)*h*4){}
    float sample(float x,float y,int channel) const {
        x=clamp(x,0.f,float(w-1)); y=clamp(y,0.f,float(h-1));
        int i=int(x),j=int(y),dx=i+1<w?4:0,dy=j+1<h?w*4:0;
        auto p=rgba.data()+4*(w*j+i)+channel;
        float a=x-i,b=y-j;
        return ((1-a)*p[0]+a*p[dx])*(1-b)+((1-a)*p[dy]+a*p[dy+dx])*b;
    }
};
struct Block {
    string kind,text;
    vector<float> polygon;
    float confidence=-1;
};
using Blocks=vector<Block>;
using Floats=vector<float>;
using Shape=vector<int64_t>;
struct Model {
    Ort::Session session{nullptr};
    Model(Ort::Env &env,const string &path) {
        Ort::SessionOptions opt;
        opt.SetIntraOpNumThreads(4);opt.SetInterOpNumThreads(1);
        opt.DisableCpuMemArena();opt.DisableMemPattern();
        session=Ort::Session(env,path.c_str(),opt);
    }
    static Ort::Value tensor(Floats &x,Shape dims) {
        auto mem=Ort::MemoryInfo::CreateCpu(OrtArenaAllocator,OrtMemTypeDefault);
        return Ort::Value::CreateTensor<float>(mem,x.data(),x.size(),dims.data(),dims.size());
    }
    Ort::Value infer(Floats &x,Shape dims) {
        auto in=tensor(x,dims);
        Ort::AllocatorWithDefaultOptions alloc;
        auto out=session.GetOutputNameAllocated(0,alloc);
        const char *input="x",*output=out.get();
        auto vals=session.Run(Ort::RunOptions{nullptr},&input,&in,1,&output,1);
        return std::move(vals[0]);
    }
};
struct Engine {
    virtual Blocks run(const Image&,const string&)=0;
    virtual ~Engine()=default;
};
unique_ptr<Engine> enhanced(Ort::Env&,const string&,bool);
}
