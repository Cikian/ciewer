#!/bin/bash
# =============================================================================
#  Ciewer 免安装发行版打包脚本（Linux x64 目标）
#
#  用法（在仓库根目录执行）：
#    ./tools/build-release.sh                     # 完整构建
#    ./tools/build-release.sh --skip-build        # 复用已有 jar
#    LO_VERSION=24.8.7 ./tools/build-release.sh   # 指定 LibreOffice 版本
#
#  产出：
#    dist/Ciewer-<version>-linux-x64.tar.gz
#    dist/Ciewer-<version>-linux-x64.tar.gz.sha256
#
#  包内容：内置 jlink JRE 21 + 内置 LibreOffice + 应用 jar + 绿色启动脚本。
#  目标机不需要安装 Java，也不需要安装 LibreOffice。
#
#  说明：本脚本产出的 bundle 全部由预编译二进制组成（Adoptium JRE、官方
#  LibreOffice deb、Java 代码），因此对构建机的 glibc 版本无要求；但**验收
#  必须在最老的目标系统上做**（Ubuntu 20.04 / glibc 2.31 基线）。
# =============================================================================
set -euo pipefail

VERSION="${VERSION:-5.1.0}"
PKG_NAME="Ciewer-${VERSION}-linux-x64"
SKIP_BUILD=0
FETCH_FONTS=0
FONTS_ONLY=0
KEEP_STAGING=0
SKIP_CAD=0
# 内置 CAD 免费方案依赖
LIBREDWG_VERSION="${LIBREDWG_VERSION:-0.14}"
PY_STANDALONE_URL="${PY_STANDALONE_URL:-https://github.com/astral-sh/python-build-standalone/releases/download/20261021/cpython-3.12.15%2B20261021-x86_64-unknown-linux-gnu-install_only.tar.gz}"
# dwg2dxf 需要与目标机 glibc 兼容；必须在不高于该基线的环境里编译（默认 2.31 = Ubuntu 20.04）
LIBREDWG_BUILD_IMAGE="${LIBREDWG_BUILD_IMAGE:-ubuntu:20.04}"

for arg in "$@"; do
  case "$arg" in
    --skip-build)  SKIP_BUILD=1 ;;
    --fetch-fonts) FETCH_FONTS=1 ;;
    --fonts-only)  FONTS_ONLY=1 ;;
    --keep-staging) KEEP_STAGING=1 ;;
    --skip-cad)    SKIP_CAD=1 ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "未知参数：$arg"; exit 1 ;;
  esac
done

ROOT=$(cd "$(dirname "$0")/.." && pwd)
DIST_DIR="${ROOT}/dist"
STAGE_ROOT="${DIST_DIR}/staging"
STAGE="${STAGE_ROOT}/${PKG_NAME}"
DEPS_DIR="${ROOT}/tools/deps"
FONTS_DIR="${FONTS_DIR:-${ROOT}/assets/fonts}"
# 默认与 Windows 侧内置的 LibreOffice 保持同一版本，保证两平台渲染一致。
# Windows 侧当前内置 7.5.3.2（server/LibreOfficePortable），如需升级请两端一起升：
#   LO_VERSION=25.8.7 ./tools/build-release.sh
LO_VERSION="${LO_VERSION:-7.5.3.2}"

step() { echo; echo "== $1"; }
ok()   { echo "   $1"; }
warn() { echo "   $1"; }

# 仓库自带字体（assets/fonts，OFL 授权可商用再分发），克隆即有；--fetch-fonts 只在目录为空时补网。
sync_fonts() {
  mkdir -p "${FONTS_DIR}"
  [ "${FETCH_FONTS}" -eq 1 ] || return 0
  fetch_font() {
    local name="$1" url="$2"
    local dest="${FONTS_DIR}/${name}"
    if [ -s "${dest}" ] && [ "$(stat -c%s "${dest}" 2>/dev/null || echo 0)" -gt 1024 ]; then return 0; fi
    warn "下载字体 ${name} ..."
    if ! curl -fsSL --connect-timeout 20 -o "${dest}.part" "${url}"; then
      rm -f "${dest}.part"
      warn "字体下载失败：${name}（可手工把 ttf/otf 放进 ${FONTS_DIR}）"
      return 0
    fi
    mv "${dest}.part" "${dest}"
  }
  fetch_font 'NotoSansSC-VF.ttf'  'https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssc/NotoSansSC%5Bwght%5D.ttf'
  fetch_font 'NotoSerifSC-VF.ttf' 'https://raw.githubusercontent.com/google/fonts/main/ofl/notoserifsc/NotoSerifSC%5Bwght%5D.ttf'
  fetch_font 'LICENSE-OFL.txt'    'https://raw.githubusercontent.com/google/fonts/main/ofl/notosanssc/OFL.txt'
}

