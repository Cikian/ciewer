# tools/ — 免安装发行版打包工具

产出「解压即用」的发行包：内置 jlink 精简 JRE 21 + 内置 LibreOffice + 应用 jar，
目标机不需要安装 Java，也不需要安装 LibreOffice。

文档导航：

- **改完代码要出包 → `doc/发行版重新打包操作手册.md`**（按改动类型选命令、产物位置、10 秒热替换循环）
- 完整使用 + 打包手册 → `doc/发行版使用与重新打包手册.md`（部署、配置、排障、参数、验收、版本升级）
- 设计与取舍 → `doc/发行版打包方案.md`

## 一键构建

```bash
# Windows（产出 dist/Ciewer-<ver>-windows-x64.{7z|zip}）
pwsh -File tools/build-release.ps1

# Linux（产出 dist/Ciewer-<ver>-linux-x64.tar.gz；需在 Linux 上执行）
./tools/build-release.sh
```

> 正式发行**同时**需要 Windows x64 与 Linux x64 两份产物，`dist/` 里两个压缩包 + `.sha256` 缺一不可。
> 本地只能出当前平台那一份，双平台由 CI 的 `release` 工作流（`release.yml`，默认 `platforms=both`）产出。

常用参数：

| 参数（PowerShell / Shell） | 说明 |
| --- | --- |
| `-SkipBuild` / `--skip-build` | 复用 `server/target/Ciewer-*.jar`，跳过 Maven |
| `-FetchFonts` / `--fetch-fonts` | 字体目录为空时，从 GitHub `google/fonts` 兜底下载思源黑体/宋体（仓库已自带 `assets/fonts/`，正常不需要） |
| `-FetchFontsOnly` / `--fonts-only` | 只同步字体验证一下就退出，不做编译/打包（预热或单独修字体时用） |
| `-SkipCad` / `--skip-cad` | 不内置 CAD 免费方案依赖（**默认是内置的**） |
| `-KeepStaging` / `--keep-staging` | 保留组装中间目录，便于排查 |
| `-Version` / `VERSION=` | 版本号，默认 `5.1.0`（与根 `pom.xml` 一致） |
| `-MavenSettings <path>` / `MAVEN_SETTINGS=<path>` | 指定 Maven `settings.xml`。留空则自动：本机 `~/.m2/settings.xml` 存在就用它 → 否则用仓库的 `settings-aliyun.xml`（CI/干净机器兜底） |
| `-MavenRepoLocal <path>` / `MAVEN_REPO_LOCAL=<path>` | 指定 Maven 本地仓库，覆盖 `settings.xml` 里的 `<localRepository>`（例如 `D:\Develop\Maven\mvn_resp`） |
| `LO_VERSION=`（仅 Linux） | LibreOffice 版本，默认 `7.5.3.2`（与 Windows 内置版本对齐） |
| `LIBREDWG_VERSION=` | LibreDWG 版本，默认 `0.14` |
| `LIBREDWG_BUILD_IMAGE=`（仅 Linux） | 编译 dwg2dxf 用的 docker 镜像，默认 `ubuntu:20.04` |
| `-SkipLoProvision`（仅 Windows） | 缺 LibreOffice 源树时**不要**自动下载解包，直接报错（默认会自动，见下） |
| `-LoVersion <ver>`（仅 Windows） | 自动准备 LibreOffice 用的版本，默认 `7.5.3.2` |
| `-LoProvisionScript <path>`（仅 Windows） | 自动准备脚本路径，默认 `.github/scripts/provision_libreoffice.ps1` |

## 依赖缺失时会自动补

打包机上的大体积依赖基本都能自愈，删了不用手工修：

| 缺什么 | 行为 |
| --- | --- |
| JDK 21（jlink 用） | 自动下载 Temurin JDK 21（约 190MB）到 `tools/deps/` |
| 便携 Python（ezdxf/pymupdf/pillow） | 自动解包 + `pip install`（2~4 分钟） |
| LibreDWG `dwg2dxf` | Windows 下自动下载 win64 release；Linux 下源码编译（docker，`ubuntu:20.04`） |
| **Windows 的 LibreOffice 源树** | 自动调用 `.github/scripts/provision_libreoffice.ps1`：下载官方 MSI（约 343MB）→ `msiexec /a` 解包（约 1.5GB）→ 放到 `server/LibreOfficePortable/App/libreoffice`，首次 5~8 分钟；加 `-SkipLoProvision` 可关闭 |
| Linux 的 LibreOffice | 自动下载 deb 包（官方站点 / 清华镜像 / 官方 stable 三个源） |
| 内置字体 | **仓库自带**（`assets/fonts/`，OFL，随 git 分发）；只有目录被清空且带 `-FetchFonts` 时才从 GitHub raw 兜底下载 |
| 应用 jar | 自动 `mvn package`（除非 `-SkipBuild`，那时缺 jar 会直接报错） |

> 装好的依赖在 `tools/deps/`（约 3.5GB）与 `server/LibreOfficePortable/`（约 0.8GB），都被 gitignore；
> 它们是**构建输入**，不是可随手清掉的缓存。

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
pwsh -File tools/smoke-release.ps1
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

## 打包依赖（`tools/deps/`）与 CI

`tools/deps/` 是**打包依赖库**，不叫 cache 了——发行版必须把这些第三方运行时内置进包，所以它属于构建输入，
不是可以随手清掉的临时缓存（删了下次打包要重新下载约 2GB）：

| 内容 | 说明 |
| --- | --- |
| `jdk-21.*` / `temurin21-jdk-*.zip\|tar.gz` | jlink 生成内置 JRE 用 |
| `fonts/` | （历史位置，已迁到仓库内 `assets/fonts/`） |
| `libredwg-*` / `libredwg-extract/` | CAD 免费方案的 `dwg2dxf` |
| `python-win/` / `python-linux/` / `python-*.zip\|tar.gz` | 便携 Python + ezdxf/pymupdf/pillow |
| `lo-work/`、`lo-msi/`、`LibreOffice_*` | Linux 侧 LibreOffice deb 解包与 Windows CI 侧 MSI 解包 |

Windows 的 LibreOffice 源树另放 `server/LibreOfficePortable/App/libreoffice/`（约 790MB，同样 gitignored），
CI 用 `.github/scripts/provision_libreoffice.ps1` 在打包机上重建。

## Maven 设置与本地仓库

打包脚本**不写死** Maven 配置，按下列优先级选（避免把开发机的私服镜像和 `<localRepository>` 顶掉、依赖被重复下载到 `~/.m2`）：

1. 命令行参数 `-MavenSettings` / `MAVEN_SETTINGS`
2. 本机 `~/.m2/settings.xml`（存在就直接用，交给 Maven 自己读）
3. 仓库自带的 `settings-aliyun.xml`（CI、干净机器的兜底，只把 central 指向阿里云）

本地仓库同理：`-MavenRepoLocal` / `MAVEN_REPO_LOCAL` 优先，否则用 `settings.xml` 里的 `<localRepository>`。

CI：`.github/workflows/release.yml`，`windows-latest` + `ubuntu-22.04` 两个 job 同时出包，
合并后发布到 GitHub Release（含 Windows 与 Linux 两份产物及校验和）。
