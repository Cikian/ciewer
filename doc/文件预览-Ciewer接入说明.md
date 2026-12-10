# 文件在线预览（Ciewer）接入说明

> 适用：管理端（`admin-client`）与大屏端（`stargis-client-web`）的档案管理、数据管理、
> 收发文、提级论证材料。
>
> 结论先说：**所有文件统一走 Ciewer**（含 PDF、图片、ZIP、文本、Office/WPS、CAD、音视频）。
> 前端只负责把文件直链交给 Ciewer 的 `onlinePreview`，再用 iframe 展示；
> 不支持或转换失败由 Ciewer 自己的错误页反馈，业务侧不再按扩展名提前判死。

---

## 一、为什么要接 Ciewer

浏览器原生只能渲染 PDF、图片和纯文本，但**直接打开 PDF 会被后端的
`Content-Disposition: force-download` 变成下载**，ZIP 直连浏览器也不会列目录；
所以 2026-10-22 起改为**所有文件都交给 Ciewer**，由它统一渲染/报错。
`.doc`、`.xls`、`.wps`、`.et`、`.dps` 这些格式浏览器本来就没有渲染能力。

Ciewer 是 Apache-2.0 开源的文档在线预览服务，用 LibreOffice/OpenOffice 把 Office/WPS
转成 PDF/图片，前端通过 iframe 展示。它原生支持本项目需要的全部格式：

| 类别 | 扩展名 |
|---|---|
| 微软 Office | doc / docx / docm / dot / dotx / dotm / xls / xlsx / xlsm / xlt / xltx / xltm / ppt / pptx / pptm / pot / potx / rtf |
| WPS Office | wps / wpt（文字）、et / ett（表格）、dps / dpt（演示） |
| 版式文档 | pdf / ofd |
| 图片 | jpg / jpeg / png / gif / bmp / webp / svg / ico |
| 纯文本 | txt / csv / log / md / xml / json |

> 说明：WPS 的 `.wps/.et/.dps` 与微软 Office 的 `.doc/.xls/.ppt` 是不同容器格式，
> 但处理方式相同（浏览器都不能直接渲染），所以业务侧统一归为 `office` 预览方式。

---

## 二、部署 Ciewer

### 2.1 版本与 JDK

| 版本 | JDK 要求 | 说明 |
|---|---|---|
| 4.4.x | JDK 8 | 与当前业务后端 Java 8 环境最容易共存，推荐内网老服务器使用 |
| 5.0.x | **JDK 21** | 新版本，安全补丁与新格式支持更全；需要单独装 JDK 21，不影响业务后端 |

Ciewer 是**独立进程**，与业务后端（JEECG-Boot / Java 8）互不影响。它需要
LibreOffice（Windows 发行包已内置 Portable 版；Linux 启动脚本会自动安装）。

### 2.1.1 本机当前部署（2026-10-22 已完成）

| 项 | 值 |
|---|---|
| 源码 | `E:\CProject\Open-Source\Ciewer`（v5.0.3） |
| 编译 JDK | `D:\Develop\jdk\jdk-25.0.1`（v5.0.3 要求 JDK 21+；业务后端仍用 Java 8，互不影响） |
| 发行包 | `E:\CProject\Open-Source\Ciewer\server\target\Ciewer-5.0.3.zip` |
| 部署目录 | `E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3` |
| 启动脚本 | `start-ciewer.bat`（已放入启动文件夹，登录后自动拉起） |
| 停止脚本 | `stop-ciewer.bat` |
| 访问地址 | `http://127.0.0.1:8012` |
| 日志 | `E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3\log\Ciewer.log` |

编译命令（源码根目录执行；本机 Maven 默认走 Maven Central 很慢，已用阿里云镜像）：

```powershell
$env:JAVA_HOME='D:\Develop\jdk\jdk-25.0.1'
$env:Path="$env:JAVA_HOME\bin;$env:Path"
mvn -s settings-aliyun.xml -B -DskipTests clean package
```

> v5.0.3 的 `server/pom.xml` 里有一个 `aspose-maven-repository`（只提供 `aspose-cad`）。
> 本机构建时已把该 jar 预装到本地 Maven 仓库，并用 `settings-aliyun.xml` 走阿里云镜像；
> 若换机器重新构建，需要按同样方式处理，否则 Maven 会长时间卡在 aspose 仓库。

### 2.2 Windows 部署（本项目开发/内网 Windows 服务器）