# --fonts-only：只同步字体，不做编译/打包（预热依赖、或单独修字体时用）
if [ "${FONTS_ONLY}" -eq 1 ]; then
  step "仅同步字体（--fonts-only）"
  sync_fonts
  n=$(find "${FONTS_DIR}" -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) | wc -l)
  ok "字体目录：${FONTS_DIR}（${n} 个字体文件）"
  if [ "${n}" -eq 0 ]; then warn "目录里没有字体；可用 --fetch-fonts 下载，或手工放入"; exit 1; fi
  exit 0
fi

mkdir -p "${DEPS_DIR}"

# ---------------------------------------------------------------------------
# 1. 准备 JDK 21（jlink 需要带 jmods 的完整 JDK）
# ---------------------------------------------------------------------------
step "准备 JDK 21（用于 jlink）"
JDK_HOME=""
for d in "${DEPS_DIR}"/jdk-21*; do
  if [ -x "${d}/bin/jlink" ]; then JDK_HOME="${d}"; break; fi
done
if [ -z "${JDK_HOME}" ] && [ -n "${JAVA_HOME:-}" ] && [ -x "${JAVA_HOME}/bin/jlink" ]; then
  JV=$("${JAVA_HOME}/bin/java" -version 2>&1 | head -n 1)
  case "${JV}" in
    *\"21.*|*\"22.*|*\"23.*|*\"24.*|*\"25.*) JDK_HOME="${JAVA_HOME}" ;;
  esac
fi
if [ -z "${JDK_HOME}" ]; then
  JDK_TGZ="${DEPS_DIR}/temurin21-jdk-linux-x64.tar.gz"
  if [ ! -f "${JDK_TGZ}" ]; then
    warn "下载 Temurin JDK 21（约 190MB）..."
    curl -fsSL -o "${JDK_TGZ}" \
      'https://api.adoptium.net/v3/binary/latest/21/ga/linux/x64/jdk/hotspot/normal/eclipse?project=jdk'
  fi
  warn "解压 JDK ..."
  tar -xzf "${JDK_TGZ}" -C "${DEPS_DIR}"
  JDK_HOME=$(find "${DEPS_DIR}" -maxdepth 2 -type d -name 'jdk-21*' | head -n 1)
fi
if [ -z "${JDK_HOME}" ] || [ ! -x "${JDK_HOME}/bin/jlink" ]; then
  echo "[ERROR] 没有可用的 JDK 21（jlink 缺失）"; exit 1
fi
ok "JDK: ${JDK_HOME}"

# ---------------------------------------------------------------------------
# 2. 构建 jar
# ---------------------------------------------------------------------------
step "构建应用 jar"
JAR=$(ls "${ROOT}/server/target/Ciewer-${VERSION}.jar" 2>/dev/null | head -n 1 || true)
if [ "${SKIP_BUILD}" -eq 0 ] || [ -z "${JAR}" ]; then
  export JAVA_HOME="${JDK_HOME}"
  export PATH="${JDK_HOME}/bin:${PATH}"
  # Maven 设置 / 本地仓库：优先用本机已有配置，仓库自带的 settings-aliyun.xml 只是兜底
  # （否则会把开发机自己的 <localRepository> 和私服镜像顶掉，依赖被重新下载到 ~/.m2）。
  MVN_ARGS=()
  if [ -n "${MAVEN_SETTINGS:-}" ]; then
    MVN_ARGS+=("-s" "${MAVEN_SETTINGS}")
  elif [ -f "${HOME}/.m2/settings.xml" ]; then
    echo "   Maven settings: 本机默认（~/.m2/settings.xml）"
  elif [ -f "${ROOT}/settings-aliyun.xml" ]; then
    MVN_ARGS+=("-s" "${ROOT}/settings-aliyun.xml")
  fi
  if [ -n "${MAVEN_REPO_LOCAL:-}" ]; then
    MVN_ARGS+=("-Dmaven.repo.local=${MAVEN_REPO_LOCAL}")
    echo "   Maven 本地仓库: ${MAVEN_REPO_LOCAL}"
  fi
  ( cd "${ROOT}" && mvn "${MVN_ARGS[@]}" -B -DskipTests -pl server package )
  JAR="${ROOT}/server/target/Ciewer-${VERSION}.jar"
