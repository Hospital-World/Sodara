#include "Engine.hpp"
#include <llama.h>
#include <mtmd.h>
#include <mtmd-helper.h>
namespace sodara {
struct Region {string kind;Floats polygon;int index;float rank=0;};
static const char *labels[]={"abstract","algorithm","aside_text","chart","content","formula","title",
  "figure_title","footer","footer_image","footnote","formula_number","header","header_image","image",
  "inline_formula","number","paragraph_title","reference","reference_content","seal","table","text",
  "vertical_text","vision_footnote"};

struct Enhanced:Engine {
    Model layout;
    unique_ptr<llama_model,decltype(&llama_model_free)> lm{nullptr,llama_model_free};
    unique_ptr<llama_context,decltype(&llama_free)> ctx{nullptr,llama_free};
    unique_ptr<mtmd_context,decltype(&mtmd_free)> vision{nullptr,mtmd_free};
    Enhanced(Ort::Env &env,const string &path,bool gpu):layout(env,path+"/layout.onnx") {
        llama_backend_init();
        auto mp=llama_model_default_params();
        mp.n_gpu_layers=gpu?99:0;
        lm.reset(llama_model_load_from_file((path+"/vl.gguf").c_str(),mp));
        if(!lm)throw runtime_error("无法加载语言模型");
        auto cp=llama_context_default_params();
        cp.n_ctx=4096;cp.n_batch=2048;cp.n_ubatch=512;cp.n_threads=5;cp.n_threads_batch=5;
        cp.offload_kqv=gpu;
        ctx.reset(llama_init_from_model(lm.get(),cp));
        if(!ctx)throw runtime_error("无法初始化推理上下文");
        auto vp=mtmd_context_params_default();
        vp.use_gpu=gpu;vp.n_threads=5;vp.warmup=false;vp.image_max_tokens=1280;
        vision.reset(mtmd_init_from_file((path+"/mmproj.gguf").c_str(),lm.get(),vp));
        if(!vision)throw runtime_error("无法加载视觉模型");
    }
    vector<Region> regions(const Image &im) {
        Floats x(800*800*3),shape{800,800},scale{800.f/im.h,800.f/im.w};
        for(int j=0;j<800;j++)for(int i=0;i<800;i++)for(int c=0;c<3;c++)
            x[c*640000+j*800+i]=im.sample((i+.5)*im.w/800-.5,(j+.5)*im.h/800-.5,c)/255;
        Ort::Value inputs[]={Model::tensor(shape,{1,2}),Model::tensor(x,{1,3,800,800}),Model::tensor(scale,{1,2})};
        const char* names[]={"im_shape","image","scale_factor"};
        const char* outputs[]={"fetch_name_0","fetch_name_2","fetch_name_3","fetch_name_4"};
        auto pred=layout.session.Run(Ort::RunOptions{nullptr},names,inputs,3,outputs,4);
        auto boxes=pred[0].GetTensorData<float>();
        auto indices=pred[1].GetTensorData<int64_t>();
        auto order=pred[2].GetTensorData<float>();
        auto next=pred[3].GetTensorData<float>();
        vector<Region> result;
        for(int i=0;i<300;i++){
            auto p=boxes+i*10;
            int label=int(p[0]);
            if(p[1]<.44||label<0||label>=25||label==15||label==9||label==13)continue;
            if(indices[i]<0||indices[i]>=300)continue;
            Floats poly;
            for(int j=0;j<8;j++)poly.push_back(clamp(p[j+2]/(j%2?im.h:im.w),0.f,1.f));
            if(hypotf((poly[2]-poly[0])*im.w,(poly[3]-poly[1])*im.h)<6)continue;
            result.push_back({labels[label],poly,int(indices[i])});
        }
        // Keep a paragraph or table once when the same area also contains
        // standalone detections for its individual lines.
        vector<Region> unique;
        for(auto &a:result){
            bool nested=false;
            auto &r=a.polygon;
            for(auto &b:result){
                if(&a==&b || (b.kind!="text" && b.kind!="table") || a.kind!="text")continue;
                auto &p=b.polygon;
                float area=(r[4]-r[0])*(r[5]-r[1]);
                float inter=max(0.f,min(p[4],r[4])-max(p[0],r[0]))*max(0.f,min(p[5],r[5])-max(p[1],r[1]));
                if(inter>.93f*area && ((p[4]-p[0])*(p[5]-p[1])>1.12f*area || b.kind=="table")){
                    nested=true;break;
                }
            }
            if(!nested)unique.push_back(a);
        }
        auto candidates=splitColumns(im,result);
        // A two-column paragraph may be the parent detection. Preserve
        // its gutter split even after removing subordinate rows.
        if(candidates.size()>result.size() && unique.size()==1){
            auto parent=unique.front();
            float mid=candidates.front().polygon[2];
            auto right=parent;
            parent.polygon[2]=parent.polygon[4]=mid;
            right.polygon[0]=right.polygon[6]=mid;
            return {parent,right};
        }
        result.swap(unique);
        // Global precedence with local successor logits as tie breakers.
        for(auto &a:result)for(auto &b:result)if(a.index!=b.index){
            int ab=a.index*300+b.index,ba=b.index*300+a.index;
            a.rank+=1.f/(1.f+expf(order[ab]))+.01f*tanhf(next[ba]-next[ab]);
        }
        stable_sort(result.begin(),result.end(),[](const Region &a,const Region &b){return a.rank<b.rank;});
        return splitColumns(im,result);
    }
    // Some layout detections span both columns. Split only contiguous groups
    // of >=3 full-width text rows with a shared, wide, ink-free interior gutter.
    vector<Region> splitColumns(const Image &im,const vector<Region> &rows) {
        vector<Region> out;
        auto wide=[](const Region &r){return r.kind=="text" && r.polygon[2]-r.polygon[0]>.58;};
        for(size_t i=0;i<rows.size();){
            size_t j=i;
            while(j<rows.size()&&wide(rows[j]))j++;
            if(j-i<3){out.push_back(rows[i++]);continue;}
            int lo=im.w/4,hi=im.w*3/4;
            vector<bool> white(im.w,true);
            for(size_t n=i;n<j;n++){
                auto &p=rows[n].polygon;
                lo=max(lo,int((p[0]+.15)*im.w));hi=min(hi,int((p[2]-.15)*im.w));
                for(int y=int(p[1]*im.h);y<int(p[5]*im.h);y++)for(int x=lo;x<hi;x++){
                    if(im.rgba[(y*im.w+x)*4]<158)white[x]=false;
                }
            }
            int gap=0,left=0,run=0;
            for(int x=lo;x<hi;x++){
                run=white[x]?run+1:0;
                if(run>gap){gap=run;left=x-run+1;}
            }
            if(gap<im.w*.065){out.insert(out.end(),rows.begin()+i,rows.begin()+j);i=j;continue;}
            for(int side=0;side<2;side++){
                vector<Region> column;
                for(size_t n=i;n<j;n++){
                    auto r=rows[n];auto &p=r.polygon;
                    float split=(left+gap*.5f)/im.w;
                    if(side==0)p[2]=p[4]=split;
                    else p[0]=p[6]=split;
                    column.push_back(r);
                }
                stable_sort(column.begin(),column.end(),[](const Region&a,const Region&b){return a.polygon[1]<b.polygon[1];});
                out.insert(out.end(),column.begin(),column.end());
            }
            i=j;
        }
        return out;
    }
    string recognize(const Image& im,const Region &region){
        auto p=region.polygon;
        for(int i=0;i<8;i++)p[i]*=i%2?im.h:im.w;
        auto dist=[&](int a,int b){return hypotf(p[a]-p[b],p[a+1]-p[b+1]);};
        int w=clamp(int(round(max(dist(0,2),dist(6,4)))),8,4096);
        int h=clamp(int(round(max(dist(0,6),dist(2,4)))),8,4096);
        vector<unsigned char> rgb(size_t(w)*h*3);
        for(int y=0;y<h;y++)for(int x=0;x<w;x++){
            float u=(x+.5f)/w,v=(y+.5f)/h;
            auto coord=[&](int i){return (1-v)*((1-u)*p[i]+u*p[i+2])+v*((1-u)*p[i+6]+u*p[i+4])-.5f;};
            for(int c=0;c<3;c++)rgb[(y*w+x)*3+c]=im.sample(coord(0),coord(1),c);
        }
        unique_ptr<mtmd_bitmap,decltype(&mtmd_bitmap_free)> img(mtmd_bitmap_init(w,h,rgb.data()),mtmd_bitmap_free);
        unique_ptr<mtmd_input_chunks,decltype(&mtmd_input_chunks_free)> chunks(mtmd_input_chunks_init(),mtmd_input_chunks_free);
        const mtmd_bitmap *bits[]={img.get()};
        string task=region.kind=="table"?"Table Recognition:":region.kind=="formula"?"Formula Recognition:":region.kind=="chart"?"Chart Recognition:":region.kind=="seal"?"Seal Recognition:":"OCR:";
        string prompt=string("<|begin_of_sentence|>User: ")+mtmd_default_marker()+task+"\nAssistant:\n";
        mtmd_input_text txt{prompt.c_str(),prompt.size(),false,true};
        llama_memory_clear(llama_get_memory(ctx.get()),true);
        if(mtmd_tokenize(vision.get(),chunks.get(),&txt,bits,1))throw runtime_error("图像编码失败");
        llama_pos past=0;
        if(mtmd_helper_eval_chunks(vision.get(),ctx.get(),chunks.get(),0,0,2048,true,&past))
            throw runtime_error("多模态推理失败");
        auto vocab=llama_model_get_vocab(lm.get());
        string result;
        for(int i=0;i<3072&&past<4095;i++,past++){
            auto logits=llama_get_logits_ith(ctx.get(),-1);
            llama_token token=int(max_element(logits,logits+llama_vocab_n_tokens(vocab))-logits);
            if(llama_vocab_is_eog(vocab,token))return result;
            char buf[2048];
            int len=llama_token_to_piece(vocab,token,buf,sizeof(buf),0,true);
            if(len<0)throw runtime_error("无法解码文字");
            result.append(buf,len);
            auto batch=llama_batch_get_one(&token,1);
            if(llama_decode(ctx.get(),batch))throw runtime_error("生成失败");
        }
        throw runtime_error("内容过长，请缩小选区");
    }
    Blocks run(const Image &im,const string &mode)override{
        vector<Region> list;
        if(mode=="page")list=regions(im);
        if(list.empty())list.push_back({mode=="page"?"text":mode,{0,0,1,0,1,1,0,1},0});
        Blocks result;
        for(auto &r:list){
            string s=recognize(im,r);
            if(!s.empty())result.push_back({r.kind,s,r.polygon});
        }
        return result;
    }
};
unique_ptr<Engine> enhanced(Ort::Env &env,const string &path,bool gpu){
    return make_unique<Enhanced>(env,path,gpu);
}
}