1. 准备 Ciewer 发行包（本机是自编译 v5.0.3，内置 `LibreOfficePortable`）；
2. 解压到例如 `E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3`；
3. 用 JDK 21+ 启动（本机用 `start-ciewer.bat`，内部固定 JDK 25）；
4. 浏览器打开 `http://127.0.0.1:8012/`，能看到 Ciewer 首页即成功；
5. **v5.0.3 必须配置 `trust.host`**：默认是空列表，会拒绝所有预览（表现是 403）。
   本机配置为 `trust.host = 127.0.0.1,localhost`；生产改成业务系统所在主机/IP。
6. 把服务注册为开机启动（本机已用「启动文件夹快捷方式」实现；生产建议用 NSSM/WinSW 注册为 Windows 服务）。

### 2.3 Linux / Docker 部署

```bash
# Docker（最简单；镜像内已带 LibreOffice）
docker run -d --name ciewer \
  -p 8012:8012 \
  -e TZ=Asia/Shanghai \
  keking/ciewer:4.4.0
```

或使用发行包：

```bash
unzip Ciewer-4.4.0.zip -d /opt/ciewer
cd /opt/ciewer/bin
./startup.sh
```

> 生产建议给 Ciewer 配独立域名/端口，只在内网开放；不要直接暴露到公网。

### 2.4 关键配置

Ciewer 的配置文件在 `config/application.properties`（不同版本路径略有差异）：

```properties
server.port=8012
# v5.0.3 必配：允许预览的文件源主机（默认空列表会 403）
# 本机：只允许本机；生产改成业务系统域名/IP
trust.host = 127.0.0.1,localhost
# 如果通过 nginx 子路径反代，必须配 base.url（末尾带斜杠）
# base.url = /fileview/
```

> **重要**：Ciewer 是“服务端拉取文件”的模式。它必须能访问业务后端的静态资源地址
> （例如 `http://<业务后端IP>:9802/api/sys/common/static/...`）。
> 如果 Ciewer 跑在 Docker 或另一台机器上，业务后端地址不能是 `127.0.0.1`。

### 2.5 修改源码后重新编译部署

先判断改了什么，选最省事的方式：

| 改动类型 | 做法 |
|---|---|
| 只改了 Java 代码 | 重新 `mvn package`，**只替换 `bin\Ciewer-5.0.3.jar`**（最快，不重拷 0.7GB LibreOffice） |
| 改了 `src/main/config`、静态页面、依赖 | 用完整 `Ciewer-5.0.3.zip` 重新部署 |
| 只改 `config/application.properties` | **不用编译**，直接改部署目录下的配置，Ciewer 会自动重载（约 5 秒） |

#### 方法 A：一键脚本（推荐）

源码根目录已提供 `rebuild-and-deploy.ps1`：

```powershell
cd E:\CProject\Open-Source\Ciewer

# 只改了 Java 代码（最常用）
.\rebuild-and-deploy.ps1

# 改了配置/静态资源/依赖，用完整发行包重新部署
.\rebuild-and-deploy.ps1 -Full

# 已经编译过，只做部署（替换 jar + 重启）
.\rebuild-and-deploy.ps1 -SkipBuild
```

脚本会自动：

1. 用 JDK 25 执行 `mvn -s settings-aliyun.xml -B -DskipTests clean package`；
2. 停掉 8012 上的 Ciewer；
3. 把旧 `config/application.properties` 和旧 jar 备份到 `deploy\backup-yyyyMMdd-HHmmss`；
4. 默认只替换 jar；`-Full` 才解压完整 zip 并恢复原 config；
5. 启动服务并轮询 `http://127.0.0.1:8012/` 直到返回 200；
6. 失败时打印日志路径，旧版本仍在备份目录，可回滚。

#### 方法 B：手动执行

```powershell
# 1. 编译（必须 JDK 21+；本机用 JDK 25）
$env:JAVA_HOME='D:\Develop\jdk\jdk-25.0.1'
$env:Path="$env:JAVA_HOME\bin;$env:Path"
cd E:\CProject\Open-Source\Ciewer
mvn -s settings-aliyun.xml -B -DskipTests clean package

# 产物：
#   server\target\Ciewer-5.0.3.jar
#   server\target\Ciewer-5.0.3.zip

# 2. 停服务
E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3\stop-ciewer.bat

# 3. 备份配置（重要！新 zip 里的 config 是默认值，trust.host 为空会 403）
$deploy='E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3'
$bak="E:\CProject\Open-Source\Ciewer\deploy\backup-$(Get-Date -Format yyyyMMdd-HHmmss)"
New-Item -ItemType Directory -Force -Path $bak | Out-Null
Copy-Item "$deploy\config\application.properties" "$bak\" -Force
Copy-Item "$deploy\bin\Ciewer-5.0.3.jar" "$bak\" -Force

# 4a. 只改代码：替换 jar
Copy-Item "E:\CProject\Open-Source\Ciewer\server\target\Ciewer-5.0.3.jar" `
          "$deploy\bin\Ciewer-5.0.3.jar" -Force