fi
[ -f "${JAR}" ] || { echo "[ERROR] 没有找到 jar：${JAR}"; exit 1; }
ok "jar: $(basename "${JAR}") ($(du -m "${JAR}" | cut -f1) MB)"

# ---------------------------------------------------------------------------
# 3. 组装目录骨架
# ---------------------------------------------------------------------------
step "组装包目录"
rm -rf "${STAGE}"
# 注意：jre/ 由 jlink 创建（要求输出目录不存在），libreoffice/ 由后面复制创建
mkdir -p "${STAGE}"/{bin,config,log,file,data/tmp,data/home,fonts}

cp "${JAR}" "${STAGE}/bin/"

for s in startup.sh shutdown.sh check-env.sh; do
  src="${ROOT}/server/src/main/bin/${s}"
  [ -f "${src}" ] || { echo "[ERROR] 缺少脚本：${src}"; exit 1; }
  sed 's/\r$//' "${src}" > "${STAGE}/bin/${s}"
  chmod 755 "${STAGE}/bin/${s}"
done
# 带上排障用的日志查看脚本（如果存在）
[ -f "${ROOT}/server/src/main/bin/showlog.sh" ] && sed 's/\r$//' "${ROOT}/server/src/main/bin/showlog.sh" > "${STAGE}/bin/showlog.sh" && chmod 755 "${STAGE}/bin/showlog.sh"
ok "脚本: startup.sh, shutdown.sh, check-env.sh, showlog.sh"

cp "${ROOT}/server/src/main/config/application.properties" "${STAGE}/config/"
[ -f "${ROOT}/server/src/main/config/freemarker_implicit.ftl" ] && \
  cp "${ROOT}/server/src/main/config/freemarker_implicit.ftl" "${STAGE}/config/"
sed -i 's#^office\.plugin\.kill\.existing\.process[[:space:]]*=.*$#office.plugin.kill.existing.process = ${KK_OFFICE_KILL_EXISTING:false}#' \
  "${STAGE}/config/application.properties"
ok "配置: kill.existing.process 默认 false"
if [ "${SKIP_CAD}" -eq 0 ]; then
  # 包内已内置 LibreDWG + 便携 Python，默认走免费 CAD 方案（无水印、无需授权）
  sed -i 's#^cad\.conversionmodule[[:space:]]*=.*$#cad.conversionmodule = 3#' \
    "${STAGE}/config/application.properties"
  ok "配置: cad.conversionmodule = 3（使用包内 LibreDWG + 便携 Python）"
fi

# ---------------------------------------------------------------------------
# 4. jlink 生成精简 JRE
# ---------------------------------------------------------------------------
step "jlink 生成内置 JRE"
MODULES="java.base,java.compiler,java.desktop,java.instrument,java.logging,java.management,\
java.naming,java.net.http,java.prefs,java.rmi,java.scripting,java.security.jgss,java.security.sasl,\
java.sql,java.transaction.xa,java.xml,java.xml.crypto,\
jdk.charsets,jdk.crypto.ec,jdk.localedata,jdk.management,jdk.naming.dns,jdk.unsupported,jdk.zipfs"
"${JDK_HOME}/bin/jlink" --add-modules "${MODULES}" \
  --strip-debug --no-header-files --no-man-pages --compress=zip-6 \
  --output "${STAGE}/jre"
ok "jre: $(du -sm "${STAGE}/jre" | cut -f1) MB"

# ---------------------------------------------------------------------------
# 5. 内置 LibreOffice（官方 deb 包解包成目录树）
# ---------------------------------------------------------------------------
step "内置 LibreOffice ${LO_VERSION}"

