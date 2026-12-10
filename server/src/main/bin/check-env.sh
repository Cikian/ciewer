#!/bin/bash
#
#############################
# Ciewer 发行版 Linux 运行环境自检
#
# 在启动前执行，检查内置运行时与 LibreOffice 在这台机器上是否可用：
#   ./check-env.sh
#
# 检查项：
#   1. glibc 版本（发行版按 Ubuntu 20.04 / glibc 2.31 基线构建）
#   2. 内置 JRE 能否执行
#   3. 内置 LibreOffice 的动态库依赖是否齐全
#   4. 内置字体目录是否存在（缺失会导致 Office 转 PDF 跑版）
#   5. 数据目录是否可写
#   6. 默认端口是否被占用
#
# 退出码：0 全部通过（可能有警告）；1 存在必须修复的问题
#############################
set -u

BIN_DIR=$(cd "$(dirname "$0")" && pwd)
APP_HOME=$(cd "${BIN_DIR}/.." && pwd)

REQUIRED_GLIBC_MAJOR=2
REQUIRED_GLIBC_MINOR=31

FAILED=0
WARNED=0

fail() { echo "  [失败] $*"; FAILED=$((FAILED + 1)); }
warn() { echo "  [警告] $*"; WARNED=$((WARNED + 1)); }
ok()   { echo "  [通过] $*"; }

# 根据发行版给出安装命令提示
pkg_hint() {
  if command -v apt-get >/dev/null 2>&1; then
    echo "        修复：sudo apt-get install -y $*"
  elif command -v dnf >/dev/null 2>&1; then
    echo "        修复：sudo dnf install -y $*"
  elif command -v yum >/dev/null 2>&1; then
    echo "        修复：sudo yum install -y $*"
  elif command -v zypper >/dev/null 2>&1; then
    echo "        修复：sudo zypper install -y $*"
  else
    echo "        修复：请用系统包管理器安装 $*"
  fi
}

echo "== Ciewer 发行版环境自检 =="
echo "包目录：${APP_HOME}"
echo ""

# ---------- 1) glibc ----------
echo "[1/7] glibc 版本"
GLIBC_VER=$(ldd --version 2>/dev/null | head -n 1 | grep -oE '[0-9]+\.[0-9]+$')
if [ -z "${GLIBC_VER}" ]; then
  warn "无法检测 glibc 版本（ldd 不可用）"
