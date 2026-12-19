// YJScrollShot.h — 滚动长截图算法核心（纯 C，无第三方依赖）
// 适用于 iOS 越狱插件的静态库/动态库；帧为紧密排列的 RGBA8。
#ifndef YJ_SCROLL_SHOT_H
#define YJ_SCROLL_SHOT_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int   working_height;   // 匹配分辨率高度，默认 480
    float fast_threshold;   // FAST 阈值（luma 0..255），默认 4.0
    int   brief_bits;       // 描述子位数，默认 256（须为 32 的倍数）
    float max_distance;     // Hamming/位数 上限，默认 0.34
    int   max_dx;           // 工作分辨率下允许的水平偏差，默认 4
    int   tile_size;        // 分块大小，默认 48
    int   per_tile;         // 每块最多关键点，默认 40
    int   max_points;       // 每帧关键点总上限，默认 900
    float min_step_ratio;   // 相邻保留帧的最小位移 / 画面高，默认 0.28
    int   crop_fixed_top;   // 裁掉顶部固定状态栏，默认 1
    int   verbose;          // 打印调试，默认 0
} yjss_options;

typedef struct {
    uint8_t *rgba;          // malloc 出来的长图，RGBA8
    int      width;
    int      height;
    int      crop_top;      // 已裁掉的行数
    int      frame_count;   // 实际参与合成的帧数
    int     *steps;         // 相邻帧位移（原图像素），长度 frame_count-1
} yjss_result;

void yjss_default_options(yjss_options *o);

/* 输入：frames 为 frame_count 个紧密 RGBA8（每帧 w*h*4）指针。
 * 返回 0 成功；-1 参数错误；-2 内存不足；-3 匹配失败。 */
int yjss_stitch(const uint8_t **frames, int frame_count, int w, int h,
                const yjss_options *o, yjss_result *out);

/* 只估计两帧位移；成功返回 0，*step 为原图像素。 */
int yjss_offset_between(const uint8_t *a, const uint8_t *b, int w, int h,
                        const yjss_options *o, int *step);

void yjss_free(yjss_result *r);

#ifdef __cplusplus
}
#endif
#endif