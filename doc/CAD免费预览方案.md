# CAD（DWG）免费预览方案：DWG → DXF → PDF

> 适用版本：Ciewer 5.0.3（本仓库）
> 目标：预览 DWG 时在服务端转成 PDF，**全程免费、无水印**，且不需要上游改变上传格式。

## 1. 为什么需要这个方案

原实现用 `aspose-cad` 转换 CAD，未购买授权时是评估版：输出会被画上
"Evaluation only. Created with Aspose.CAD…" 文字，以及一条贯穿全图的**黑白虚线大叉**
（在网页上常常表现为"只有一块黑"）。购买 Aspose.CAD for Java 的正规授权需要
US$799（仅 1 个部署点、不允许对公网站使用）或 US$2,397（Developer OEM，允许 Web/应用）。

本方案用两个开源组件替代，效果与商业库相当、无任何授权费用。

## 2. 方案组成

| 步骤 | 组件 | 许可 | 说明 |
|---|---|---|---|
| DWG → DXF | GNU LibreDWG 的 `dwg2dxf` | GPLv3（独立可执行文件，以外部进程调用） | 纯 C 实现，单文件，读取 r13~r2018 的 DWG |
| DXF → PDF | `ezdxf` + `PyMuPDF`（脚本内置 `dxf2pdf.py`） | MIT / AGPL(PyMuPDF 双许可) | 支持图层颜色、线宽、填充(HATCH)、块(INSERT)、尺寸标注、中文文字 |

> LibreDWG 以**独立进程**方式调用（`ProcessBuilder`），不与本项目链接，属于聚合使用；
> 若贵司对 GPL 分发有额外要求，可把第一步替换成免费的 ODA File Converter（见第 7 节），只需改一处配置。

## 3. 一次性安装

### 3.1 LibreDWG（dwg2dxf）

1. 下载 <https://github.com/LibreDWG/libredwg/releases> 里的 `libredwg-<ver>-win64.zip`
   （Linux 用源码编译或发行版包管理器安装 `libredwg-tools`）。
2. 解压后把下面这些文件放进**预览服务数据目录**的 `libredwg/` 子目录，即
   `<file.dir>/libredwg/`（默认 `file.dir` 是应用根目录下的 `file/`）：

   ```
   file/libredwg/dwg2dxf.exe
   file/libredwg/libredwg-0.dll
   file/libredwg/libiconv-2.dll
   file/libredwg/libpcre2-8-0.dll
   file/libredwg/libpcre2-16-0.dll
   ```

3. 验证：`file\libredwg\dwg2dxf.exe -y -o out.dxf 图纸.dwg`，应生成 dxf 文件。

### 3.2 Python 依赖

服务端需要 Python 3.10+（本机为 3.13），并安装：

```bash
python -m pip install ezdxf pymupdf pillow -i https://pypi.tuna.tsinghua.edu.cn/simple
```

验证：

```bash
python -c "import ezdxf, pymupdf, PIL; print('ok')"
```

## 4. 配置

`application.properties` 里 CAD 段落：

```properties
# 3 = 免费方案（dwg/dxf -> svg 或 pdf），输出格式由 cad.preview.type 决定
cad.conversionmodule = 3

# 产物格式：svg（直接落盘 SVG，前端用 svg.ftl 预览）或 pdf（默认推荐）
#   本方案只支持这两种，配成 tif 等会自动退回 pdf
cad.preview.type = ${KK_CAD_PREVIEW_TYPE:svg}

# 大图纸渲染较慢，建议同步调大（本方案实际耗时通常 2~15 秒/张）
cad.timeout = ${KK_CAD_TIMEOUT:300}

# 第一步：dwg2dxf 可执行文件
#   default = 依次查找 <file.dir>/libredwg/dwg2dxf.exe -> <file.dir>/tools/ -> <file.dir>/ -> 系统 PATH
cad.free.dwg2dxf.path = ${KK_CAD_FREE_DWG2DXF:default}

# 第二步：python 解释器（也可以是绝对路径，或某个 venv 里的 python.exe）
cad.free.python.path = ${KK_CAD_FREE_PYTHON:python}

# 渲染脚本，default = 首次运行时自动释放内置 dxf2pdf.py 到 <file.dir>/tools/
cad.free.script.path = ${KK_CAD_FREE_SCRIPT:default}

# 单步外部命令超时（秒）
cad.free.timeout = ${KK_CAD_FREE_TIMEOUT:300}

# 出图背景：white（推荐网页预览）/ black（还原 CAD 黑底）
cad.free.background = ${KK_CAD_FREE_BACKGROUND:white}
```

注意：`cad.conversionmodule = 3` 时产物格式由 `cad.preview.type` 决定（`svg` / `pdf`），
缓存文件名后缀与预览模板都会跟着走：`svg` → `svg.ftl`（矢量、可缩放拖动），`pdf` → `pdf.ftl`（pdf.js）。
`tif` 等本方案产不出来的取值会自动退回 `pdf`，避免缓存名与实际产物不一致。

## 5. 处理流程

