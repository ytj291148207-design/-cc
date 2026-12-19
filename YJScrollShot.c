// YJScrollShot.c — 滚动长截图核心实现（C99，无第三方依赖）
#include "YJScrollShot.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <stdio.h>

#define MAX_MATCHES 8192
#define MAX_KP      1400

typedef struct { float x, y, s; } kp_t;
typedef struct { int q, t; float d; } match_t;
typedef struct {
    int w, h;
    float *luma;      // 未模糊
    float *blur;      // 5x5 高斯
    kp_t  *kp;
    int    nkp;
    uint32_t *desc;
    int    words;
} work_frame_t;

static const int FAST_OFF[16][2] = {
    {0,-3},{1,-3},{2,-2},{3,-1},{3,0},{3,1},{2,2},{1,3},
    {0,3},{-1,3},{-2,2},{-3,1},{-3,0},{-3,-1},{-2,-2},{-1,-3}
};

/* ---------------- 基础 ---------------- */
void yjss_default_options(yjss_options *o) {
    if (!o) return;
    o->working_height = 480;
    o->fast_threshold = 4.0f;
    o->brief_bits     = 256;
    o->max_distance   = 0.34f;
    o->max_dx         = 4;
    o->tile_size      = 48;
    o->per_tile       = 40;
    o->max_points     = 900;
    o->min_step_ratio = 0.28f;
    o->crop_fixed_top = 1;
    o->verbose        = 0;
}

static inline float luma_at(const uint8_t *p) {
    return 0.2126f*p[0] + 0.7152f*p[1] + 0.0722f*p[2];
}

static void blur5(const float *in, float *out, int W, int H, float *tmp) {
    static const float k[5] = {1.f/16,4.f/16,6.f/16,4.f/16,1.f/16};
    int x,y,i;
    for (y=0;y<H;y++) {
        const float *row = in + (size_t)y*W;
        float *o = tmp + (size_t)y*W;
        for (x=0;x<W;x++) {
            float s=0;
            for (i=-2;i<=2;i++) {
                int xx=x+i; if(xx<0)xx=0; if(xx>=W)xx=W-1;
                s += k[i+2]*row[xx];
            }
            o[x]=s;
        }
    }
    for (y=0;y<H;y++) {
        float *o = out + (size_t)y*W;
        for (x=0;x<W;x++) {
            float s=0;
            for (i=-2;i<=2;i++) {
                int yy=y+i; if(yy<0)yy=0; if(yy>=H)yy=H-1;
                s += k[i+2]*tmp[(size_t)yy*W+x];
            }
            o[x]=s;
        }
    }
}

/* 双线性 RGB(A) -> 工作分辨率 luma */
static int prepare_frame(const uint8_t *rgba, int w, int h, int wH,
                         work_frame_t *f, const yjss_options *o) {
    double scale = (double)wH / (double)h;
    if (scale > 1.0) scale = 1.0;
    int W = (int)(w*scale + 0.5), H = (int)(h*scale + 0.5);
    if (W < 16 || H < 16) return -1;
    size_t n = (size_t)W*H;
    float *lum = (float*)malloc(n*sizeof(float));
    float *blur = (float*)malloc(n*sizeof(float));
    float *tmp  = (float*)malloc(n*sizeof(float));
    if (!lum || !blur || !tmp) { free(lum); free(blur); free(tmp); return -2; }
    for (int y=0;y<H;y++) {
        double sy = (y+0.5)/scale - 0.5;
        int y0=(int)floor(sy); double fy=sy-y0;
        if (y0<0){y0=0;fy=0;} if (y0>=h-1){y0=h-2;fy=1;}
        int y1=y0+1;
        for (int x=0;x<W;x++) {
            double sx=(x+0.5)/scale-0.5;
            int x0=(int)floor(sx); double fx=sx-x0;
            if (x0<0){x0=0;fx=0;} if (x0>=w-1){x0=w-2;fx=1;}
            int x1=x0+1;
            const uint8_t *p00=rgba+((size_t)y0*w+x0)*4;
            const uint8_t *p01=rgba+((size_t)y0*w+x1)*4;
            const uint8_t *p10=rgba+((size_t)y1*w+x0)*4;
            const uint8_t *p11=rgba+((size_t)y1*w+x1)*4;
            float v00=luma_at(p00), v01=luma_at(p01), v10=luma_at(p10), v11=luma_at(p11);
            float top=v00+(float)(v01-v00)*fx;
            float bot=v10+(float)(v11-v10)*fx;
            lum[(size_t)y*W+x] = top+(bot-top)*(float)fy;
        }
    }
    blur5(lum, blur, W, H, tmp);
    free(tmp);
    f->w=W; f->h=H; f->luma=lum; f->blur=blur;
    f->kp=(kp_t*)malloc(sizeof(kp_t)*MAX_KP);
    f->desc=(uint32_t*)malloc(sizeof(uint32_t)*MAX_KP*(o->brief_bits/32));
    f->words = o->brief_bits/32;
    f->nkp = 0;
    if (!f->kp || !f->desc) return -2;
    return 0;
}

