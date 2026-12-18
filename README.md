<div align="center">
  <img src="docs/images/sodara.png" width="84" alt="Sodara">
  <h1>Sodara</h1>
  <p><strong>在 Mac 上离线提取文档文字，点一下识别结果，就能回到原文核对。</strong></p>
  <p>Apple Silicon &nbsp;·&nbsp; macOS 14.4+ &nbsp;·&nbsp; SwiftUI &nbsp;·&nbsp; Apache-2.0</p>
  <p>
    <a href="https://github.com/Hospital-World/Sodara/releases"><strong>查看发布版本</strong></a> &nbsp; / &nbsp;
    <a href="#安装">安装</a> &nbsp; / &nbsp;
    <a href="#本地开发">本地开发</a> &nbsp; / &nbsp;
    <a href="#性能实测">性能实测</a> &nbsp; / &nbsp;
    <a href="docs/USER_GUIDE.md">使用指南</a>
  </p>
</div>

把一份 PDF、一张截图或整个文件夹拖进 Sodara。左边看原件，右边改文字。需要核对编号、金额或日期时，点选 JSON 中带坐标的文字块，原图会框出对应位置。

<div align="center">
  <img src="docs/images/review.png" width="920" alt="Sodara 校对工作台，右侧选中文档编号，左侧在合成示例文档上框出同一行">
  <br>
  <sub>同一份文档的原图与 JSON 视图。示例使用合成数据。</sub>
</div>

## 工具特点

<table>
  <tbody>
    <tr>
      <td width="50%" valign="top"><strong>离线识别</strong><br>内置 PP-OCRv6 Small，安装后即可断网使用。文档留在 Mac 上，无需注册或 API 密钥。</td>
      <td width="50%" valign="top"><strong>混合 PDF</strong><br>自动读取文字层，对扫描页执行 OCR。遇到乱码或漏字，可选择「按图片重新识别」。</td>
    </tr>
    <tr>
      <td width="50%" valign="top"><strong>截图与扫描件</strong><br>直接粘贴截图，自动校正文字方向。支持 JPG、PNG、TIFF、HEIC、BMP 和 WebP。</td>
      <td width="50%" valign="top"><strong>Word 文档</strong><br>提取 DOCX 正文、表格和内嵌图片。需要按原始分页核对时，可先另存为 PDF。</td>
    </tr>
    <tr>
      <td width="50%" valign="top"><strong>文件夹批处理</strong><br>首次空闲时用合成样本校准并发。一个文件夹归为一组，可同时导出多种格式，保留目录和文件名主体。</td>
      <td width="50%" valign="top"><strong>表格与公式</strong><br>按需启用 PaddleOCR-VL-1.8 与 PP-DocLayoutV4。增强提取失败或结果为空时，自动尝试用 Small 提取文字。</td>
    </tr>
  </tbody>
</table>

### 选哪款模型？

默认用 **Small**。快速筛查大量文档可试 **Tiny**，密集数字和编号可用 **Medium** 复核。需要保留单元格关系、公式或多栏顺序时，再对相关页面或选区开启 **增强提取**。

可选模型在「设置 → 模型管理」中下载，也可导入离线包。下载模型和检查更新需要联网。详见[隐私说明](docs/PRIVACY.md)。

<details>
<summary><strong>查看 10 种导出格式与批量导出示例</strong></summary>

<p align="center"><img src="docs/images/export.png" width="620" alt="批量导出时同时选中 JSON、Markdown 和 TXT"></p>

<table>
  <thead>
    <tr><th align="left">用途</th><th align="left">可选格式</th></tr>
  </thead>
  <tbody>
    <tr>
      <td align="left">阅读与编辑</td><td align="left"><code>TXT</code> <code>Markdown</code> <code>DOCX</code> <code>HTML</code> <code>PDF</code><br><sub>PDF 导出为重新排版的文字版。</sub></td>
    </tr>
    <tr>
      <td align="left">程序处理与复核</td><td align="left"><code>JSON</code> <code>JSONL</code> <code>TSV</code><br><sub>JSON 可重新打开校对，JSONL 每行一页。</sub></td>
    </tr>
    <tr>
      <td align="left">整理表格</td><td align="left"><code>XLSX</code> <code>CSV</code><br><sub>CSV 需要已识别出结构化表格。</sub></td>
    </tr>
  </tbody>