LO_URLS=(
  "https://downloadarchive.documentfoundation.org/libreoffice/old/${LO_VERSION}/deb/x86_64/LibreOffice_${LO_VERSION}_Linux_x86-64_deb.tar.gz"
  "https://mirrors.tuna.tsinghua.edu.cn/libreoffice/libreoffice/stable/${LO_VERSION}/deb/x86_64/LibreOffice_${LO_VERSION}_Linux_x86-64_deb.tar.gz"
  "https://download.documentfoundation.org/libreoffice/stable/${LO_VERSION}/deb/x86_64/LibreOffice_${LO_VERSION}_Linux_x86-64_deb.tar.gz"
)

LO_TGZ="${DEPS_DIR}/LibreOffice_${LO_VERSION}_Linux_x86-64_deb.tar.gz"
if [ ! -s "${LO_TGZ}" ]; then
  for u in "${LO_URLS[@]}"; do
    warn "下载 ${u}"
    if curl -fsSL --connect-timeout 20 -o "${LO_TGZ}.part" "$u"; then
      mv "${LO_TGZ}.part" "${LO_TGZ}"
      break
    fi
    rm -f "${LO_TGZ}.part"
  done
fi
if [ ! -s "${LO_TGZ}" ]; then
  echo "[ERROR] LibreOffice 下载失败。可手工下载后放到 ${LO_TGZ} 再重跑。"
  echo "        下载页：https://www.libreoffice.org/download/download-libreoffice/"
  exit 1
fi

WORK="${DEPS_DIR}/lo-work"
rm -rf "${WORK}"; mkdir -p "${WORK}/debs" "${WORK}/prefix"
tar -xzf "${LO_TGZ}" -C "${WORK}/debs"
if command -v dpkg-deb >/dev/null 2>&1; then
  for deb in "${WORK}"/debs/*/DEBS/*.deb; do
    [ -f "${deb}" ] || continue
    dpkg-deb -x "${deb}" "${WORK}/prefix"
  done
else
  warn "dpkg-deb 不可用，改用 ar + tar 解包"
  for deb in "${WORK}"/debs/*/DEBS/*.deb; do
    [ -f "${deb}" ] || continue
    d="${WORK}/one"; rm -rf "${d}"; mkdir -p "${d}"
    ( cd "${d}" && ar x "${deb}" )
    data=$(ls "${d}"/data.tar.* 2>/dev/null | head -n 1)
    [ -n "${data}" ] || continue
    tar -xf "${data}" -C "${WORK}/prefix"
  done
fi

LO_ROOT=$(find "${WORK}/prefix" -maxdepth 6 -type f -path '*/program/soffice.bin' | head -n 1)
[ -n "${LO_ROOT}" ] || { echo "[ERROR] 解包后没有找到 program/soffice.bin"; exit 1; }
LO_ROOT=$(dirname "$(dirname "${LO_ROOT}")")
# 只保留运行必需的部分，丢掉 Base/Impress 之外的文档与帮助（体积优化）
rm -rf "${LO_ROOT}/help" "${LO_ROOT}/readmes" 2>/dev/null || true
mkdir -p "${STAGE}/libreoffice"
cp -a "${LO_ROOT}/." "${STAGE}/libreoffice/"
ok "libreoffice: program/soffice.bin 就位（$(du -sm "${STAGE}/libreoffice" | cut -f1) MB）"

# ---------------------------------------------------------------------------
# 6. 内置字体（放进 LibreOffice 自带字体目录，两个平台都生效）
# ---------------------------------------------------------------------------
step "内置字体"
sync_fonts

FONT_COUNT=$(find "${FONTS_DIR}" -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) | wc -l)
if [ "${FONT_COUNT}" -eq 0 ]; then
  warn "没有内置字体（${FONTS_DIR} 为空）。Office 转 PDF 可能跑版。"
  warn "  可用 --fetch-fonts 下载，或手工放入字体文件后重跑本脚本。"
else
  mkdir -p "${STAGE}/libreoffice/share/fonts/truetype/ciewer"
  find "${FONTS_DIR}" -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) \
    -exec cp {} "${STAGE}/libreoffice/share/fonts/truetype/ciewer/" \;
  find "${FONTS_DIR}" -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) \
    -exec cp {} "${STAGE}/fonts/" \;
  find "${FONTS_DIR}" -maxdepth 1 -type f \( -name '*.txt' -o -name '*.md' \) \
    -exec cp {} "${STAGE}/fonts/" \; 2>/dev/null || true
  ok "字体: ${FONT_COUNT} 个，已装入 libreoffice/share/fonts/truetype/ciewer"
