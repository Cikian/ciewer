# tools/ — 免安装绿色版打包工具

产出「解压即用」的发行包：内置 jlink 精简 JRE 21 + 内置 LibreOffice + 应用 jar，
目标机不需要安装 Java，也不需要安装 LibreOffice。

文档导航：

- **改完代码要出包 → `doc/绿色版重新打包操作手册.md`**（按改动类型选命令、产物位置、10 秒热替换循环）
- 完整使用 + 打包手册 → `doc/绿色版使用与重新打包手册.md`（部署、配置、排障、参数、验收、版本升级）
- 设计与取舍 → `doc/绿色版打包方案.md`

## 一键构建

```bash
# Windows（产出 dist/Ciewer-<ver>-windows-x64.zip）
pwsh -File tools/build-portable.ps1 -FetchFonts

# Linux（产出 dist/Ciewer-<ver>-linux-x64.tar.gz；需在 Linux 上执行）
./tools/build-portable.sh --fetch-fonts
```

常用参数：

| 参数（PowerShell / Shell） | 说明 |
| --- | --- |
| `-SkipBuild` / `--skip-build` | 复用 `server/target/Ciewer-*.jar`，跳过 Maven |
| `-FetchFonts` / `--fetch-fonts` | 下载思源黑体/宋体（OFL）并打进包内 |
| `-SkipCad` / `--skip-cad` | 不内置 CAD 免费方案依赖（**默认是内置的**） |
| `-KeepStaging` / `--keep-staging` | 保留组装中间目录，便于排查 |
| `-Version` / `VERSION=` | 版本号，默认 `5.0.3` |
| `LO_VERSION=`（仅 Linux） | LibreOffice 版本，默认 `7.5.3.2`（与 Windows 内置版本对齐） |
| `LIBREDWG_VERSION=` | LibreDWG 版本，默认 `0.14` |
| `LIBREDWG_BUILD_IMAGE=`（仅 Linux） | 编译 dwg2dxf 用的 docker 镜像，默认 `ubuntu:20.04` |

## 内置 CAD 依赖（`cad.conversionmodule=3` 免费方案）

dwg/dxf 预览走 `DWG --dwg2dxf--> DXF --python(ezdxf)--> PDF`，这两个外部依赖默认随包内置：

| 内容 | 位置 | 来源 |
| --- | --- | --- |
| `dwg2dxf`（Windows 另带依赖 DLL） | `tools/libredwg/` | Windows: LibreDWG win64 release；Linux: 源码编译（有 docker 时用 `ubuntu:20.04`，保证 dwg2dxf 的 glibc ≤ 2.31） |
| 便携 Python + ezdxf/pymupdf/pillow | `python/` | Windows: python.org embeddable；Linux: python-build-standalone `install_only` |

启动脚本会自动注入 `KK_CAD_FREE_DWG2DXF` / `KK_CAD_FREE_PYTHON` 指向这两个目录。

> ⚠️ 这两个目录**不能**挪到 `file/` 下面：应用每天 3 点会执行 `deleteDirectory(file.dir)`，
> 把整个 `file/` 删掉。这正是"CAD 昨天能用、今天突然报 `Cannot run program "dwg2dxf.exe"`"的典型成因。

## 验收

```powershell
# Windows：解压到含中文/空格的临时目录 -> 启动 -> 真实跑 Office/PDF/文本/压缩包预览 -> 停止并检查残留
pwsh -File tools/smoke-portable.ps1
```

```bash
# Linux：先自检运行环境（glibc / LibreOffice 动态库 / 字体 / 端口），再手工启动验证
cd /path/to/Ciewer-x.y.z-linux-x64/bin && ./check-env.sh && ./startup.sh
```

## 目录约定

打包脚本按下列约定组装包目录，应用侧同步识别：

```
<包根>/
├─ bin/            启动/停止脚本 + 应用 jar
├─ jre/            jlink 精简 JRE 21（24 个模块）
├─ libreoffice/    内置 LibreOffice（program/soffice[.exe]）
├─ tools/libredwg/ CAD 免费方案：dwg2dxf（+依赖 DLL）
├─ python/         CAD 免费方案：便携 Python + ezdxf/pymupdf/pillow
├─ fonts/          内置字体（同时装进 libreoffice/share/fonts/truetype/ciewer）
├─ config/         外部配置（含 ${KK_*} 占位符，保持可重定位）
├─ data/           Office 用户配置 / 临时文件（运行期生成）
├─ file/           预览产物缓存（运行期生成，每日清理）
└─ log/            运行日志（运行期生成）
```

`libreoffice/` 之所以两平台统一命名，是为了让启动脚本和
`LocalOfficeUtils.findBundledOfficeHome()` 用同一套规则定位；历史上
`LibreOfficePortable/App/libreoffice` 仍作为兼容候选保留。

## 缓存与 CI

- 下载物统一放 `tools/cache/`（已 gitignore）：Temurin JDK 21、LibreOffice deb 包、字体。
- CI：`.github/workflows/release-portable.yml`，`windows-latest` + `ubuntu-22.04` 矩阵，
  打 `v*` tag 时自动构建并附加到 Release。