</table>

例如，勾选 TXT、Markdown 和 JSON 后，原文件 `项目/一月/清单.pdf` 在导出目录中对应以下三个文件。

```text
项目/
└── 一月/
    ├── 清单.txt
    ├── 清单.md
    └── 清单.json
```

</details>

## 安装

**开发者预览版 1.0.0-rc.1** 适用于搭载 Apple Silicon 的 Mac，系统要求 macOS 14.4 或更高版本。安装应用无需配置 Python 或 Swift 环境。

1. 预览版发布后，在 [GitHub Releases](https://github.com/Hospital-World/Sodara/releases) 的 `v1.0.0-rc.1` 下，将 DMG 和同名的 `.sha256` 文件下载到同一个目录。
2. 在该目录运行以下命令。确认文件来源可信且校验结果为 `OK`。

   ```sh
   shasum -a 256 -c Sodara-1.0.0-rc.1-arm64-preview.dmg.sha256
   ```

3. 打开 `Sodara-1.0.0-rc.1-arm64-preview.dmg`，阅读「首次安装说明」，将 Sodara 拖入「应用程序」，再从那里启动。

> **首次启动提示**  
> 预览版应用使用临时签名，尚未使用 Developer ID 签名或通过 Apple 公证。macOS 可能阻止首次启动。请先核实来源，再查阅 [Apple 安全说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。校验不符或系统提示文件已损坏、会损害电脑时，请停止安装。

按 <kbd>⌘</kbd> + <kbd>O</kbd> 打开文档，校对后按 <kbd>⌘</kbd> + <kbd>E</kbd> 导出。单个文件上限为 50 MB，PDF 最多 100 页，多帧图片最多 100 帧。[查看输入与导出限制](docs/USER_GUIDE.md#输入与导出限制)

**退出或升级前请先导出。** 当前会话不会自动恢复。要下次继续校对，请保存 Sodara JSON 和原件。JSON 可能包含修改前的文字，分享前请检查。

## 本地开发

需要 Apple Silicon Mac、Swift 工具链、macOS SDK 14.4 或更高版本、Clang、CMake、Python 3 和系统命令行工具。首次构建会联网获取依赖与 Small 权重。

```sh
git clone https://github.com/Hospital-World/Sodara.git
cd Sodara

export SODARA_BUILD="$HOME/Library/Caches/SodaraBuild"
python3 -m venv "$SODARA_BUILD/packaging-env"
source "$SODARA_BUILD/packaging-env/bin/activate"
python3 -m pip install -r scripts/dmg-requirements.txt Pillow

./scripts/build.sh
open "$SODARA_BUILD/dist/Sodara.app"
```

构建产物、依赖和测试样本都放在仓库外。运行 `./scripts/dmg.sh` 可在 `$SODARA_BUILD/dist` 生成本地安装包和校验文件。普通打包不会向 Apple 提交公证。

<details>
<summary><strong>工程结构与推理依赖</strong></summary>

<table>
  <thead>
    <tr><th align="left">目录</th><th align="left">职责</th></tr>
  </thead>
  <tbody>
    <tr>
      <td align="left"><code>apps/sodara-macos</code></td><td align="left">窗口、菜单栏、队列、校对和模型管理</td>
    </tr>
    <tr>
      <td align="left"><code>packages/SodaraUI</code></td><td align="left">侧栏、外观、弹出选择器、进度及本机校准</td>
    </tr>
    <tr>
      <td align="left"><code>packages/DocumentCore</code><br><code>ExportKit</code></td><td align="left">PDFKit、ImageIO、OOXML 读取，结构化结果和导出</td>
    </tr>
    <tr>
      <td align="left"><code>packages/ModelManager</code></td><td align="left">清单校验、下载与离线导入</td>
    </tr>
    <tr>
      <td align="left"><code>packages/OCREngine</code><br><code>VLEngine</code></td><td align="left">C++ 推理进程，通过标准输入输出收发像素及结果</td>
    </tr>
    <tr>
      <td align="left"><code>resources</code></td><td align="left">固定修订的模型清单及第三方许可</td>
    </tr>
  </tbody>
</table>

编译依赖包括 ONNX Runtime 1.32.0 的 arm64 原生库、1.22.1 版 C++ 接口头文件和 llama.cpp v1.2.0。构建过程只复制 Small 权重。更新模型时逐源检查修订与文件哈希，修改 resources/manifests/models.json 后重新打包并做兼容性测试。应用内的重新下载使用此清单固定的版本。

</details>

<details>
<summary><strong>结构化输出与坐标约定</strong></summary>

[JSON Schema v1](docs/sodara-v1.schema.json) 适用于整份 JSON 和 JSONL 的每一行。JSONL 使用 UTF-8，每行只含一页并保留原页码。按 `pages` 和 `blocks` 数组顺序读取。页码在文档内唯一，块 ID 在页内唯一。`original` 为原始文字，`text` 为当前校对文字。

坐标以识别时的页面左上角为原点，按横纵轴分别归一化。没有坐标时使用空数组。手动旋转预览不改变已保存的识别坐标。PDF 文字层宽高以点计，图像 OCR 以像素计，Word 正文没有页面尺寸时为 0。缺少 `confidence` 表示没有置信度。TSV 使用 UTF-8 BOM，反斜杠、换行、回车、制表符均转义，疑似公式的文本加单引号前缀。

</details>

<details>
<summary><strong>验证、回归测试与本机更新</strong></summary>

以下命令沿用上方 SODARA_BUILD。生成样本需在开发环境安装 Pillow，测试界面需登录图形会话。样本和运行记录均留在外部构建目录内。建议使用隔离的开发账户和合成文档进行界面验证。

```sh
python3 scripts/fixtures.py
./scripts/smoke.sh --windows
./scripts/smoke.sh --review
# 以下选项会下载模型，仅在有网络和足够磁盘空间时运行
./scripts/smoke.sh --network
python3 scripts/fetch-model.py tiny medium enhanced
./scripts/smoke.sh --windows --models
```

除 --network 外，smoke.sh 以禁止出站联网的方式运行识别测试。在具备 XCTest 的 Xcode 环境中也可执行 swift test --scratch-path "$SODARA_BUILD/build/tests"。

在同一个终端中沿用构建时的 SODARA_BUILD，运行以下命令。安装脚本先校验应用，同一构建会保留当前会话。更新时等待旧版正常退出，再原子替换应用并启动单个实例。若取消退出或一分钟内未退出，会保留旧版。会话仅存在于内存中，更新前可导出 JSON 保存需要保留的文档。

```sh
./scripts/build.sh
swift scripts/install-local.swift
```

</details>

## 性能实测

**Apple M3 Pro · 18 GB 统一内存**。以下是同一台 Mac 的两轮历史测试。两轮使用不同版本和样本，各自在同一组页面内比较。当前候选版尚未复跑完整基准。

### 四款模型处理同一批 416 页要多久？

Sodara 0.4.12，单路运行。47 份 PDF 共 310 页，另有 106 张 PNG。所有页面都按图片识别，包括有文字层的 46 页。

<table>
  <thead>
    <tr>
      <th rowspan="2" align="left">模型</th>
      <th colspan="3">全量测速 · 416 页</th>
      <th colspan="2">片段抽核 · 48 页</th>
    </tr>
    <tr>
      <th>总耗时</th><th>秒 / 页</th><th>非空页数</th>
      <th>字符准确率</th><th>数字命中率</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td align="left">Tiny</td><td align="right">6 分 25 秒</td><td align="right"><strong>0.93</strong></td><td align="right">416/416</td><td align="right">94.12%</td><td align="right">88.07%</td>
    </tr>
    <tr>
      <td align="left"><strong>Small</strong> <sub>默认</sub></td><td align="right">18 分 52 秒</td><td align="right">2.72</td><td align="right">416/416</td><td align="right">95.05%</td><td align="right">91.48%</td>
    </tr>
    <tr>
      <td align="left">Medium</td><td align="right">75 分 27 秒</td><td align="right">10.88</td><td align="right">416/416</td><td align="right"><strong>95.91%</strong></td><td align="right"><strong>95.45%</strong></td>
    </tr>
    <tr>
      <td align="left">VL-1.8 + Layout</td><td align="right">95 分 48 秒</td><td align="right">13.82</td><td align="right">374/416</td><td align="right">94.45%</td><td align="right">93.75%</td>
    </tr>
  </tbody>
</table>

**为什么默认选 Small？** 这批样本中，Medium 的字符准确率比 Small 高 0.86 个百分点，总耗时约为 4 倍。Tiny 完成得最快，数字命中率比 Small 低 3.41 个百分点。日常批量处理可以先用 Small，再用 Medium 复核关键数字。

**增强提取适合什么？** 在抽核的 21 页表格中，VL 生成了 18 页结构化表格，正确还原 101 组单元格关系中的 77 组。三款标准模型能提取表格中的文字，但在该轮测试中没有生成结构化表格。VL 在全量测试中出现 42 页异常，表中保留了这些失败记录。

<details>
<summary><strong>查看抽样、计时和准确率的计算方法</strong></summary>

- **时间**包含按文件加载模型、页面渲染、像素传递、推理与解析，计入失败页耗时。未计文件打开、排队、写盘或界面操作。超出导入限制的长 PDF 由评测程序分段读取。
- **抽样**按来源、文字层与文件类型分层选取 48 页。用本机 Vision 定位候选区域，再对照原图转录 375 个可辨认片段，共 3,011 个标准化字符。样本偏向可读区域，无法推算整页准确率。
- **字符准确率**为 1 减去字符错误率。对文本做 Unicode NFC 标准化、去除空白，保留大小写、标点和单位。按总编辑距离除以参考字符数计算错误率。四款模型的抽样置信区间有重叠，细小差距应谨慎解读。
- **数字命中率**按片段比较数字及小数的出现次数，日期按数字段分别计数。完整日期、编号或金额仍需核对原件。
- **非空结果**只表示引擎返回了文字块。VL 使用 PaddleOCR-VL-1.8 与 PP-DocLayoutV4，该轮历史测试未使用后续版本的 Small 自动回退。

</details>

### 并发能快多少？

Sodara 0.4.13，在同一组 24 页上比较并发档位。其中 12 页来自独立文件，12 页来自长 PDF。每档分四批执行。

<table>
  <thead>
    <tr>
      <th rowspan="2" align="left">模型</th>
      <th rowspan="2">单路<br><sub>页 / 分钟</sub></th>
      <th colspan="3">本机均衡档</th>
    </tr>
    <tr><th>并发数</th><th>页 / 分钟</th><th>相对单路</th></tr>
  </thead>
  <tbody>
    <tr>
      <td align="left">Tiny</td><td align="right">37.65</td><td align="center">3 路</td><td align="right">63.06</td><td align="right">1.67×</td>
    </tr>
    <tr>
      <td align="left"><strong>Small</strong> <sub>默认</sub></td><td align="right">17.20</td><td align="center">2 路</td><td align="right">24.63</td><td align="right">1.43×</td>
    </tr>
    <tr>
      <td align="left">Medium</td><td align="right">5.11</td><td align="center">2 路</td><td align="right">6.54</td><td align="right">1.28×</td>
    </tr>
    <tr>
      <td align="left">VL-1.8 + Layout</td><td align="right">3.60</td><td align="center">1 路</td><td align="right">3.60</td><td align="right">1.00×</td>
    </tr>
  </tbody>
</table>

Small 用两路时，批量吞吐提高约 **43%**，单页 P95 耗时也从 5.06 秒升至 6.83 秒。处理整批文件更快，单页等待可能更长。

均衡档选取结果与单路一致、负载可接受且达到最高吞吐 90% 的最少路数。每批仅计时一次，以上档位只供这台 Mac 参考。其他设备建议保留「智能调节」，也可在「偏好设置 → 处理性能」重新测速。

## 开源许可

Sodara 自有源码采用 [Apache License 2.0](resources/licenses/Apache-2.0.txt)。模型与运行库的来源及许可见[第三方声明](docs/THIRD_PARTY.md)。

[更新日志](CHANGELOG.md) · [候选版说明](docs/RELEASE_NOTES.md) · [发布流程](docs/RELEASING.md) · [反馈问题](https://github.com/Hospital-World/Sodara/issues)

提交反馈时，请附 macOS 版本、芯片、内存、模型和复现步骤。请使用合成样本或脱敏示例，避免公开原件、个人信息或未经检查的 JSON。