fi

# ---------------------------------------------------------------------------
# 7. 内置 CAD 免费方案依赖（LibreDWG dwg2dxf + 便携 Python + ezdxf/pymupdf）
#
#    cad.conversionmodule=3 需要两步外部命令：
#      DWG --dwg2dxf--> DXF --python(dxf2pdf.py)--> PDF
#    两个依赖都要随包提供，否则预览 dwg 会报
#    'Cannot run program "dwg2dxf": No such file or directory'。
#
#    注意：不能放进 <包根>/file/ —— 每日缓存清理会 deleteDirectory(file.dir)。
#    统一放 <包根>/tools/libredwg 与 <包根>/python，由 startup.sh 注入环境变量。
#
#    dwg2dxf 是 C 程序，必须在不高于目标 glibc 基线的环境里编译：
#      优先用 docker（默认 ${LIBREDWG_BUILD_IMAGE}）编译；没有 docker 时本机构译，
#      并打印该二进制实际需要的最高 GLIBC 版本，供验收把关。
# ---------------------------------------------------------------------------
if [ "${SKIP_CAD}" -eq 0 ]; then
  step "内置 CAD 免费方案依赖（LibreDWG + 便携 Python）"

  # ---- 7.1 libreoffice 之外的 C 工具：dwg2dxf ----
  LRDWG_SRC="${DEPS_DIR}/libredwg-${LIBREDWG_VERSION}.tar.xz"
  if [ ! -s "${LRDWG_SRC}" ]; then
    warn "下载 LibreDWG ${LIBREDWG_VERSION} 源码（约 11MB）..."
    # GNU 官方镜像优先（国内可直连、比 GitHub Release 稳定），最后回退 GitHub
    for u in \
      "https://mirrors.tuna.tsinghua.edu.cn/gnu/libredwg/libredwg-${LIBREDWG_VERSION}.tar.xz" \
      "https://mirrors.aliyun.com/gnu/libredwg/libredwg-${LIBREDWG_VERSION}.tar.xz" \
      "https://ftp.gnu.org/gnu/libredwg/libredwg-${LIBREDWG_VERSION}.tar.xz" \
      "https://github.com/LibreDWG/libredwg/releases/download/${LIBREDWG_VERSION}/libredwg-${LIBREDWG_VERSION}.tar.xz"; do
      if curl -fsSL --connect-timeout 20 --retry 2 -o "${LRDWG_SRC}.part" "$u"; then
        mv "${LRDWG_SRC}.part" "${LRDWG_SRC}"
        break
      fi
      rm -f "${LRDWG_SRC}.part"
    done
  fi
  [ -s "${LRDWG_SRC}" ] || warn "LibreDWG 源码下载失败（可手工放到 ${LRDWG_SRC} 后重跑）"

  LRDWG_OUT="${DEPS_DIR}/libredwg-bin"
  if [ ! -x "${LRDWG_OUT}/dwg2dxf" ]; then
    rm -rf "${LRDWG_OUT}"; mkdir -p "${LRDWG_OUT}"

    # 本机编译兜底：docker 不可用、或 docker 内编译失败（例如老镜像的 apt 源已归档）时走这里。
    lrdwg_local_build() {
      warn "本机编译 dwg2dxf；如果本机 glibc 高于目标基线，"
      warn "生成的二进制在老系统上可能跑不起来（构建完成后会打印实际 GLIBC 需求）。"
      if ! command -v gcc >/dev/null 2>&1; then
        (sudo -n apt-get install -y -qq build-essential pkg-config >/dev/null 2>&1 \
          || apt-get install -y -qq build-essential pkg-config >/dev/null 2>&1) || true
      fi
      rm -rf "${DEPS_DIR}/lw-build" && mkdir -p "${DEPS_DIR}/lw-build"
      ( cd "${DEPS_DIR}/lw-build" && tar xf "${LRDWG_SRC}" && cd "libredwg-${LIBREDWG_VERSION}" \
        && ./configure --disable-bindings --disable-python --disable-werror --without-perl --disable-shared >/dev/null \
        && make -C src -j"$(nproc)" >/dev/null 2>&1 \
        && make -C programs -j"$(nproc)" >/dev/null 2>&1 && strip programs/dwg2dxf \
        && cp programs/dwg2dxf "${LRDWG_OUT}/dwg2dxf" )
    }

    LRDWG_BUILT=0
    if command -v docker >/dev/null 2>&1; then
      ok "用 docker 镜像 ${LIBREDWG_BUILD_IMAGE} 编译 dwg2dxf（保证 glibc 基线）"
      # 注意：20.04 等已 EOL 的基础镜像里 apt 源会 404，这里自动切到 old-releases 重试一次。
      if docker run --rm -v "${DEPS_DIR}:/w" -w /w "${LIBREDWG_BUILD_IMAGE}" bash -lc "
        set -e
        export DEBIAN_FRONTEND=noninteractive
        if ! apt-get update -qq >/dev/null 2>&1; then
          sed -i -e 's/archive.ubuntu.com/old-releases.ubuntu.com/g' \
                 -e 's/security.ubuntu.com/old-releases.ubuntu.com/g' /etc/apt/sources.list
          apt-get update -qq >/dev/null
        fi
        apt-get install -y -qq build-essential pkg-config >/dev/null 2>&1
        rm -rf /w/lw-build && mkdir /w/lw-build && cd /w/lw-build
        tar xf '/w/libredwg-${LIBREDWG_VERSION}.tar.xz'
        cd libredwg-${LIBREDWG_VERSION}
        ./configure --disable-bindings --disable-python --disable-werror --without-perl --disable-shared >/dev/null
        make -C src -j\$(nproc) >/dev/null 2>&1
        make -C programs -j\$(nproc) >/dev/null 2>&1
        strip programs/dwg2dxf
        cp programs/dwg2dxf /w/libredwg-bin/dwg2dxf
      "; then
        LRDWG_BUILT=1
      else
        warn "docker 内编译失败，回退本机编译"
      fi
    else
      warn "未检测到 docker"
    fi
    if [ "${LRDWG_BUILT}" -eq 0 ] && [ ! -x "${LRDWG_OUT}/dwg2dxf" ]; then
      lrdwg_local_build || warn "dwg2dxf 编译失败（可手工放到 ${LRDWG_OUT}/dwg2dxf 后重跑）"
    fi
  fi
  if [ ! -x "${LRDWG_OUT}/dwg2dxf" ]; then
    warn "dwg2dxf 构建失败，跳过内置；CAD 预览将需要宿主机自备 dwg2dxf"
  else
    mkdir -p "${STAGE}/tools/libredwg"
    cp "${LRDWG_OUT}/dwg2dxf" "${STAGE}/tools/libredwg/"
    chmod 755 "${STAGE}/tools/libredwg/dwg2dxf"
    MAXGLIBC=$(objdump -T "${STAGE}/tools/libredwg/dwg2dxf" 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1 || true)
    ok "dwg2dxf: $("${STAGE}/tools/libredwg/dwg2dxf" --version 2>&1 | head -1) （最高需要 ${MAXGLIBC:-未知}，$(du -h "${STAGE}/tools/libredwg/dwg2dxf" | cut -f1)）"
    # 基线把关：目标机 glibc 下限是 2.31（Ubuntu 20.04 / UOS / Debian 11）
    if [ -n "${MAXGLIBC}" ] && [ "$(printf '%s\n%s\n' "GLIBC_2.31" "${MAXGLIBC}" | sort -V | tail -1)" != "GLIBC_2.31" ]; then
      warn "⚠ 该 dwg2dxf 需要 ${MAXGLIBC}，高于目标基线 GLIBC_2.31。"
      warn "  在 glibc 2.31 的系统上 CAD 预览会失败（check-env.sh 会报出来）。"
      warn "  正式发布请在装有 docker 的机器上重跑本脚本（会自动用 ${LIBREDWG_BUILD_IMAGE} 编译），"
      warn "  或直接把这个二进制丢掉、由目标机自备 dwg2dxf。"
    fi
    cat > "${STAGE}/tools/libredwg/README-LICENSE.txt" <<EOF