static void free_frame(work_frame_t *f) {
    free(f->luma); free(f->blur); free(f->kp); free(f->desc);
    memset(f, 0, sizeof(*f));
}

/* ---------------- FAST-9 + NMS + 分块 ---------------- */
static int cmp_kp_score(const void *a, const void *b) {
    const kp_t *ka=(const kp_t*)a, *kb=(const kp_t*)b;
    if (ka->s < kb->s) return 1;
    if (ka->s > kb->s) return -1;
    return 0;
}

static int fast_detect(const float *img, int W, int H, float thr, float min_score,
                       int tile, int per_tile, int max_points, kp_t *out) {
    size_t n=(size_t)W*H;
    float *score=(float*)calloc(n,sizeof(float));
    unsigned char *flag=(unsigned char*)calloc(n,1);
    if (!score || !flag) { free(score); free(flag); return 0; }
    for (int y=3;y<H-3;y++) {
        for (int x=3;x<W-3;x++) {
            float c=img[(size_t)y*W+x];
            uint32_t br=0, dk=0; float sc=0;
            for (int k=0;k<16;k++) {
                float v=img[(size_t)(y+FAST_OFF[k][1])*W + (x+FAST_OFF[k][0])];
                float d=v-c; if(d<0)d=-d; sc+=d;
                if (v > c+thr) br |= 1u<<k;
                else if (v < c-thr) dk |= 1u<<k;
            }
            sc *= 0.0625f;
            if (sc < min_score) continue;
            uint32_t b2=br|(br<<16), d2=dk|(dk<<16);
            int ok=0;
            for (int k=0;k<16;k++) {
                if (((b2>>k)&0x1FF)==0x1FF || ((d2>>k)&0x1FF)==0x1FF) { ok=1; break; }
            }
            if (!ok) continue;
            score[(size_t)y*W+x]=sc; flag[(size_t)y*W+x]=1;
        }
    }
    /* 3x3 NMS */
    for (int y=3;y<H-3;y++) {
        for (int x=3;x<W-3;x++) {
            if (!flag[(size_t)y*W+x]) continue;
            float s=score[(size_t)y*W+x];
            for (int dy=-1;dy<=1;dy++) for (int dx=-1;dx<=1;dx++) {
                if (!dx && !dy) continue;
                if (score[(size_t)(y+dy)*W+(x+dx)] > s) { flag[(size_t)y*W+x]=0; dy=2; break; }
            }
        }
    }
    /* 分块取分数最高的 per_tile 个 */
    int nx=(W+tile-1)/tile, ny=(H+tile-1)/tile;
    int cap=nx*ny*per_tile;
    kp_t *buf=(kp_t*)malloc(sizeof(kp_t)*(size_t)cap);
    int *cnt=(int*)calloc((size_t)nx*ny,sizeof(int));
    if (!buf || !cnt) { free(score); free(flag); free(buf); free(cnt); return 0; }
    for (int y=3;y<H-3;y++) {
        for (int x=3;x<W-3;x++) {
            if (!flag[(size_t)y*W+x]) continue;
            int ti=(y/tile)*nx + (x/tile);
            kp_t v={ (float)x,(float)y, score[(size_t)y*W+x] };
            int c=cnt[ti];
            if (c < per_tile) {
                buf[(size_t)ti*per_tile + c] = v; cnt[ti]=c+1;
            } else {
                int mi=0; float ms=buf[(size_t)ti*per_tile].s;
                for (int i=1;i<per_tile;i++) {
                    float ss=buf[(size_t)ti*per_tile+i].s;
                    if (ss<ms) { ms=ss; mi=i; }
                }
                if (v.s>ms) buf[(size_t)ti*per_tile+mi]=v;
            }
        }
    }
    int total=0;
    for (int ti=0;ti<nx*ny;ti++) total += cnt[ti];
    kp_t *all=(kp_t*)malloc(sizeof(kp_t)*(size_t)(total>0?total:1));
    if (!all) { free(buf); free(cnt); free(score); free(flag); return 0; }
    int w=0;
    for (int ti=0;ti<nx*ny;ti++) {
        for (int i=0;i<cnt[ti];i++) all[w++]=buf[(size_t)ti*per_tile+i];
    }
    free(buf); free(cnt); free(score); free(flag);
    qsort(all, (size_t)total, sizeof(kp_t), cmp_kp_score);
    int nout = total>max_points?max_points:total;
    memcpy(out, all, sizeof(kp_t)*(size_t)nout);
    free(all);
    return nout;
}

