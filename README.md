<div align="center">

# Ciewer

**Self-hosted file preview service** — one HTTP endpoint that turns documents on your server into pages a browser can actually render.

[![Java CI](https://github.com/Cikian/ciewer/actions/workflows/maven.yml/badge.svg)](https://github.com/Cikian/ciewer/actions/workflows/maven.yml)
[![Release](https://img.shields.io/github/v/release/Cikian/ciewer?label=release)](https://github.com/Cikian/ciewer/releases)
[![Java](https://img.shields.io/badge/Java-21-1f6feb)](https://adoptium.net/)
[![License](https://img.shields.io/github/license/Cikian/ciewer)](LICENSE)

**English** · [简体中文](README.cn.md)

</div>

> **⚠️ Refactor in progress**: `master` is being rewritten — endpoints, layout and config keys may change without notice.
> For a version you can actually deploy, use the release packages in [Releases](https://github.com/Cikian/ciewer/releases).

## What it does

- Takes a file URL (`http` / `https` / `ftp` / local path) and returns an embeddable preview page (`<iframe src="...">` works out of the box)
- Dispatches by file type: Office → LibreOffice → PDF/images, PDF → PDF.js, CAD → LibreDWG/Aspose, archives → in-page nested preview, 3D → WebGL viewer, etc.
- All heavy dependencies (LibreOffice, LibreDWG, portable Python, CJK fonts) stay on the server; integrators only build a URL

Stack: Spring Boot 3.5 · JDK 21 · Freemarker · JODConverter + LibreOffice · Redisson (optional, off by default).

## Supported formats

| Category | Formats |
| --- | --- |
| Office | `doc` `docx` `xls` `xlsx` `xlsm` `ppt` `pptx` `pptm` `csv` `tsv` `dot` `dotx` `dotm` `xlt` `xltm` `xlam` `xla` `pages` |
| WPS | `wps` `dps` `et` `ett` `wpt` |
| OpenDocument | `odt` `ods` `ots` `odp` `otp` `ott` `fodt` `fods` `sxw` |
| Fixed layout | `pdf` `ofd` `rtf` |
| Diagrams | `vsd` `vsdx` `bpmn` `drawio` `xmind` |
| CAD | `dwg` `dxf` `dwf` `dwfx` `dwt` `dng` `cf2` `plt` `igs` `iges` |
| 3D models | `obj` `3ds` `stl` `ply` `gltf` `glb` `off` `3dm` `fbx` `dae` `wrl` `3mf` `ifc` `brep` `step` `fcstd` `bim` |
| Archives | `zip` `rar` `7z` `jar` `tar` `gz` `tgz` (nested files are previewable in place) |
| Images | `jpg` `jpeg` `png` `gif` `bmp` `ico` `jfif` `webp` `heic` `heif` `tif` `tiff` `tga` `svg` `wmf` `emf` `psd` `eps` |
| Audio / video | `mp3` `wav` `mp4` `flv` `avi` `mov` `webm` `mkv` `mpeg` `ogg` `mpg` `wmv` `3gp` `ts` `rm` `rmvb` |
| Text / code | `txt` `log` `md` `json` `xml` `html` `properties` `java` `py` `js` `css` `sql` `sh` `bat` `c` `cpp` `php` … plus `xbrl` |
| Other | `eml` `msg` (mail) · `epub` (books) · `dcm` (medical imaging) |

## Quick start

### Release package (recommended)

Download from [Releases](https://github.com/Cikian/ciewer/releases) — **no Java and no LibreOffice needed on the target machine**.

| Platform | Start | Notes |
| --- | --- | --- |
| Windows x64 | double-click `bin\startup.bat` | bundled JRE, LibreOffice, CJK fonts, CAD dependencies |
| Linux x64 | `cd bin && ./check-env.sh && ./startup.sh` | requires glibc ≥ 2.31 (Ubuntu 20.04 / UOS / Debian 11+) |

Then open <http://127.0.0.1:8012/> for the demo page.

### From source

Requires **JDK 21** and Maven. Office preview also needs LibreOffice (`soffice` on `PATH`, or unpack a LibreOffice build into `server/LibreOfficePortable/App/libreoffice`).

```bash
./server/src/main/bin/dev.sh                       # dev mode with resource hot reload

mvn -q -pl server -DskipTests package              # or build and run the jar
java -Dfile.encoding=UTF-8 -jar server/target/Ciewer-*.jar
```

Default port is `8012`; runtime config lives in `server/src/main/config/application.properties`.

### Docker

```bash
mvn -q -pl server -DskipTests package
docker build -t ciewer:5.1.0 .                     # base image: see docker/ciewer-base/README.md
docker run -p 8012:8012 ciewer:5.1.0
```

## API

### `GET /onlinePreview`

| Param | Required | Meaning |
| --- | --- | --- |
| `url` | yes | file address, encoded as **Base64 + URLEncode** |
| `key` | no | access password (`kk.key`) |
| `encryption` | no | encryption marker (with `aes.key`) |
| `page` | no | page to open |
| `highlightall` | no | highlight all matches in text preview |

```java
String fileUrl = "http://example.com/demo.docx";
String encoded = URLEncoder.encode(fileUrl, StandardCharsets.UTF_8);
String base64  = Base64.getEncoder().encodeToString(encoded.getBytes(StandardCharsets.UTF_8));
String preview = "http://127.0.0.1:8012/onlinePreview?url="
               + URLEncoder.encode(base64, StandardCharsets.UTF_8);
```

Other endpoints: `GET /picturesPreview` (image set), `GET /getCorsFile` (trusted cross-origin fetch),
`POST /fileUpload|/createFolder|/deleteFile|/listFiles` (demo storage, disabled by default), `GET /actuator/health`.

## Configuration highlights

| Env var | Default | Meaning |
| --- | --- | --- |
| `KK_SERVER_PORT` | `8012` | HTTP port |
| `KK_OFFICE_PREVIEW_TYPE` | `pdf` | Office/PDF preview mode: `pdf` or `image` |
| `KK_OFFICE_PORTS` | `2001,2002` | LibreOffice process ports |
| `KK_OFFICE_KILL_EXISTING` | `true` | kill existing `soffice` on start (release packages set `false`) |
| `KK_TRUST_HOST` / `KK_NOT_TRUST_HOST` | `default` | allow/deny lists for preview sources |
| `KK_BASE_URL` | `default` | public base URL (reverse proxy / sub-path deployments) |
| `WATERMARK_*` | empty | watermark text, font, colour, alpha, spacing, angle |
| `cad.conversionmodule` | `1` | CAD backend: `1` = Aspose (watermark without licence), `3` = free path (LibreDWG + Python) |

## Packaging & releases

Release packages are built by a manually triggered workflow and published straight to GitHub Releases:

```
Actions → release → Run workflow
   version / platforms (both|windows|linux) / draft / libreoffice_version
```

The workflow provisions JDK, LibreOffice (official MSI unpack or portable build), LibreDWG, portable Python and CJK fonts
on the runner, so no large binaries live in git — the only committed binaries are the two OFL CJK fonts under `assets/fonts/` (~43 MB). Locally: `pwsh -File tools/build-release.ps1` (output in `dist/`, gitignored).

**There is exactly one kind of artifact**: the self-contained package in `dist/` (bundled JRE, LibreOffice, fonts, CAD
dependencies) — `Ciewer-<ver>-windows-x64.{7z|zip}` and `Ciewer-<ver>-linux-x64.tar.gz` plus their `.sha256`.
A public release must ship **both** Windows x64 and Linux x64; `platforms` defaults to `both`, while a single-platform run is a
throwaway test build. `mvn package` now produces only `server/target/Ciewer-<ver>.jar` (the old maven-assembly zip/tar.gz was removed).

## Layout

```
server/src/main/java/cn/keking/     application code (preview impls, converters, utils)
server/src/main/resources/web/      Freemarker preview templates
server/src/main/resources/static/   front-end renderers (pdf.js, drawio, ofd, 3D viewers …)
server/src/main/bin/                start/stop scripts shared with release packages
server/src/main/config/             runtime configuration
tools/                              release packaging + smoke-test scripts
tests/e2e/                          Playwright E2E and fixtures
doc/                                design notes, integration guide, packaging manuals
```

## Security

Preview sources are constrained by `trust.host` / `not.trust.host`; uploads, folder creation and deletion are disabled by default;
untrusted HTML/EPUB renders inside a sandboxed iframe with scripts disabled; only aggregate health status is exposed.
See [SECURITY.md](SECURITY.md) and [SECURITY_CONFIG.md](SECURITY_CONFIG.md).

## License & credits

[Apache License 2.0](LICENSE).

Ciewer started from [kkFileView](https://github.com/kekingcn/kkFileView) (open-sourced by 凯京集团) and has since been heavily reworked;
thanks to the original authors and community. Bundled front-end renderers (pdf.js, bpmn-js, drawio, ofdview, Online3DViewer, dcmjs,
xmind-embed-viewer, epub.js, sevenzipjbinding, …) keep their own licences.