LibreDWG ${LIBREDWG_VERSION} (GNU LibreDWG, GPLv3) - https://github.com/LibreDWG/libredwg
本目录仅包含 Ciewer CAD 免费预览所需的命令行工具 dwg2dxf 及其运行库。
许可证：GPL-3.0，源码见 https://github.com/LibreDWG/libredwg/releases/tag/${LIBREDWG_VERSION}
EOF
  fi

  # ---- 7.2 便携 Python（python-build-standalone，自带 pip，可重定位）----
  PY_DEPS="${DEPS_DIR}/python-linux"
  if [ ! -x "${PY_DEPS}/bin/python3" ]; then
    PY_TGZ="${DEPS_DIR}/python-standalone.tar.gz"
    if [ ! -s "${PY_TGZ}" ]; then
      warn "下载便携 CPython（约 65MB）..."
      # GitHub Release 在部分网络下很慢/会被重置，加两个常见代理做兜底
      for u in "${PY_STANDALONE_URL}" \
               "https://gh-proxy.com/${PY_STANDALONE_URL}" \
               "https://ghproxy.net/${PY_STANDALONE_URL}"; do
        if curl -fsSL --connect-timeout 20 --retry 1 -o "${PY_TGZ}.part" "$u"; then
          mv "${PY_TGZ}.part" "${PY_TGZ}"
          break
        fi
        rm -f "${PY_TGZ}.part"
      done
    fi
    if [ -s "${PY_TGZ}" ]; then
      rm -rf "${PY_DEPS}" "${DEPS_DIR}/py-extract"; mkdir -p "${DEPS_DIR}/py-extract"
      tar xzf "${PY_TGZ}" -C "${DEPS_DIR}/py-extract" && mv "${DEPS_DIR}/py-extract/python" "${PY_DEPS}"
      rm -rf "${DEPS_DIR}/py-extract"
    else
      warn "便携 Python 下载失败，跳过内置；CAD 预览将依赖系统 python3 + ezdxf/pymupdf"
    fi
  fi
  if [ -x "${PY_DEPS}/bin/python3" ] && [ ! -f "${PY_DEPS}/.ciewer-cad-ready" ]; then
    warn "安装 CAD python 依赖（ezdxf / pymupdf）..."
    # pymupdf 固定 1.24.x：2.x 会拖进 onnxruntime/pymupdf-layout，体积翻倍
    # pillow 必须装：ezdxf 的 pymupdf 渲染后端内部会 import PIL
    "${PY_DEPS}/bin/python3" -m pip install --no-warn-script-location --disable-pip-version-check -q \
      ezdxf 'pymupdf==1.24.14' pillow || warn "pip 安装失败，CAD 预览可能不可用"
    rm -rf "${PY_DEPS}"/lib/python3.*/site-packages/pip* 2>/dev/null || true
    # ---- 瘦身：删掉开发头文件/文档/Tk/测试包（约省 30MB）----
    # 注意：不要用 strip 处理 libpython3.12.so / bin/python3.12！
    # python-build-standalone 的这两个文件 strip 后会丢符号版本信息，
    # 表现为 "no version information available" + "undefined symbol"，直接跑不起来。
    rm -rf "${PY_DEPS}/include" "${PY_DEPS}/share" 2>/dev/null || true
    rm -rf "${PY_DEPS}"/lib/python3.*/{test,idlelib,turtledemo,tkinter,ensurepip,lib2to3} 2>/dev/null || true
    rm -rf "${PY_DEPS}"/lib/{tcl,tk}* "${PY_DEPS}"/bin/{idle3*,2to3*,pydoc3*} 2>/dev/null || true
    find "${PY_DEPS}" -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
    touch "${PY_DEPS}/.ciewer-cad-ready"
  fi
  if [ -x "${PY_DEPS}/bin/python3" ]; then
    mkdir -p "${STAGE}/python"
    cp -a "${PY_DEPS}/." "${STAGE}/python/"
    if "${STAGE}/python/bin/python3" -c "import ezdxf, fitz" >/dev/null 2>&1; then
      ok "便携 Python: ezdxf + pymupdf 就绪（$(du -sm "${STAGE}/python" | cut -f1) MB）"
    else
      warn "便携 Python 依赖自检失败（import ezdxf/fitz）；CAD 预览可能不可用"
    fi
  else
    warn "便携 Python 准备失败，跳过内置；CAD 预览将依赖系统 python3 + ezdxf/pymupdf"
  fi
