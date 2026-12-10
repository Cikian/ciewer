<div align="center">

# Ciewer

**文件在线预览服务** —— 一个 HTTP 接口，把服务器上的文档变成浏览器里能看、能翻页的页面。

[![Java CI](https://github.com/Cikian/ciewer/actions/workflows/maven.yml/badge.svg)](https://github.com/Cikian/ciewer/actions/workflows/maven.yml)
[![Release](https://img.shields.io/github/v/release/Cikian/ciewer?label=release)](https://github.com/Cikian/ciewer/releases)
[![Java](https://img.shields.io/badge/Java-21-1f6feb)](https://adoptium.net/)
[![License](https://img.shields.io/github/license/Cikian/ciewer)](LICENSE)

[English](README.md) · **简体中文**

</div>

> **⚠️ 重构进行中**：`master` 分支正在重写，接口、目录结构与配置项都可能变动，暂不建议直接用于生产。
> 需要立刻能跑的版本，请用 [Releases](https://github.com/Cikian/ciewer/releases) 里的免安装发行版。

## 项目简介

Ciewer 把「各种格式的文件」统一成「浏览器能看的东西」：

- 传入文件地址（`http` / `https` / `ftp` / 本地路径），返回可直接 `iframe` 嵌入的预览页面
- Office、PDF、OFD、CAD、压缩包、图片、音视频、3D 模型等按类型走各自的转换链路
- 重量级依赖（LibreOffice、LibreDWG、便携 Python、字体）全部收敛在服务端，接入方只要拼一个 URL

技术栈：Spring Boot 3.5 · JDK 21 · Freemarker · JODConverter + LibreOffice · PDF.js / 各类前端渲染器 · Redisson（可选，默认关闭）。

## 支持的文件类型

| 分类 | 格式 |
| --- | --- |
| Office | `doc` `docx` `xls` `xlsx` `xlsm` `ppt` `pptx` `pptm` `csv` `tsv` `dot` `dotx` `dotm` `xlt` `xltm` `xlam` `xla` `pages` |
| WPS | `wps` `dps` `et` `ett` `wpt` |
| OpenDocument / LibreOffice | `odt` `ods` `ots` `odp` `otp` `ott` `fodt` `fods` `sxw` |
| 固定版式文档 | `pdf` `ofd` `rtf` |
| 绘图与流程图 | `vsd` `vsdx` `bpmn` `drawio` `xmind` |
| CAD | `dwg` `dxf` `dwf` `dwfx` `dwt` `dng` `cf2` `plt` `igs` `iges` |
| 3D 模型 | `obj` `3ds` `stl` `ply` `gltf` `glb` `off` `3dm` `fbx` `dae` `wrl` `3mf` `ifc` `brep` `step` `fcstd` `bim` |
| 压缩包 | `zip` `rar` `7z` `jar` `tar` `gz` `tgz`（可在页面内点开压缩包里的文件继续预览） |
| 图片 | `jpg` `jpeg` `png` `gif` `bmp` `ico` `jfif` `webp` `heic` `heif` `tif` `tiff` `tga` `svg` `wmf` `emf` `psd` `eps` |
| 音视频 | `mp3` `wav` `mp4` `flv` `avi` `mov` `webm` `mkv` `mpeg` `ogg` `mpg` `wmv` `3gp` `ts` `rm` `rmvb` |
| 文本 / 代码 | `txt` `log` `md` `json` `xml` `html` `properties` `java` `py` `js` `css` `sql` `sh` `bat` `c` `cpp` `php` … 以及 `xbrl` |
| 其它 | `eml` `msg`（邮件）· `epub`（电子书）· `dcm`（医疗影像） |

> 类型清单由 `FileHandlerService` 与各预览实现决定，新增格式的门槛很低：实现 `FilePreview` 接口即可。

## 快速开始

### 方式一：免安装发行版（推荐）

到 [Releases](https://github.com/Cikian/ciewer/releases) 下载对应平台的压缩包，解压即用，**目标机不需要装 Java，也不需要装 LibreOffice**。

| 平台 | 启动 | 说明 |
| --- | --- | --- |
| Windows x64 | 双击 `bin\startup.bat` | 包内已带精简 JRE、LibreOffice、中文字体、CAD 依赖 |
| Linux x64 | `cd bin && ./check-env.sh && ./startup.sh` | 需要 glibc ≥ 2.31（Ubuntu 20.04 / UOS / Debian 11 及以上） |

启动后浏览器打开 <http://127.0.0.1:8012/> 即为演示首页，可上传本地文件试预览。

### 方式二：源码运行

需要 **JDK 21** 与 Maven。

```bash
# 1. 准备外部转换器：LibreOffice（Office 类预览必需）。
#    Windows 下可把便携版解压到 server/LibreOfficePortable/App/libreoffice，
#    或直接安装 LibreOffice 并保证 soffice 在 PATH 里。

# 2. 开发模式启动（资源热加载，改模板/CSS 不用重启）
./server/src/main/bin/dev.sh

# 或者：打包后运行
mvn -q -pl server -DskipTests package
java -Dfile.encoding=UTF-8 -jar server/target/Ciewer-*.jar
```

默认端口 `8012`，配置在 `server/src/main/config/application.properties`。

### 方式三：Docker

```bash
mvn -q -pl server -DskipTests package          # 先产出 server/target/Ciewer-*.jar
docker build -t ciewer:5.1.0 .                 # 基础镜像构建见 docker/ciewer-base/README.md
docker run -p 8012:8012 ciewer:5.1.0
```

## 预览接口

### `GET /onlinePreview`

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `url` | 是 | 文件地址，**Base64 + URLEncode 双重编码** |
| `key` | 否 | 访问密码，与配置 `kk.key` 对应 |
| `encryption` | 否 | 加密标识（配合 `aes.key`） |
| `page` | 否 | 打开时定位的页码 |
| `highlightall` | 否 | 文本预览是否高亮全部关键字 |

```bash
# base64url 用任意工具生成，等价于 base64(urlencode(fileUrl)) 再 urlencode 一次
curl "http://127.0.0.1:8012/onlinePreview?url=$(printf '%s' 'http%3A%2F%2Fexample.com%2Fdemo.docx' | base64 | jq -sRr @uri)"
```

```java
String fileUrl = "http://example.com/demo.docx";
String encoded = URLEncoder.encode(fileUrl, StandardCharsets.UTF_8);
String base64  = Base64.getEncoder().encodeToString(encoded.getBytes(StandardCharsets.UTF_8));
String preview = "http://127.0.0.1:8012/onlinePreview?url="
               + URLEncoder.encode(base64, StandardCharsets.UTF_8);
// 把 preview 直接丢进 <iframe src="..."> 即可
```

### 其它接口

| 接口 | 用途 |
| --- | --- |
| `GET /picturesPreview` | 多图组合预览（传入多张图片地址） |
| `GET /getCorsFile` | 跨域取文件（受 `trust.host` 约束） |
| `POST /fileUpload` · `/createFolder` · `/deleteFile` · `/listFiles` | 演示目录的增删查；默认关闭上传与删除 |
| `GET /` · `/index` · `/integrated` | 演示首页与集成示例页 |
| `GET /actuator/health` | 健康检查（默认只暴露汇总状态） |

## 预览效果

| Office（pdf 模式） | Office（图片模式） |
| --- | --- |
| ![doc-pdf](doc/img/preview/preview-doc-pdf.png) | ![doc-image](doc/img/preview/preview-doc-image.png) |
| **Excel 纯前端渲染** | **压缩包内嵌预览** |
| ![xlsx](doc/img/preview/preview-xlsx-web.png) | ![zip](doc/img/preview/preview-zip-inner.png) |
| **CAD** | **3D 模型** |
| ![cad](doc/img/preview/preview-cad-pdf.png) | ![3d](doc/img/preview/preview-3ds.png) |
| **BPMN 流程图** | **医疗影像 DCM** |
| ![bpmn](doc/img/preview/preview-bpmn.png) | ![dcm](doc/img/preview/preview-dcm.png) |

<details>
<summary>展开看更多格式的截图</summary>

| 格式 | 截图 |
| --- | --- |
| 文本 | ![text](doc/img/preview/preview-text.png) |
| 图片 | ![image](doc/img/preview/preview-image.png) |
| PPT（pdf / image） | ![ppt-pdf](doc/img/preview/preview-ppt-pdf.png) · ![ppt-image](doc/img/preview/preview-ppt-image.png) |
| PDF（pdf / image） | ![pdf-pdf](doc/img/preview/preview-pdf-pdf.png) · ![pdf-image](doc/img/preview/preview-pdf-image.png) |
| Excel | ![xls](doc/img/preview/preview-xls.png) |
| 压缩包 | ![zip](doc/img/preview/preview-zip.png) |
| 视频 / 音频 | ![video](doc/img/preview/preview-video.png) · ![audio](doc/img/preview/preview-audio.png) |
| CAD（image） | ![cad-image](doc/img/preview/preview-cad-image.png) |
| Drawio | ![drawio](doc/img/preview/preview-drawio.png) |
| XMind | ![xmind](doc/img/preview/preview-xmind.png) |

</details>

## 配置要点

运行时配置在 `server/src/main/config/application.properties`，几乎所有项都可以用环境变量覆盖：

| 环境变量 | 默认 | 说明 |
| --- | --- | --- |
| `KK_SERVER_PORT` | `8012` | 服务端口 |
| `KK_OFFICE_PREVIEW_TYPE` | `pdf` | Office/PDF 预览模式：`pdf` 或 `image`（大文件转图更省流量，内网转 pdf 更快） |
| `KK_OFFICE_PORTS` | `2001,2002` | LibreOffice 进程端口池 |
| `KK_OFFICE_KILL_EXISTING` | `true` | 启动时是否清掉已有的 `soffice`（桌面在编辑 Office 的机器上建议设 `false`，发行版默认就是 `false`） |
| `KK_TRUST_HOST` / `KK_NOT_TRUST_HOST` | `default` | 受信 / 不受信域名，用于限制预览源 |
| `KK_BASE_URL` | `default` | 服务对外地址（反代、子路径部署时配置） |
| `WATERMARK_*` | 空 | 水印文案、字体、颜色、透明度、间距、角度 |
| `cad.conversionmodule` | `1` | CAD 转换模块：`1` = Aspose（未授权有水印），`3` = 免费方案（LibreDWG `dwg2dxf` + Python `ezdxf`/`pymupdf`，发行版内置） |

> `file.upload.disable` 默认 `true`：演示用上传/建目录/删除接口默认全部关闭。

## 目录结构

```
server/
  src/main/java/cn/keking/          应用代码（预览实现、转换链路、工具类）
  src/main/resources/web/           Freemarker 预览模板（pdf.ftl / picture.ftl / compress.ftl …）
  src/main/resources/static/        前端静态资源（pdf.js、drawio、ofd、cadviewer、3D 查看器等）
  src/main/bin/                     本地与发行包共用的启动/停止脚本
  src/main/config/                  运行时配置 application.properties
tools/
  build-release.ps1|.sh            免安装发行版打包脚本（Windows / Linux）
  smoke-release.ps1                发行版验收脚本（解压后真跑一遍预览）
tests/e2e/                          Playwright E2E 与测试样本
doc/                                设计文档、接入说明、打包手册
.github/workflows/                  CI（构建体检 + 手动发行版打包发布）
```

## 打包与发布

发行版由 CI 手动触发出包，产物直接挂到 GitHub Releases：

```
Actions → release → Run workflow
   version           版本号（留空取 pom.xml）
   platforms         both / windows / linux
   draft             先发草稿
   libreoffice_version
```

工作流会自行准备打包机上的 JDK、LibreOffice（官方 MSI 解包或便携版）、LibreDWG、便携 Python 与中文字体，
仓库里不需要提交这些大体积二进制（唯一入库的二进制是 `assets/fonts/` 下的两个 OFL 中文字体，约 43MB）。本地同样可跑：`pwsh -File tools/build-release.ps1`（产物在 `dist/`，已 gitignore）。

**发行版只有一种产物**：`dist/` 下内置 JRE + LibreOffice + 字体 + CAD 依赖的压缩包（`Ciewer-<ver>-windows-x64.{7z|zip}`、
`Ciewer-<ver>-linux-x64.tar.gz`）及其 `.sha256`。正式发布必须**同时**包含 Windows x64 与 Linux x64 两份，
`platforms` 默认就是 `both`；只出单平台视为内部试用包，不挂 Release。
`mvn package` 现在只产出 `server/target/Ciewer-<ver>.jar`（旧 maven-assembly 的 zip/tar.gz 已移除）。

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [doc/文件预览-Ciewer接入说明.md](doc/文件预览-Ciewer接入说明.md) | 接入方视角：URL 编码、鉴权、跨域、常见坑 |
| [doc/发行版使用与重新打包手册.md](doc/发行版使用与重新打包手册.md) | 发行包怎么用、怎么重打 |
| [doc/发行版打包方案.md](doc/发行版打包方案.md) | 打包设计（目录约定、体积、CAD 依赖） |
| [doc/CAD免费预览方案.md](doc/CAD免费预览方案.md) | DWG → DXF → PDF 链路与两个外部依赖 |
| [tools/README.md](tools/README.md) | 打包/验收脚本参数 |
| [SECURITY.md](SECURITY.md) · [SECURITY_CONFIG.md](SECURITY_CONFIG.md) | 安全策略与加固配置 |

## 安全

- 预览源受 `trust.host` / `not.trust.host` 约束，禁止借参数绕过
- 上传、建目录、删除接口默认关闭；开启后只允许演示目录内的路径
- 不可信 HTML/EPUB 预览放在无同源权限的 iframe 沙箱中，默认禁用脚本
- 压缩包预览在受限流程内生成目录树，不暴露独立目录接口
- 默认只开放汇总健康状态，不暴露 health 明细、info 与 metrics

历史安全修复（含 GHSA 编号）见 [Releases](https://github.com/Cikian/ciewer/releases) 与 git 历史。

## 许可证与致谢

本项目以 [Apache License 2.0](LICENSE) 开源。

Ciewer 源自 [kkFileView](https://github.com/kekingcn/kkFileView)（凯京集团开源）并做了大量二次开发，
感谢原作者与社区；前端各格式渲染器（pdf.js、bpmn-js、drawio、ofdview、Online3DViewer、dcmjs、xmind-embed-viewer、epub.js、sevenzipjbinding 等）
遵循各自的开源协议，许可文件随依赖目录一并分发。
