# AGENTS.md

This document is for coding agents and automation tools working in this repository.

## Project Overview

- Project: `Ciewer`
- Stack: Spring Boot + Freemarker + Redis/Redisson (optional) + JODConverter + front-end preview pages
- Main module: `server`
- Default local URL: `http://127.0.0.1:8012/`
- Release packages: `https://github.com/Cikian/ciewer/releases`（免安装发行版，内置 JRE + LibreOffice）

This repository is a document preview service. Most user-facing work falls into one of these areas:

1. preview routing and file-type dispatch
2. conversion pipelines for Office / PDF / CAD / archives / images
3. Freemarker preview templates under `server/src/main/resources/web`
4. CI, E2E fixtures, and production deployment automation

## Repository Layout

- `server/`
  Main application code, templates, config, packaged artifacts
- `server/src/main/java/cn/keking/`
  Core Java application code
- `server/src/main/resources/web/`
  Freemarker preview templates
- `server/src/main/resources/static/`
  Front-end static assets used by preview pages
- `server/src/main/config/`
  Main runtime config files
- `server/src/main/bin/`
  Local startup/dev scripts
- `tests/e2e/`
  Playwright-based end-to-end tests and fixtures
- `.github/workflows/`
  CI and deployment workflows
- `.github/scripts/`
  CI helper scripts（LibreOffice 内置目录准备等；WinRM 部署脚本仅留作参考）

## Key Entry Points

- App entry:
  - `server/src/main/java/cn/keking/ServerMain.java`
- Preview controller:
  - `server/src/main/java/cn/keking/web/controller/OnlinePreviewController.java`
- File attribute parsing / request handling:
  - `server/src/main/java/cn/keking/service/FileHandlerService.java`
- Office preview flow:
  - `server/src/main/java/cn/keking/service/impl/OfficeFilePreviewImpl.java`
- PDF preview flow:
  - `server/src/main/java/cn/keking/service/impl/PdfFilePreviewImpl.java`
- Archive extraction:
  - `server/src/main/java/cn/keking/service/CompressFileReader.java`

## Important Templates

- `server/src/main/resources/web/compress.ftl`
  Archive directory/tree preview page
- `server/src/main/resources/web/pdf.ftl`
  PDF preview container page
- `server/src/main/resources/web/picture.ftl`
  Single image preview page
- `server/src/main/resources/web/officePicture.ftl`
  Office/PDF image-mode preview page
- `server/src/main/resources/web/officeweb.ftl`
  Front-end xlsx/html preview page

When debugging UX issues, inspect the exact template selected by the preview flow first. Do not assume two similar preview pages share the same CSS or behavior.

## Local Development

### Recommended dev mode

Use:

```bash
./server/src/main/bin/dev.sh
```

This runs Spring Boot with resource hot reload using:

- `spring-boot:run`
- `-Dspring-boot.run.addResources=true`
- `server/src/main/config/application.properties`

For front-end template or CSS/JS edits, prefer `dev.sh` over rebuilding jars repeatedly.

### Jar build

```bash
mvn -q -pl server -DskipTests package
```

### Main test command used in CI

```bash
mvn -B package -Dmaven.test.skip=true --file pom.xml
```

## Configuration Notes

Primary runtime config used by the scripts and defaults committed in this repository:

- `server/src/main/config/application.properties`

Optional environment-specific config:

- `server/src/main/config/test.properties`

Be careful: the repository defaults point at `application.properties`. If a deployment environment explicitly starts the app with `test.properties`, treat that as an environment-specific override rather than the repository default. Always verify the actual startup command before assuming which config file is active.

Examples of config that commonly affects behavior:

- `office.preview.type`
- `office.preview.switch.disabled`
- `trust.host`
- `not.trust.host`
- `file.upload.disable`

## Preview Behavior Notes

- Office files can render in `pdf` mode or `image` mode.
- PDF preview uses `pdf.ftl`.
- Single images use `picture.ftl`.
- Office image-mode previews use `officePicture.ftl`.
- Archive previews are not simple file lists; they can load nested previews via the archive UI in `compress.ftl`.

When changing preview defaults, verify both:

1. server-side default config
2. front-end mode-switch links/buttons

## Archive Preview Notes

Archive preview is a sensitive area because it combines:

- directory tree generation
- extraction to disk
- nested preview URL construction
- inline iframe loading

If an archive-contained Office file gets stuck on loading:

1. verify the extracted file on disk is not corrupted
2. verify conversion output exists
3. verify the preview template points to the correct generated artifact
4. verify the running Office manager / LibreOffice process is healthy

Do not assume “loading forever” is a front-end issue.

## Testing

### Targeted Java tests

Example targeted test:

```bash
mvn -q -pl server -Dtest=PdfViewerCompatibilityTests test
```

### E2E tests

See:

- `tests/e2e/README.md`