```
浏览器 /onlinePreview?url=xxx.dwg
   │
   ├─ CadFilePreviewImpl  →  CadToPdfService.cadFreeToPdfAsync()
   │        │
   │        ├─ ① dwg2dxf.exe -y -o <tmp>.dxf <源>.dwg        （≈0.3s/1MB）
   │        │     失败 → 状态页提示 "DWG转DXF失败，请检查 cad.free.dwg2dxf.path"
   │        │
   │        └─ ② python <file.dir>/tools/dxf2pdf.py <tmp>.dxf <out>.svg|pdf --background white --format svg|pdf
   │              失败 → 状态页提示 "DXF渲染SVG/PDF失败，请检查 python/ezdxf 环境"
   │
   └─ 生成 <cache>.svg 或 <cache>.pdf → 分别走 svg.ftl（可缩放拖动）或 pdf.ftl（pdf.js），
      officePreviewType=image 时同样可转图片
```

第二步脚本按 `--format` 决定产物，记录图元的过程是同一份，只差最后落地：

| 产物 / 路线 | 实现 | 用途 |
| --- | --- | --- |
| `--format svg` | ezdxf `SVGBackend` 记录，保留 CSS 类直接落盘 | 需要无限缩放/内联 DOM；体积约为 PDF 的 1.6~2.8 倍 |
| `--format pdf`（默认） | 同上记录 SVG → 展开 CSS 类 → PyMuPDF 一次性转 PDF | 推荐：文件小、有页面尺寸、可打印标注 |
| `pymupdf`（兜底） | ezdxf 自带 `PyMuPdfBackend` 逐路径绘制 | PDF 路线失败时自动回退；也可 `CEVIEW_CAD_RENDER=pymupdf` 强制 |

> ezdxf 的 SVG 样式是 CSS 类（`.C1`、`.C1F` 这类十六进制类名）。浏览器原生支持，所以 SVG
> 产物保留类即可（体积更小）；但 MuPDF 的 SVG 解析器不认 `<style>` + class 选择器，转 PDF 时
> 必须先把样式展开成行内属性，少了这一步所有 path 都会按默认黑色填充（预览成整片黑块）。

转换是异步的，前端会轮询转换状态页（沿用原有的 `FileConvertStatusManager` 进度机制）。

## 6. 性能与调优

* 实测（同一台开发机，Windows，端到端含转换 + 预览页）：

  | 图纸 | `--format pdf` | `--format svg` |
  | --- | --- | --- |
  | 别墅施工图 1.05MB DWG（1.1 万图元） | 10.5s → 3.5MB PDF | 10.6s → 5.6MB SVG |
  | 基坑监测地铁平面图 1.2MB DXF（1825 图元） | 4.1s → 1.1MB PDF | 4.1s → 3.0MB SVG |

  两者耗时基本一致（出图开销在记录图元那一步），差异主要在产物体积和前端渲染方式。
* 单张图纸占用 1 个渲染进程，建议保持 `cad.thread ≤ CPU 核数/2`。
* 旧版脚本用 PyMuPDF 逐路径绘制，同样两张图分别是 44s 和 **351s**；图元/顶点越多越慢，
  大图纸会长时间停在"文件正在转换中"（看着就是一直加载），这也是本次改成 SVG 中转的原因。
* `cad.free.timeout` 仍保留 300s 作为兜底；正常图纸几秒内出图。
* `<file.dir>/tools/dxf2pdf.py` 是**首次使用时从 jar 里释放**的，jar 升级后内容有变化会自动覆盖重写；
  只有 `cad.free.script.path` 显式指向自定义脚本时才不会被覆盖。
* 同一张图转换后走缓存（`cache.enabled=true`），二次打开是秒开的，性能压力只在首访。

## 7. 可选：用 ODA File Converter 替换第一步

LibreDWG 对少数图纸（加密、极新版本、含自研对象）可能解析失败。ODA File Converter 是
ODA 官方免费工具，DWG 兼容性最好，可以只替换第一步：

1. 安装 ODA File Converter（免费）。
2. 由于它按"目录批处理"工作，写一个小包装脚本（例如 `oda2dxf.bat`），把
   `%1`(dwg) 复制到临时目录、调用 ODA 输出 dxf、再拷到 `-o` 指定的路径。
3. `cad.free.dwg2dxf.path` 指向这个包装脚本即可，第二步不用改。

## 8. 已知限制

* 只渲染**模型空间**（不逐个图框/布局排版），一张图如果有多个图纸框，会像 CAD 里"缩放到全部"那样排在一页上。
* SHX 专有字体（如 `hztxt.shx`）由 ezdxf 自动替换为近似字体，字形可能与 CAD 内有细微差异；把常用 TTF/SHX 放到系统字体目录可改善。
* 代理对象、自定义实体（如天正/浩辰专有对象）可能丢失，这是所有非 Autodesk 内核的通病。
* 首次渲染需要启动 python 进程，比常驻服务略慢；高频场景可考虑把渲染脚本做成常驻服务（不在本方案内）。

## 9. 回滚

把 `cad.conversionmodule` 改回 `1`（aspose-cad）或 `2`（cadviewer）重启即可，
`cad.free.*` 配置留着不影响其它模块。