/* ---------------- BRIEF ---------------- */
static uint32_t g_rng=0x9E3779B9u;
static inline uint32_t xr(void){ g_rng^=g_rng<<13; g_rng^=g_rng>>17; g_rng^=g_rng<<5; return g_rng; }
static inline float fr(void){ return (xr()>>8)*(1.0f/16777216.0f); }
static float gr(void){
    float u1=fr()+1e-7f, u2=fr();
    return sqrtf(-2.0f*logf(u1))*cosf(6.2831853f*u2);
}

static void make_pattern(int bits, int limit, int8_t *ax,int8_t *ay,int8_t *bx,int8_t *by) {
    g_rng=0x9E3779B9u;
    float sigma=limit*0.42f;
    for (int i=0;i<bits;i++) {
        int a0=(int)lrintf(gr()*sigma), a1=(int)lrintf(gr()*sigma);
        int b0=(int)lrintf(gr()*sigma), b1=(int)lrintf(gr()*sigma);
        a0=a0<-limit?-limit:(a0>limit?limit:a0); a1=a1<-limit?-limit:(a1>limit?limit:a1);
        b0=b0<-limit?-limit:(b0>limit?limit:b0); b1=b1<-limit?-limit:(b1>limit?limit:b1);
        if (abs(b0-a0)<2 && abs(b1-a1)<2) b0=a0+2;
        ax[i]=(int8_t)a0; ay[i]=(int8_t)a1; bx[i]=(int8_t)b0; by[i]=(int8_t)b1;
    }
}

static void compute_desc(const float *img,int W,int H,
                         const kp_t *kp,int n, int bits, int words,
                         const int8_t *ax,const int8_t*ay,const int8_t*bx,const int8_t*by,
                         uint32_t *out) {
    for (int i=0;i<n;i++) {
        int cx=(int)kp[i].x, cy=(int)kp[i].y;
        uint32_t *d=out+(size_t)i*words;
        memset(d,0,sizeof(uint32_t)*words);
        for (int b=0;b<bits;b++) {
            int xa=cx+ax[b], ya=cy+ay[b], xb=cx+bx[b], yb=cy+by[b];
            xa=xa<0?0:(xa>=W?W-1:xa); ya=ya<0?0:(ya>=H?H-1:ya);
            xb=xb<0?0:(xb>=W?W-1:xb); yb=yb<0?0:(yb>=H?H-1:yb);
            float va=img[(size_t)ya*W+xa], vb=img[(size_t)yb*W+xb];
            if (va < vb) d[b>>5] |= 1u<<(b&31);
        }
    }
}

static inline int hamming(const uint32_t *a,const uint32_t *b,int words) {
    int d=0;
    for (int i=0;i<words;i++) d += __builtin_popcount(a[i]^b[i]);
    return d;
}