PR E2E currently covers:

- common preview smoke tests
- Office smoke tests
- archive smoke tests
- basic security and performance checks

## CI / Delivery

### CI

- `maven.yml`
  - builds on `push` to `master`
  - builds on PRs targeting `master`
  - runs the Linux security regression tests, and uploads the plain jar (`server/target/Ciewer-*.jar`) as a workflow artifact
    (`maven-assembly` 产出的 zip/tar.gz 已于 2026-12 移除，只有 jar 与 `dist/` 发行版两种东西）

Only `maven.yml` and `release.yml` are kept in this repo (2026-12); the old PR-E2E, nightly-E2E,
auto-deploy and issue-bot workflows were removed while the project is being refactored.
`tests/e2e/` still exists and can be run locally — see `tests/e2e/README.md`.

### Production deployment

There is **no automatic production deployment** at the moment. The WinRM deploy workflow was removed;
its scripts are kept for reference only:

- `.github/scripts/remote_windows_deploy.ps1`
- `.github/scripts/deploy_windows_winrm.py`
- `.github/scripts/test_windows_deploy.ps1`
- `doc/ci-auto-deploy.md` (design notes)

Release process now is: build a release package (`release` workflow, manual trigger) → it publishes to GitHub Releases.

Important operational detail:

- the committed `bin/startup.bat` in this repo points at `..\config\application.properties`
- if production uses a different config file, treat that as an out-of-repo server override rather than a repository default

If a production config change “does not take effect”, inspect the actual startup command or deployed `startup.bat` on the server first and verify which config file path it is using.

### 免安装发行版打包（内置 JRE + LibreOffice）

- 构建脚本：`tools/build-release.ps1`（Windows）、`tools/build-release.sh`（Linux），产出在 `dist/`（gitignored）
- 验收脚本：`tools/smoke-release.ps1`（解压到含中文/空格的临时目录 → 真跑 Office/PDF/文本/压缩包预览 → 检查残留进程）
- 设计文档：`doc/发行版打包方案.md`；使用说明：`tools/README.md`
- 目录约定：内置运行时统一放 `<包根>/jre` 与 `<包根>/libreoffice`，由启动脚本注入 `KK_OFFICE_HOME`，
  `LocalOfficeUtils.findBundledOfficeHome()` 以同一规则兜底（`LibreOfficePortable/App/libreoffice` 为兼容候选）
- `office.plugin.kill.existing.process`（默认 `true`）：发行版打包时置为 `false`，避免杀掉用户桌面正在编辑的 soffice
- **CAD 免费方案（`cad.conversionmodule=3`）依赖两个外部程序**：`dwg2dxf`（GNU LibreDWG）+ `python`（ezdxf/pymupdf）。
  发行版把它们内置在 `<包根>/tools/libredwg/` 与 `<包根>/python/`，并注入 `KK_CAD_FREE_DWG2DXF` / `KK_CAD_FREE_PYTHON`。
  **绝不能放进 `file/`** —— `SchedulerCleanConfig` 每日 3 点执行 `KkFileUtils.deleteDirectory(file.dir)`，会把整个 `file/` 删掉
  （这是"CAD 昨天能用、今天报 Cannot run program dwg2dxf"的经典成因）
- 改 `bin/startup.*`、`bin/check-env.sh`、`bin/stop-office.ps1` 后必须重跑 `tools/build-release.*`，这些脚本是**被复制进发行包**的，不是运行期从 classpath 读
- 打包依赖缺失基本自愈：JDK 21 / 便携 Python / LibreDWG 自动下载，Linux 的 LibreOffice deb 自动下载；
  **Windows 的 LibreOffice 源树**缺失时 `build-release.ps1` 会自动调用 `.github/scripts/provision_libreoffice.ps1`
  （官方 MSI + `msiexec /a`，首次 5~8 分钟），离线环境用 `-SkipLoProvision` 关闭；字体随仓库分发（`assets/fonts/`，OFL），无需下载

## Working Conventions For Agents

- Prefer minimal, targeted changes over wide refactors.
- Inspect the active preview template before editing CSS.
- Verify whether behavior is controlled by config, back-end routing, or front-end template logic before changing code.
- For production/debug tasks, distinguish clearly between:
  - repository source defaults
  - deployed server config
  - runtime process arguments
- When changing defaults, mention whether the change affects:
  - local dev only
  - repository default config
  - deployed server config
  - existing query-param overrides

## Suggested Validation Checklist

For preview-related changes, validate as many of these as apply:

1. target URL returns `200`
2. selected template is the expected one
3. generated intermediate artifacts exist when required
4. target UI element or style change is actually present in rendered HTML
5. targeted Java test passes
6. relevant E2E path is still compatible

## Non-Goals

This file is not a replacement for user-facing product documentation. Keep it focused on helping coding agents navigate the codebase and make correct changes faster.
