# 第三方组件与模型

完整许可文本和声明位于 [resources/licenses](../resources/licenses/)。安装后，在 Finder 中对 Sodara 选择「显示包内容」，打开 `Contents/Resources/licenses` 即可查看。构建脚本会复制该目录下的文件。组件许可仅适用于对应的上游内容。

## 应用与推理依赖

| 组件 | 来源与用途 | 随附文件 |
| --- | --- | --- |
| Toccata | [上游代码快照](https://github.com/KMnO4-zx/Toccata/tree/40d06410c4101687f32a80e399dc63c4354005f1)。适配了外观设置、选项弹窗与侧边栏，修改说明位于对应源码文件头。 | [Apache-2.0](../resources/licenses/Toccata.txt)、[适配声明](../resources/licenses/Attribution.txt) |
| ONNX Runtime | [Microsoft 1.32.0 arm64 运行库](https://pypi.org/project/onnxruntime/1.32.0/) 与 [1.22.1 C/C++ 接口头文件](https://github.com/microsoft/onnxruntime/tree/v1.22.1/include/onnxruntime/core/session)，用于标准 OCR 与版面分析。 | [MIT](../resources/licenses/ORT.txt)、[上游第三方声明](../resources/licenses/ORT-notices.txt) |
| llama.cpp 与 ggml | [ggml-org v1.2.0](https://github.com/ggml-org/llama.cpp/tree/v1.2.0)，构建 CPU、BLAS、Metal 与多模态推理库。 | [MIT](../resources/licenses/llama.cpp.txt)、[依赖声明](../resources/licenses/llama-dependencies.txt)、[JSON for Modern C++](../resources/licenses/jsonhpp.txt) |

依赖声明还收录了上游源码内的 Wuffs、xxHash、rotate-bits、SHA-1、SHA-256、subprocess.h、miniaudio、Mozilla sgemm 与 YaRN 相关声明。源归档版本与哈希见 [构建依赖脚本](../scripts/dependencies.py)。使用的 macOS 系统框架与系统库由操作系统提供。

## 模型

Sodara 的 [模型清单](../resources/manifests/models.json) 记录了仓库名、修订、文件大小与摘要。以下 PaddlePaddle 官方模型卡均标注 Apache-2.0，详见[许可文本](../resources/licenses/Apache-2.0.txt)。应用内置 Small，其余模型由用户选择安装。

| 模型 | 上游仓库 |
| --- | --- |
| PP-OCRv6 Tiny | [PP-OCRv6_tiny_det_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_det_onnx)、[PP-OCRv6_tiny_rec_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_tiny_rec_onnx) |
| PP-OCRv6 Small | [PP-OCRv6_small_det_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_small_det_onnx)、[PP-OCRv6_small_rec_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_small_rec_onnx) |
| PP-OCRv6 Medium | [PP-OCRv6_medium_det_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_medium_det_onnx)、[PP-OCRv6_medium_rec_onnx](https://huggingface.co/PaddlePaddle/PP-OCRv6_medium_rec_onnx) |
| PaddleOCR-VL-1.8 与 PP-DocLayoutV4 | [PP-DocLayoutV4_onnx](https://huggingface.co/PaddlePaddle/PP-DocLayoutV4_onnx)、[PaddleOCR-VL-1.8-GGUF](https://huggingface.co/PaddlePaddle/PaddleOCR-VL-1.8-GGUF) |