/* ---------------- 匹配 ---------------- */
static int match_descs(const work_frame_t *A,const work_frame_t *B,
                       float max_ratio,int max_dx,match_t *ms,int maxm) {
    int nq=A->nkp, nt=B->nkp, W=A->words;
    float *bq=(float*)malloc(sizeof(float)*nq), *bt=(float*)malloc(sizeof(float)*nt);
    int *bqi=(int*)malloc(sizeof(int)*nq), *bti=(int*)malloc(sizeof(int)*nt);
    if (!bq||!bt||!bqi||!bti) { free(bq);free(bt);free(bqi);free(bti); return 0; }
    for (int i=0;i<nq;i++){bq[i]=1e9f;bqi[i]=-1;}
    for (int j=0;j<nt;j++){bt[j]=1e9f;bti[j]=-1;}
    float maxbits=(float)(W*32);
    for (int i=0;i<nq;i++) {
        const uint32_t *dq=A->desc+(size_t)i*W;
        for (int j=0;j<nt;j++) {
            if (fabsf(B->kp[j].x-A->kp[i].x) > max_dx) continue;
            int d=hamming(dq,B->desc+(size_t)j*W,W);
            float r=(float)d/maxbits;
            if (r<bq[i]) { bq[i]=r; bqi[i]=j; }
            if (r<bt[j]) { bt[j]=r; bti[j]=i; }
        }
    }
    int n=0;
    for (int i=0;i<nq && n<maxm;i++) {
        int j=bqi[i];
        if (j<0 || bq[i]>=max_ratio) continue;
        if (bti[j]!=i) continue;      // 双向唯一
        ms[n].q=i; ms[n].t=j; ms[n].d=bq[i]; n++;
    }
    free(bq);free(bt);free(bqi);free(bti);
    return n;
}

/* ---------------- 直方图投票 ---------------- */
static int vote_peak(const work_frame_t *A,const work_frame_t *B,const match_t *ms,int n,
                     float inv_scale,int hfull,int *conf_num,int *conf_den) {
    int R=2*hfull-1;
    int *hist=(int*)calloc((size_t)R,sizeof(int));
    if (!hist) return 0;
    for (int i=0;i<n;i++) {
        float dy=(B->kp[ms[i].t].y - A->kp[ms[i].q].y)*inv_scale;
        int d=(int)lrintf(dy);
        if (d<-(hfull-1)) d=-(hfull-1);
        if (d> (hfull-1)) d= (hfull-1);
        hist[d+hfull-1]++;
    }
    int besttot=0,bestst=0,besten=0;
    int st=-1, prev=-1, tot=0;
    for (int i=0;i<R;i++) {
        if (!hist[i]) continue;
        if (st<0){st=i;tot=hist[i];}
        else if (i-prev<=2){tot+=hist[i];}
        else {
            if (tot>besttot){besttot=tot;bestst=st;besten=prev;}
            st=i;tot=hist[i];
        }
        prev=i;
    }
    if (st>=0 && tot>besttot){besttot=tot;bestst=st;besten=prev;}
    int peak=bestst, mx=-1;
    for (int i=bestst;i<=besten;i++) if (hist[i]>mx){mx=hist[i];peak=i;}
    free(hist);
    *conf_num=besttot; *conf_den=n;
    return peak-(hfull-1);
}

/* ---------------- NCC ---------------- */
static float ncc_at(const float *a,const float *b,int W,int H,int o,int margin) {
    int y0=o+margin; if(y0<margin)y0=margin;
    int y1=H-margin;
    if (y1-y0 < H/5) return -2.0f;
    double sq=0,st=0,sqq=0,stt=0,sqt=0; long cnt=0;
    for (int y=y0;y<y1;y+=2) {
        const float *ra=a+(size_t)y*W;
        const float *rb=b+(size_t)(y-o)*W;
        for (int x=0;x<W;x+=2) {
            double q=ra[x], t=rb[x];
            sq+=q; st+=t; sqq+=q*q; stt+=t*t; sqt+=q*t; cnt++;
        }
    }
    if (!cnt) return -2.0f;
    double cov=sqt-sq*st/cnt;
    double vq=sqq-sq*sq/cnt, vt=stt-st*st/cnt;
    double den=sqrt((vq>0?vq:0)*(vt>0?vt:0));
    if (den<1e-6) return -2.0f;
    return (float)(cov/den);
}

static int coarse_ncc(const float *a,const float *b,int W,int H,
                      int lo,int hi,int margin,float *score_out,float *second_out) {
    int best=lo; float bs=-2, sec=-2;
    for (int o=lo;o<=hi;o++) {
        float s=ncc_at(a,b,W,H,o,margin);
        if (s>bs){sec=bs;bs=s;best=o;}
        else if (s>sec) sec=s;
    }
    *score_out=bs; *second_out=sec;
    return best;
}