else
  step "内置 CAD 免费方案依赖 —— 已跳过（--skip-cad）"
  warn "CAD 预览将依赖宿主机自备 dwg2dxf + python，或把 cad.conversionmodule 改为 1（aspose-cad，未授权有水印）"
fi

# ---------------------------------------------------------------------------
# 8. 说明文件
# ---------------------------------------------------------------------------
cat > "${STAGE}/README.txt" <<EOF
Ciewer ${VERSION} 免安装发行版（Linux x64）
=================================================

一、启动
  cd bin
  ./check-env.sh          # 首次使用建议先自检（glibc / 动态库 / 字体 / 端口）
  ./startup.sh            # 后台启动，日志 log/Ciewer.log
  ./startup.sh fg         # 前台启动，排障用
  浏览器访问 http://127.0.0.1:8012/

二、停止
  cd bin && ./shutdown.sh

三、本包特性
  * 内置 Java 运行时（jre/）与 LibreOffice（libreoffice/），目标机无需安装依赖
  * 内置 CAD 免费方案的 dwg2dxf 与便携 Python（见第五节），dwg/dxf 预览开箱即用
  * 所有运行数据都在包内：file/（预览缓存）、log/（日志）、data/（Office 用户配置与临时文件）
  * 不写系统目录、不改 PATH、不注册 systemd 服务