else
  G_MAJOR=${GLIBC_VER%%.*}
  G_MINOR=${GLIBC_VER#*.}
  if [ "${G_MAJOR}" -gt "${REQUIRED_GLIBC_MAJOR}" ] || \
     { [ "${G_MAJOR}" -eq "${REQUIRED_GLIBC_MAJOR}" ] && [ "${G_MINOR}" -ge "${REQUIRED_GLIBC_MINOR}" ]; }; then
    ok "glibc ${GLIBC_VER}（要求 >= ${REQUIRED_GLIBC_MAJOR}.${REQUIRED_GLIBC_MINOR}）"
  else
    fail "glibc ${GLIBC_VER} 低于本包构建基线 ${REQUIRED_GLIBC_MAJOR}.${REQUIRED_GLIBC_MINOR}，"
    echo "        内置的 JRE / LibreOffice 可能无法加载。"
    echo "        建议改用面向老系统的构建包（CentOS 7 / glibc 2.17 基线）。"
  fi
fi
echo ""

# ---------- 2) 内置 JRE ----------
echo "[2/7] 内置 Java 运行时"
JAVA_EXE="${APP_HOME}/jre/bin/java"
if [ ! -x "${JAVA_EXE}" ]; then
  warn "未找到 ${JAVA_EXE}，将回退使用系统 java"
else
  JVER=$("${JAVA_EXE}" -version 2>&1 | head -n 1)
  if [ -n "${JVER}" ]; then
    ok "${JVER}"
  else
    fail "内置 JRE 无法执行，请检查是否解压完整或系统架构是否匹配（x86-64）"
  fi
fi
echo ""

# ---------- 3) LibreOffice 依赖库 ----------
echo "[3/7] 内置 LibreOffice 动态库依赖"
SOFFICE_BIN="${APP_HOME}/libreoffice/program/soffice.bin"
if [ ! -f "${SOFFICE_BIN}" ]; then
  SOFFICE_BIN="${APP_HOME}/LibreOfficePortable/App/libreoffice/program/soffice.bin"
fi
if [ ! -f "${SOFFICE_BIN}" ]; then
  warn "未找到内置 LibreOffice，将使用系统已安装版本（需自行保证版本一致）"
elif ! command -v ldd >/dev/null 2>&1; then
  warn "ldd 不可用，跳过动态库检查"
else
  MISSING=$(cd "$(dirname "${SOFFICE_BIN}")" && ldd "$(basename "${SOFFICE_BIN}")" 2>/dev/null \
            | grep 'not found' | awk '{print $1}' | sort -u)
  if [ -z "${MISSING}" ]; then
    ok "动态库依赖齐全"
  else
    fail "缺少以下动态库："
    echo "${MISSING}" | sed 's/^/        - /'
    pkg_hint "libxinerama1 libcairo2 libcups2 libsm6 libice6 libxrender1 libxext6 libglib2.0-0 libdbus-1-3 libnss3 libexpat1 fontconfig"
  fi
fi
echo ""

# ---------- 4) 字体 ----------
echo "[4/7] 内置字体"
FONT_FILES=$(find "${APP_HOME}/fonts" -maxdepth 1 -type f \( -name '*.ttf' -o -name '*.otf' -o -name '*.ttc' \) 2>/dev/null | wc -l)
if [ "${FONT_FILES}" -gt 0 ]; then
  ok "${FONT_FILES} 个内置字体文件"
else
  warn "未找到内置字体，Office 转 PDF 可能出现排版错乱、中文方块"
fi
if command -v fc-list >/dev/null 2>&1; then
  CJK=$(fc-list :lang=zh 2>/dev/null | wc -l)
  if [ "${CJK}" -gt 0 ]; then
    ok "系统 CJK 字体 ${CJK} 个"
  else
    warn "系统未安装中文字体"
    pkg_hint "fonts-wqy-zenhei fonts-noto-cjk"
  fi
fi
echo ""

# ---------- 5) 数据目录可写 ----------
echo "[5/7] 数据目录"
if ( : > "${APP_HOME}/.ciewer-write-test" ) >/dev/null 2>&1; then
  rm -f "${APP_HOME}/.ciewer-write-test"
  ok "包目录可写，数据将存放在包内"
else
  warn "包目录不可写，启动时数据将回退到 \${XDG_DATA_HOME:-~/.local/share}/Ciewer"
fi
echo ""

# ---------- 6) 端口 ----------
echo "[6/7] 端口占用"
PORT="${KK_SERVER_PORT:-8012}"
check_port() {
  local p="$1"
  if command -v ss >/dev/null 2>&1; then
    ss -ltn 2>/dev/null | grep -q ":$p "
  elif command -v netstat >/dev/null 2>&1; then
    netstat -ltn 2>/dev/null | grep -q ":$p "
  else
    return 1
  fi
}
for P in "${PORT}" 2001 2002; do
  if check_port "${P}"; then
    warn "端口 ${P} 已被占用（可用 KK_SERVER_PORT / KK_OFFICE_PORTS 覆盖）"
  else
    ok "端口 ${P} 空闲"
  fi
done
echo ""

# ---------- 7) CAD 免费方案依赖（dwg2dxf + 便携 python） ----------
echo "[7/7] CAD 预览依赖（conversionmodule=3 时才需要）"
CAD_MODULE=$(grep -E '^\s*cad\.conversionmodule\s*=' "${APP_HOME}/config/application.properties" 2>/dev/null | tail -1 | sed 's/.*=\s*//' | tr -d ' \r')
if [ "${CAD_MODULE}" != "3" ]; then
  ok "当前 cad.conversionmodule=${CAD_MODULE:-未配置}，不使用外部 CAD 工具"
else
  DWG2DXF="${APP_HOME}/tools/libredwg/dwg2dxf"
  if [ ! -x "${DWG2DXF}" ]; then
    fail "未找到内置 dwg2dxf：${DWG2DXF}"
    echo "        表现：预览 dwg 会报 Cannot run program \"dwg2dxf\""
    echo "        修复：用 --skip-cad 之外的默认参数重新打包，或把 dwg2dxf 放到该路径"
  else
    DWG_VER=$("${DWG2DXF}" --version 2>&1 | head -1)
    if [ -n "${DWG_VER}" ]; then
      ok "${DWG_VER}"
    else
      fail "内置 dwg2dxf 无法执行（很可能是 glibc 版本不满足）"
      MAXGLIBC=$(objdump -T "${DWG2DXF}" 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)
      echo "        该二进制需要 ${MAXGLIBC:-未知}，本机为 ${GLIBC_VER:-未知}"
      echo "        修复：在 glibc 更低的构建环境（如 docker ubuntu:20.04）重新编译后重新打包"
    fi
  fi

  PY="${APP_HOME}/python/bin/python3"
  if [ ! -x "${PY}" ]; then
    warn "未找到内置便携 Python，将回退到系统 python3"
    PY=$(command -v python3 || true)
  fi
  if [ -z "${PY}" ]; then
    fail "既没有内置便携 Python，系统也没有 python3；CAD 预览不可用"
  else
    if "${PY}" -c "import ezdxf, fitz, PIL" >/dev/null 2>&1; then
      ok "${PY}（ezdxf / pymupdf / pillow 就绪）"
    else
      fail "${PY} 缺少依赖 ezdxf / pymupdf"
      echo "        修复：确认包的 python/ 目录完整；或 pip install ezdxf pymupdf pillow"
    fi
  fi
fi
echo ""

echo "== 自检结束：失败 ${FAILED} 项，警告 ${WARNED} 项 =="
if [ "${FAILED}" -gt 0 ]; then
  exit 1
fi
exit 0