/* ---------------- 单对帧位移 ---------------- */
static int offset_stage(work_frame_t *A,work_frame_t *B,int full_h,const yjss_options *o,
                        int *out_step,float *out_ncc) {
    float scale=(float)full_h/(float)A->h;      // 工作分辨率 -> 原图
    match_t *ms=(match_t*)malloc(sizeof(match_t)*MAX_MATCHES);
    if (!ms) return -2;
    int n=match_descs(A,B,o->max_distance,o->max_dx,ms,MAX_MATCHES);
    int cn=0,cd=0;
    int vp=n?vote_peak(A,B,ms,n,scale,full_h,&cn,&cd):0;   // 原图像素的 train.y-query.y
    int margin=A->h/12;
    int lo=A->h/10, hi=A->h*8/10;
    float sc=0,sec=0;
    int co=coarse_ncc(A->blur,B->blur,A->w,A->h,lo,hi,margin,&sc,&sec);

    float vps=-(float)vp;                        // 投票得到的内容位移（原图）
    float cof=(float)co*scale;
    if (sc>0.2f && co>=1 && co<A->h-1) {
        float ym=ncc_at(A->blur,B->blur,A->w,A->h,co-1,margin);
        float yp=ncc_at(A->blur,B->blur,A->w,A->h,co+1,margin);
        float den=ym-2*sc+yp;
        if (fabsf(den)>1e-6f) cof=(co+0.5f*(ym-yp)/den)*scale;
    }
    int vote_ok = (cd>0 && cn>=8 && fabsf(vps) > 0.03f*full_h);
    float step;
    if (vote_ok) {
        step=vps;
        int cnt=0; float *buf=(float*)malloc(sizeof(float)*n);
        if (buf) {
            for (int i=0;i<n;i++) {
                float dy=-(B->kp[ms[i].t].y-A->kp[ms[i].q].y)*scale;
                if (fabsf(dy-step)<=3) buf[cnt++]=dy;
            }
            if (cnt>=6) {
                for (int i=1;i<cnt;i++){float v=buf[i];int j=i-1;while(j>=0&&buf[j]>v){buf[j+1]=buf[j];j--;}buf[j+1]=v;}
                step=buf[cnt/2];
            }
            free(buf);
        }
        /* NCC 强且与投票同向、量级接近时，用亚像素值修正 */
        if (sc>0.5f && cof>0 && fabsf(cof-step) <= 0.25f*step) step=cof;
    } else {
        step=cof;
    }
    if (out_ncc) *out_ncc=sc;
    free(ms);
    *out_step=(int)lrintf(step);
    return 0;
}

static void describe(work_frame_t *f,const yjss_options *o,const int8_t*ax,const int8_t*ay,
                     const int8_t*bx,const int8_t*by) {
    f->nkp=fast_detect(f->blur,f->w,f->h,o->fast_threshold,0.8f,o->tile_size,o->per_tile,o->max_points,f->kp);
    compute_desc(f->blur,f->w,f->h,f->kp,f->nkp,o->brief_bits,f->words,ax,ay,bx,by,f->desc);
}