四、环境要求
  * x86-64，glibc >= 2.31（Ubuntu 20.04 / 统信 UOS / Debian 11 及以上）
  * LibreOffice 仍需少量系统库（libX11、libcups、libcairo、fontconfig 等），
    最小化安装的系统请先执行 bin/check-env.sh 并按提示安装
  * 建议以普通用户运行，不要用 root

五、CAD 预览（dwg/dxf）
  本包已内置 CAD 免费方案的两个外部依赖，startup.sh 会自动注入对应环境变量：
    * tools/libredwg/dwg2dxf   （GNU LibreDWG，DWG -> DXF，GPLv3）
    * python/bin/python3       （便携 CPython + ezdxf/pymupdf）
  对应配置项：KK_CAD_FREE_DWG2DXF / KK_CAD_FREE_PYTHON。
  提示：tools/ 与 python/ 千万不要挪到 file/ 下面 —— 每日缓存清理会删掉整个 file/。

六、常见配置（改 config/application.properties，或用环境变量）
  KK_SERVER_PORT       服务端口，默认 8012
  KK_OFFICE_PORTS      LibreOffice 进程端口，默认 2001,2002
  KK_OFFICE_PREVIEW_TYPE   Office 预览模式：pdf（默认）或 image
  KK_CAD_PREVIEW_TYPE  CAD 输出格式 svg/pdf/tif（conversionmodule=3 时固定 pdf）

七、排障
  * 启动即退出：看 log/Ciewer.console.log
  * Office 文档预览空白/转圈：看 log/Ciewer.log 中 LibreOffice 启动报错
  * CAD 预览失败：确认 tools/libredwg/dwg2dxf 与 python/bin/python3 存在，
    并看 log/Ciewer.log 中 "CAD免费方案转换执行失败" 的具体输出
  * 包目录不可写（只读挂载）：启动脚本会自动改用 \${XDG_DATA_HOME:-~/.local/share}/Ciewer

八、版本
  Ciewer ${VERSION} / 构建时间 $(date '+%Y-%m-%d %H:%M:%S')
EOF
ok "README.txt"

# ---------------------------------------------------------------------------
# 8. 打包
# ---------------------------------------------------------------------------
step "打包"
mkdir -p "${DIST_DIR}"
OUT="${DIST_DIR}/${PKG_NAME}.tar.gz"
rm -f "${OUT}"
( cd "${STAGE_ROOT}" && tar -czf "${OUT}" "${PKG_NAME}" )
ok "输出: ${OUT} ($(du -m "${OUT}" | cut -f1) MB)"

( cd "${DIST_DIR}" && sha256sum "$(basename "${OUT}")" > "$(basename "${OUT}").sha256" )

if [ "${KEEP_STAGING}" -eq 0 ]; then rm -rf "${STAGE}"; fi

echo
echo "发行版构建完成：${OUT}"
cat "${OUT}.sha256"
