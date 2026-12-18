#include "Engine.hpp"
namespace sodara {
struct Point {float x,y;};
struct Box {
    float cx,cy,w,h,cosine,sine;
    Point point(float u,float v) const {
        float x=(u-.5f)*w,y=(v-.5f)*h;
        return {cx+x*cosine-y*sine,cy+x*sine+y*cosine};
    }
};

// Minimize the area of an oriented bounding box around the DB component.
static Box fit(const vector<Point> &edge,float ratio) {
    float best=INFINITY;
    Box box{};
    for(int deg=-45;deg<45;deg++){
        float a=deg*float(M_PI/180),c=cosf(a),s=sinf(a);
        float left=INFINITY,right=-INFINITY,top=INFINITY,bottom=-INFINITY;
        for(auto p:edge) {
            float x=p.x*c+p.y*s,y=p.y*c-p.x*s;
            left=min(left,x); right=max(right,x);
            top=min(top,y); bottom=max(bottom,y);
        }
        float w=right-left+1,h=bottom-top+1;
        if(w*h>=best) continue;
        best=w*h;
        float x=(left+right)/2,y=(top+bottom)/2,d=ratio*w*h/(w+h);
        box={x*c-y*s,x*s+y*c,w+d,h+d,c,s};
    }
    return box;
}

struct Standard:Engine {
    Model det,rec;
    vector<string> chars{""};
    float threshold=.2f,minimum=.45f,ratio=1.4f;
    Standard(Ort::Env &env,const string& path):det(env,path+"/det.onnx"),rec(env,path+"/rec.onnx") {
        string line;
        ifstream config(path+"/det.yml");
        while(getline(config,line)){
            sscanf(line.c_str()," box_thresh: %f",&minimum);
            sscanf(line.c_str()," thresh: %f",&threshold);
            sscanf(line.c_str()," unclip_ratio: %f",&ratio);
        }
        ifstream dict(path+"/rec.yml"); bool started=false;
        while(getline(dict,line)){
            if(line.find("character_dict:")!=string::npos){started=true;continue;}
            if(!started||line.rfind("  - ",0)!=0)continue;
            string value=line.substr(4);
            if(value=="''''")value="'";
            else if(value.size()>1&&value.front()=='\''&&value.back()=='\'')value=value.substr(1,value.size()-2);
            chars.push_back(value);
        }
        chars.push_back(" ");
        auto shape=rec.session.GetOutputTypeInfo(0).GetTensorTypeAndShapeInfo().GetShape();
        if(shape.size()!=3||int64_t(chars.size())!=shape.back())throw runtime_error("模型和字典不匹配");
    }
    vector<Box> detect(const Image &im,float limit=1536.f) {
        float k=min(2.5f,limit/max(im.w,im.h));
        int w=max(1,int(round(im.w*k/32)))*32,h=max(1,int(round(im.h*k/32)))*32;
        Floats input(3*w*h);
        const float mean[]={.485,.456,.406},sd[]={.229,.224,.225};
        for(int j=0;j<h;j++)for(int i=0;i<w;i++)for(int c=0;c<3;c++)
            input[c*w*h+j*w+i]=(im.sample((i+.5f)*im.w/w-.5f,(j+.5f)*im.h/h-.5f,2-c)/255-mean[c])/sd[c];
        auto result=det.infer(input,{1,3,h,w});
        if(result.GetTensorTypeAndShapeInfo().GetElementCount()!=size_t(w*h))throw runtime_error("检测输出无效");
        auto prob=result.GetTensorData<float>();
        vector<unsigned char> seen(w*h);
        vector<Box> boxes;
        vector<int> queue;
        vector<Point> edge;
        for(int i=0;i<w*h && boxes.size()<3000;i++){
            if(seen[i]||prob[i]<=threshold)continue;
            queue.clear();edge.clear();queue.push_back(i);seen[i]=1;float score=0;
            for(size_t n=0;n<queue.size();n++){
                int q=queue[n],x=q%w,y=q/w;score+=prob[q];bool border=false;
                for(int j=y-1;j<=y+1;j++)for(int l=x-1;l<=x+1;l++){
                    int index=j*w+l;
                    if(j<0||l<0||j>=h||l>=w||prob[index]<=threshold){border=true;continue;}
                    if(!seen[index]){seen[index]=1;queue.push_back(index);}
                }
                if(border)edge.push_back({(x+.5f)*im.w/w,(y+.5f)*im.h/h});
            }
            if(queue.size()<12||score/queue.size()<minimum||edge.empty())continue;
            auto b=fit(edge,ratio);
            if(min(b.w,b.h)>3)boxes.push_back(b);
        }
        sort(boxes.begin(),boxes.end(),[](Box a,Box b){return a.cy<b.cy;});
        for(size_t first=0;first<boxes.size();){
            size_t end=first+1;
            while(end<boxes.size()&&boxes[end].cy-boxes[first].cy<.45*min(boxes[first].h,boxes[end].h))end++;
            sort(boxes.begin()+first,boxes.begin()+end,[](Box a,Box b){return a.cx-a.w/2<b.cx-b.w/2;});
            first=end;
        }
        return boxes;
    }
    // Probe both directions of a few long lines. Rotating the sampling axes
    // avoids running detection four times or resampling the full page.
    int orientation(const Image &im) {
        auto boxes=detect(im,768.f);
        vector<Box> along,across;
        for(auto b:boxes) {
            if(b.w>1.8f*b.h) along.push_back(b);
            if(b.h>1.8f*b.w) across.push_back(b);
        }
        bool vertical=across.size()>along.size()*1.35;
        auto &lines=vertical?across:along;
        if(lines.size()<2)return 0;
        auto quality=[](Box b){return min(b.w,b.h)*min(12.f,max(b.w,b.h)/min(b.w,b.h));};
        stable_sort(lines.begin(),lines.end(),[&](Box a,Box b){return quality(a)>quality(b);});
        if(lines.size()>5)lines.resize(5);
        for(auto &b:lines){
            if(vertical)b.h=min(b.h,9*b.w);
            else b.w=min(b.w,9*b.h);
        }
        auto score=[&]{
            float sum=0;
            for(auto &item:recognize(im,lines)){
                int letters=0;
                for(unsigned char c:item.text) if((c&0xc0)!=0x80 && c>32)letters++;
                if(letters>=2)sum+=min(letters,12)*powf(item.confidence,4);
            }
            return sum;
        };
        float forward=score();
        for(auto &b:lines){b.cosine=-b.cosine;b.sine=-b.sine;}
        float reverse=score();
        if(max(forward,reverse)<3 || max(forward,reverse)<1.3f*min(forward,reverse))return 0;
        // The normal recognizer reads tall boxes from top to bottom.
        if(vertical)return forward>reverse?270:90;
        return reverse>forward?180:0;
    }
    Blocks run(const Image &im,const string &mode) override {
        if(mode=="orientation")return {{"orientation",to_string(orientation(im)),{}}};
        return recognize(im,detect(im));
    }
    Blocks recognize(const Image &im,const vector<Box> &boxes) {
        Blocks blocks;
        auto width=[](Box b){return clamp(int(ceil(48*(b.h>b.w*1.6?b.h/b.w:b.w/b.h))),1,3200);};
        for(size_t start=0;start<boxes.size();start+=5){
            int count=min(5,int(boxes.size()-start)),w=320;
            for(int n=0;n<count;n++)w=max(w,(width(boxes[start+n])+31)/32*32);
            Floats input(count*3*48*w);
            for(int n=0;n<count;n++){
                Box b=boxes[start+n];int len=width(b);
                for(int y=0;y<48;y++)for(int x=0;x<len;x++){
                    float u=(x+.5f)/len,v=(y+.5f)/48;
                    auto p=b.h>b.w*1.6?b.point(1-v,u):b.point(u,v);
                    for(int c=0;c<3;c++)input[((n*3+c)*48+y)*w+x]=im.sample(p.x-.5f,p.y-.5f,2-c)/127.5f-1;
                }
            }
            auto result=rec.infer(input,{count,3,48,w});
            int steps=result.GetTensorTypeAndShapeInfo().GetShape()[1];
            auto prob=result.GetTensorData<float>();
            for(int n=0;n<count;n++){
                int prev=0,used=0; float score=0; string text;
                for(int i=0;i<steps;i++){
                    auto p=prob+(n*steps+i)*chars.size();
                    int id=int(max_element(p,p+chars.size())-p);
                    if(id&&prev!=id){text+=chars[id];score+=p[id];used++;}
                    prev=id;
                }
                if(!used||score/used<.4f||text.empty())continue;
                Block out{"text",text,{},score/used};
                for(int corner:{0,1,3,2}){
                    auto p=boxes[start+n].point(corner%2,corner/2);
                    out.polygon.push_back(clamp(p.x/im.w,0.f,1.f));out.polygon.push_back(clamp(p.y/im.h,0.f,1.f));
                }
                blocks.push_back(std::move(out));
            }
        }
        return blocks;
    }
};
static string quote(const string &s){
    string out="\"";
    for(unsigned char c:s){
        if(c=='\n')out+="\\n";
        else if(c=='\t')out+="\\t";
        else if(c>=32){if(c=='"'||c=='\\')out+='\\';out+=char(c);}
    }
    return out+"\"";
}
static string encode(const Blocks &blocks){
    ostringstream out;out<<"[";
    bool first=true;
    for(auto &block:blocks){
        if(!first)out<<",";
        first=false;
        out<<"{\"kind\":"<<quote(block.kind)<<",\"text\":"<<quote(block.text)<<",\"polygon\":[";
        bool comma=false;
        for(float f:block.polygon){if(comma)out<<",";out<<f;comma=true;}
        out<<"]";
        if(block.confidence>=0)out<<",\"confidence\":"<<block.confidence;
        out<<"}";
    }
    out<<"]";return out.str();
}
}
int main(int argc,char **argv){
    using namespace sodara;
    if(argc<3)return 2;
    try{
        Ort::Env env(ORT_LOGGING_LEVEL_ERROR,"Sodara");
        env.DisableTelemetryEvents();
        unique_ptr<Engine> engine;
        if(string(argv[1])=="enhanced")engine=enhanced(env,argv[2],argc<4||string(argv[3])!="cpu");
        else engine=make_unique<Standard>(env,argv[2]);
        cout<<"ready"<<endl;
        int w,h;string mode;
        while(cin>>w>>h>>mode){
            if(cin.get()!='\n'||w<1||h<1||w>4096||h>4096)return 3;
            Image page(w,h);
            if(!cin.read(reinterpret_cast<char*>(page.rgba.data()),page.rgba.size()))return 4;
            cout<<encode(engine->run(page,mode))<<endl;
        }
    }catch(const exception &e){
        cerr<<e.what()<<endl;cout<<"error"<<endl;return 1;
    }
}