/* ---------------- 固定 UI 掩膜 ---------------- */
static unsigned char *build_ui_mask(work_frame_t **fs,int n,int W,int H) {
    unsigned char *mask=(unsigned char*)calloc((size_t)W*H,1);
    float *mean=(float*)calloc((size_t)W*H,sizeof(float));
    float *var =(float*)calloc((size_t)W*H,sizeof(float));
    if (!mask||!mean||!var){free(mask);free(mean);free(var);return NULL;}
    for (int i=0;i<n;i++) {
        float *l=fs[i]->luma;
        for (size_t p=0;p<(size_t)W*H;p++) mean[p]+=l[p];
    }
    for (size_t p=0;p<(size_t)W*H;p++) mean[p]/=n;
    for (int i=0;i<n;i++) {
        float *l=fs[i]->luma;
        for (size_t p=0;p<(size_t)W*H;p++){float d=l[p]-mean[p];var[p]+=d*d;}
    }
    for (size_t p=0;p<(size_t)W*H;p++) var[p]/=n;
    /* 行中值 */
    float *rowv=(float*)malloc(sizeof(float)*H);
    for (int y=0;y<H;y++){
        float *r=var+(size_t)y*W;
        /* 中值用直方图近似：采样 256 个点 */
        float sample[256];
        int m=W<256?W:256;
        for(int i=0;i<m;i++) sample[i]=r[(size_t)i*W/m];
        for(int i=1;i<m;i++){float v=sample[i];int j=i-1;while(j>=0&&sample[j]>v){sample[j+1]=sample[j];j--;}sample[j+1]=v;}
        rowv[y]=sample[m/2];
    }
    for (int y=0;y<H;y++){
        if (rowv[y]<100.0f) memset(mask+(size_t)y*W,1,(size_t)W);
    }
    /* 实体块（悬浮球）：方差极小且与页面底色差异大，膨胀 */
    for (int y=1;y<H-1;y++) for (int x=1;x<W-1;x++){
        size_t p=(size_t)y*W+x;
        if (var[p]<6.0f && fabsf(mean[p]-248.0f)>18.0f) {
            for(int dy=-4;dy<=4;dy++)for(int dx=-4;dx<=4;dx++){
                int yy=y+dy,xx=x+dx;
                if(yy>=0&&yy<H&&xx>=0&&xx<W) mask[(size_t)yy*W+xx]=1;
            }
        }
    }
    free(mean);free(var);free(rowv);
    return mask;
}

/* ---------------- 主流程 ---------------- */
int yjss_stitch(const uint8_t **frames,int frame_count,int w,int h,
                const yjss_options *opt,yjss_result *out) {
    if (!frames||frame_count<2||!out||w<16||h<16) return -1;
    yjss_options o; if (opt) o=*opt; else yjss_default_options(&o);
    if (o.brief_bits<32||(o.brief_bits%32)) o.brief_bits=256;
    int8_t *ax=(int8_t*)malloc(o.brief_bits),*ay=(int8_t*)malloc(o.brief_bits);
    int8_t *bx=(int8_t*)malloc(o.brief_bits),*by=(int8_t*)malloc(o.brief_bits);
    if (!ax||!ay||!bx||!by){free(ax);free(ay);free(bx);free(by);return -2;}
    make_pattern(o.brief_bits, 8, ax,ay,bx,by);

    memset(out,0,sizeof(*out));
    int min_step=(int)(h*o.min_step_ratio);
    if (min_step<8) min_step=8;

    work_frame_t **kept=(work_frame_t**)calloc((size_t)frame_count,sizeof(void*));
    int *kid=(int*)calloc((size_t)frame_count,sizeof(int));
    int *steps=(int*)calloc((size_t)frame_count,sizeof(int));
    if (!kept||!kid||!steps){free(kept);free(kid);free(steps);return -2;}

    int nk=0; int rc=0;
    /* 第一帧 */
    kept[nk]=(work_frame_t*)calloc(1,sizeof(work_frame_t));
    rc=prepare_frame(frames[0],w,h,o.working_height,kept[nk],&o);
    if (rc){free(kept[nk]);free(kept);free(kid);free(steps);return -2;}
    describe(kept[nk],&o,ax,ay,bx,by);
    kid[nk]=0;

    for (int i=1;i<frame_count;i++) {
        work_frame_t cur; memset(&cur,0,sizeof(cur));
        rc=prepare_frame(frames[i],w,h,o.working_height,&cur,&o);
        if (rc) break;
        describe(&cur,&o,ax,ay,bx,by);
        int st=0; float ncc=0;
        int er=offset_stage(kept[nk],&cur,h,&o,&st,&ncc);
        if (er){free_frame(&cur);continue;}
        int force=(i==frame_count-1);
        if (abs(st) < min_step && !force) {
            free_frame(&cur);
            continue;
        }
        nk++;
        kept[nk]=(work_frame_t*)malloc(sizeof(work_frame_t));
        *kept[nk]=cur;
        kid[nk]=i;
        steps[nk]=st;                 // 与上一保留帧的位移
        if (o.verbose) fprintf(stderr,"keep %d step=%d ncc=%.3f\n",i,st,ncc);
    }
    if (nk<1){ for(int i=0;i<=nk;i++) free_frame(kept[i]); free(kept);free(kid);free(steps);free(ax);free(ay);free(bx);free(by); return -3; }

    int total_frames=nk+1;
    int *pos=(int*)calloc((size_t)total_frames,sizeof(int));
    if (!pos){return -2;}
    for (int i=1;i<total_frames;i++) {
        int st=steps[i];
        if (st<0) st=0;               // 只处理向下滚动
        pos[i]=pos[i-1]+st;
    }
    int canvasH=pos[total_frames-1]+h;

    int W2=kept[0]->w,H2=kept[0]->h;
    unsigned char *mask=build_ui_mask(kept,total_frames,W2,H2);
    if (!mask){free(pos);return -2;}

    /* 顶部固定行裁切 */
    int crop=0;
    if (o.crop_fixed_top) {
        while (crop<H2) {
            int cnt=0; for(int x=0;x<W2;x++) cnt+=mask[(size_t)crop*W2+x];
            if (cnt < W2*3/4) break;
            crop++;
        }
        crop=(int)lrintf((float)crop*h/H2);
    }

    size_t outN=(size_t)w*(canvasH-crop);
    uint8_t *canvas=(uint8_t*)malloc(outN*4);
    if (!canvas){free(mask);free(pos);return -2;}
    int *xmap=(int*)malloc(sizeof(int)*w);
    for (int x=0;x<w;x++) xmap[x]=(int)((long)x*W2/w);

    for (int y=crop;y<canvasH;y++) {
        uint8_t *orow=canvas+(size_t)(y-crop)*w*4;
        for (int x=0;x<w;x++) {
            int bestf=-1, bestd=1<<30; int mx=xmap[x];
            for (int f=0;f<total_frames;f++) {
                int yv=y-pos[f];
                if (yv<0||yv>=h) continue;
                int my=(int)((long)yv*H2/h);
                int d=abs(yv-h/2);
                if (mask[(size_t)my*W2+mx]) continue;
                if (d<bestd){bestd=d;bestf=f;}
            }
            if (bestf<0) {
                bestd=1<<30;
                for (int f=0;f<total_frames;f++) {
                    int yv=y-pos[f];
                    if (yv<0||yv>=h) continue;
                    int d=abs(yv-h/2);
                    if (d<bestd){bestd=d;bestf=f;}
                }
            }
            int yv=y-pos[bestf];
            memcpy(orow+(size_t)x*4, frames[kid[bestf]]+((size_t)yv*w+x)*4, 4);
        }
    }

    out->rgba=canvas; out->width=w; out->height=canvasH-crop; out->crop_top=crop;
    out->frame_count=total_frames;
    out->steps=(int*)malloc(sizeof(int)*(total_frames-1));
    for (int i=1;i<total_frames;i++) out->steps[i-1]=pos[i]-pos[i-1];

    for (int i=0;i<total_frames;i++) free_frame(kept[i]);
    free(kept);free(kid);free(steps);free(pos);free(mask);free(xmap);
    free(ax);free(ay);free(bx);free(by);
    return 0;
}