# 4b. 完整部署（改配置/静态资源/依赖时）
$tmp='E:\CProject\Open-Source\Ciewer\deploy\_extract'
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Expand-Archive 'E:\CProject\Open-Source\Ciewer\server\target\Ciewer-5.0.3.zip' -DestinationPath $tmp -Force
Copy-Item "$tmp\Ciewer-5.0.3\*" $deploy -Recurse -Force
Copy-Item "$bak\application.properties" "$deploy\config\application.properties" -Force
Remove-Item $tmp -Recurse -Force

# 5. 启动
E:\CProject\Open-Source\Ciewer\deploy\Ciewer-5.0.3\start-ciewer.bat

# 6. 验证
(Invoke-WebRequest 'http://127.0.0.1:8012/' -UseBasicParsing).StatusCode
```

#### 编译踩坑提醒

- **必须让 Maven 用 JDK 21+**：先看 `mvn -version` 的 Java version，是 1.8 就会报
  `release version 21 not supported`。
- **aspose-cad 不在 Maven Central**：v5.0.3 的 `server/pom.xml` 有一个
  `aspose-maven-repository`，Maven 会为每个依赖先访问它，网络慢时会卡很久。
  本机已把 `aspose-cad-25.10.jar` 预装到本地 Maven 仓库，并用
  `settings-aliyun.xml` 走阿里云镜像。换机器时按下面处理：
  ```powershell
  # 下载（约 40MB）
  curl.exe -L -o aspose-cad-25.10.jar `
    https://repository.aspose.com/repo/com/aspose/aspose-cad/25.10/aspose-cad-25.10.jar
  # 装进本地仓库
  mvn install:install-file -Dfile=aspose-cad-25.10.jar `
    -DgroupId=com.aspose -DartifactId=aspose-cad -Dversion=25.10 -Dpackaging=jar
  ```
- **不要覆盖 `config/application.properties`**：里面 `trust.host=127.0.0.1,localhost`
  是本机能预览的关键；新包默认是空值，覆盖后会全部 403。
- **只改代码时不要重拷 `LibreOfficePortable`**：0.7GB，完全没必要。
- **版本升级**（如 5.0.3 → 5.0.4）时，jar 名、部署目录名、脚本里的
  `Ciewer-5.0.3.jar` 都要同步改。

#### 回滚

```powershell
# 停服务
...\stop-ciewer.bat
# 把备份里的 jar / application.properties 拷回
Copy-Item ...\backup-20261022-131355\Ciewer-5.0.3.jar ...\bin\ -Force
Copy-Item ...\backup-20261022-131355\application.properties ...\config\ -Force
# 启动
...\start-ciewer.bat
```

---

## 三、业务系统配置

### 3.1 后端

`code/new/server/.env`（从 `.env.example` 复制）：

```properties
# Ciewer 地址，必须带 http:// 或 https://
# 本机部署填 127.0.0.1；生产填 Ciewer 所在服务器的内网 IP/域名
TJ_FILE_VIEW_DOMAIN=http://127.0.0.1:8012
```

对应 yml：

```yaml
jeecg:
  file-view-domain: ${TJ_FILE_VIEW_DOMAIN:http://127.0.0.1:8012}
```

`SysCommentController` 会返回 `${jeecg.file-view-domain}/onlinePreview`，供需要走平台统一
预览入口的页面使用。

### 3.2 前端（管理端 / 大屏端）

构建时配置（`.env.development` / `.env.production` / `.env.test`）：

```properties
# 开发：直连 Ciewer
VUE_APP_ONLINE_BASE_URL=http://127.0.0.1:8012/onlinePreview

# 生产：推荐 nginx 反代，前端用相对路径，换服务器不用重新打包
VUE_APP_ONLINE_BASE_URL=/fileview/onlinePreview
```

运行时配置（`public/static/config.js`，改完刷新页面即可，不需要重新构建）：

```js
window._CONFIG = {
  // ...
  VUE_APP_ONLINE_BASE_URL: 'http://192.168.1.20:8012/onlinePreview'
}
```

> `config/index.js` 会把 `VUE_APP_ONLINE_BASE_URL` 写进
> `window._CONFIG.onlinePreviewDomainURL`；前端预览工具只读这个键。
>
> **两个前端必须指向同一个 Ciewer**，否则会出现“管理端能看、大屏不能看”。

### 3.3 Nginx 反代示例（推荐生产使用）

```nginx
location /fileview/ {
    proxy_pass http://127.0.0.1:8012/;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    # 大文件转换可能较慢，适当放宽超时
    proxy_read_timeout 300s;
    proxy_send_timeout 300s;
}
```

> 注意 `proxy_pass` 末尾的 `/`：`/fileview/onlinePreview` 会被转发到
> `http://127.0.0.1:8012/onlinePreview`。如果少了末尾斜杠，路径会变成
> `/fileview/onlinePreview` 原样转发，Ciewer 会 404。
>
> **子路径部署必须同时改 Ciewer 的 `base.url`**：如果页面能打开但样式/JS 404，
> 在 Ciewer 的 `config/application.properties` 里把
> `base.url=/fileview/`（末尾带斜杠）配好再重启。只配 nginx 不改 `base.url` 时，
> Ciewer 生成的静态资源地址会丢掉 `/fileview` 前缀。

---

## 四、前端实现位置

| 位置 | 说明 |
|---|---|
| `stargis-client-web/src/api/land/filePreview.js` | 大屏端 Ciewer 地址拼装、预览方式兜底、大小格式化 |
| `stargis-client-web/src/views/screen/file-preview/FilePreviewBody.vue` | 大屏端预览内容区（统一 iframe 展示 Ciewer） |
| `stargis-client-web/src/views/screen/file-preview/FilePreviewModal.vue` | 大屏端通用预览弹窗（含新窗口打开/下载） |
| `stargis-client-web/src/views/screen/data/modules/AttachmentPreviewModal.vue` | 数据管理附件预览（复用 FilePreviewBody） |
| `stargis-client-web/src/views/screen/archive/modules/ArchiveFileTable.vue` | 档案维护/查询：卷内文件预览 |
| `stargis-client-web/src/views/screen/archive/modules/ArchiveDetailModal.vue` | 档案详情：卷内文件预览 |
| `stargis-client-web/src/views/screen/archive/modules/doc/DocAttachmentTable.vue` | 收发文附件预览 |
| `stargis-client-web/src/views/screen/escalation/modules/EscalationMaterialTable.vue` | 提级论证材料预览 |
| `admin-client/src/api/land/filePreview.js` | 管理端 Ciewer 地址拼装 |
| `admin-client/src/views/land/archive/modules/ArchiveFilePreviewModal.vue` | 管理端档案卷内文件预览弹窗 |
| `admin-client/src/views/land/data/modules/AttachmentPreviewModal.vue` | 管理端数据附件预览（Office 分支） |

### 4.1 后端接口

新增：

```
GET /land/archive/file/previewInfo?id=
```

返回 `ArchiveFile`，包含：

```json
{
  "id": "...",
  "fileName": "规划许可证.docx",
  "fileExt": "docx",
  "fileSize": 123456,
  "url": "archive/2026/10/xxx.docx",
  "readableSize": "120.56 KB",
  "previewMode": "office",
  "previewable": true
}
```

- `url` 是**相对路径**，前端用 `getJavaFileAccessHttpUrl()` / `getFileAccessHttpUrl()` 拼完整地址；
- `previewMode` 由后端 `FilePreviewUtils` 统一判定，**只用于界面标签**：
  `image / pdf / office / text / archive / cad / media / online`；
  前端不再按它选择渲染器，所有文件都交 Ciewer；
- 该接口会写一条 `t_archive_log` 的「预览」操作记录，所以只在用户真正打开预览时调用。

数据管理附件继续用：

```
GET /land/data/attachment/previewUrl?id=
```

收发文附件、提级论证材料的 `previewMode` 由各自详情/列表查询时补齐（`DocAttachmentServiceImpl`、
`EscalationMaterialServiceImpl` 的 `enrich`），不新增接口。

---

## 五、联调与验收清单

### 5.0 本机实测结果（2026-10-22）

用真实后端静态地址 `http://127.0.0.1:9802/api/sys/common/static/archive/2026/06/DA-2026-DEMO04-02.docx`
与本地测试文件，直接请求 Ciewer `onlinePreview`，结果：

| 文件 | 结果 | 说明 |
|---|---|---|
| 测试文档.docx | HTTP 200 / PDF预览 | LibreOffice 转 PDF，约 1.1 秒 |
| 测试文档.doc | HTTP 200 / PDF预览 | 老 Word 正常 |
| 测试表格.xlsx | HTTP 200 / xlsx 预览 | 前端渲染模式 |
| 测试表格.xls | HTTP 200 / 文件预览 | 转 HTML 渲染 |
| 测试演示.pptx | HTTP 200 / PDF预览 | 约 0.7 秒 |
| 测试文档.wps | HTTP 200 / PDF预览 | WPS 扩展名路由正常 |
| 测试表格.et | HTTP 200 / 文件预览 | WPS 表格路由正常 |
| 测试文档.pdf | HTTP 200 / PDF预览 | 原生 PDF |
| 测试图片.png | HTTP 200 / 图片预览 | 原生图片 |
| 真实档案 .docx（后端静态地址） | HTTP 200 / PDF预览 | 端到端链路打通 |

### 5.1 服务连通

- [ ] `http://<Ciewer>:8012/` 能打开首页；
- [ ] 从 **Ciewer 所在机器** 能访问业务后端静态地址：
      `curl http://<业务后端>:9802/api/sys/common/static/<某个文件路径>`
      （Docker 场景尤其要测，不能是 127.0.0.1）；
- [ ] 前端 `window._CONFIG.onlinePreviewDomainURL` 打印出来是正确地址；
- [ ] 后端启动日志里 `.env` 已加载，`jeecg.file-view-domain` 解析正确。

### 5.2 格式覆盖

- [ ] 图片（jpg/png）——经 Ciewer 显示；
- [ ] PDF——经 Ciewer 显示（不再直连，避免变成下载）；
- [ ] docx——Ciewer 转换后显示；
- [ ] doc（老 Word）——同上；
- [ ] xlsx / xls——同上，能切换 sheet；
- [ ] wps / wpt——同上；
- [ ] et / ett——同上；
- [ ] dps / dpt——同上；
- [ ] ofd——同上；
- [ ] zip / dwg 等——弹窗提示“仅支持下载”，下载按钮可用；
- [ ] 中文文件名——Base64 编码后不乱码；
- [ ] 大文件（例如 50MB 的 PDF/Word）——首次转换有等待提示，最终能打开。

### 5.3 入口覆盖

- [ ] 大屏 → 档案管理 → 档案维护/档案查询 → 文件名点击 → 预览；
- [ ] 大屏 → 档案管理 → 档案详情 → 卷内文件 → 文件名点击 → 预览；
- [ ] 大屏 → 档案管理 → 收发文 → 附件 → 文件名点击 → 预览；
- [ ] 大屏 → 数据管理 → 配套附件管理 → 预览；
- [ ] 大屏 → 数据管理 → 宗地/配套详情 → 附件 → 预览；
- [ ] 大屏 → 提级论证 → 材料 → 预览；
- [ ] 台账/移交/竣工 → 关联档案 → 档案查询 → 档案详情 → 卷内文件 → 预览；
- [ ] 管理端 → 数据管理 → 附件 → 预览（Office 分支）；
- [ ] 管理端 → 档案管理 → 卷内文件 → 文件名点击 → 预览。

---

## 六、常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| 弹窗里 iframe 一片空白 | Ciewer 设置了 `X-Frame-Options` / 反向代理拦截 | 点「新窗口打开」；或在 Ciewer/nginx 放开 iframe 嵌入 |
| 提示“未配置在线预览服务” | 前端 `VUE_APP_ONLINE_BASE_URL` 为空 | 改 `.env` 或 `public/static/config.js`，刷新 |
| Ciewer 首页能开，但预览 404 | Ciewer 拉不到业务后端静态地址 | 用 Ciewer 所在机器 curl 业务静态地址；Docker 不要用 127.0.0.1 |
| Office 转换失败/一直转圈 | LibreOffice 未安装、字体缺失、文件加密 | 看 Ciewer 日志；Linux 装 LibreOffice 与中文字体；加密文件用 `filePassword` 参数 |
| 中文文件名乱码/打不开 | URL 没有做 UTF-8 Base64 | 用 `buildOnlinePreviewUrl()` 统一拼装，不要手写 `btoa(url)` |
| 只有某类文件不能看，其它正常 | Ciewer 未启动、地址错或该格式转换失败 | 检查 8012 端口与防火墙；看 Ciewer 日志中的转换失败原因 |
| 大屏能看、管理端不能看 | 两个前端 `VUE_APP_ONLINE_BASE_URL` 不一致 | 两边配同一个 Ciewer 地址 |

---

## 七、变更记录

| 日期 | 变更 |
|---|---|
| 2026-10-22 | 首次接入 Ciewer：新增后端 `FilePreviewUtils`、档案 `file/previewInfo`；大屏新增通用预览弹窗并接入档案/收发文/数据附件/提级材料；管理端附件预览与档案卷内文件同步支持 Office/WPS；上传白名单补齐 wps/wpt/et/ett/dps/dpt/ofd |