int yjss_offset_between(const uint8_t *a,const uint8_t *b,int w,int h,
                        const yjss_options *opt,int *step) {
    if (!a||!b||!step) return -1;
    yjss_options o; if (opt) o=*opt; else yjss_default_options(&o);
    int8_t *ax=(int8_t*)malloc(o.brief_bits),*ay=(int8_t*)malloc(o.brief_bits);
    int8_t *bx=(int8_t*)malloc(o.brief_bits),*by=(int8_t*)malloc(o.brief_bits);
    if (!ax||!ay||!bx||!by){free(ax);free(ay);free(bx);free(by);return -2;}
    make_pattern(o.brief_bits,8,ax,ay,bx,by);
    work_frame_t A,B; memset(&A,0,sizeof(A)); memset(&B,0,sizeof(B));
    int rc=prepare_frame(a,w,h,o.working_height,&A,&o);
    if (!rc) rc=prepare_frame(b,w,h,o.working_height,&B,&o);
    if (rc){free(ax);free(ay);free(bx);free(by);return -2;}
    describe(&A,&o,ax,ay,bx,by); describe(&B,&o,ax,ay,bx,by);
    float ncc=0; rc=offset_stage(&A,&B,h,&o,step,&ncc);
    free_frame(&A);free_frame(&B);free(ax);free(ay);free(bx);free(by);
    return rc;
}

void yjss_free(yjss_result *r) {
    if (!r) return;
    free(r->rgba); free(r->steps);
    r->rgba=NULL; r->steps=NULL; r->width=r->height=0;
}