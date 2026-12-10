#!/bin/bash
#
#############################
# Ciewer 免安装发行版启动脚本（Linux x64）
#
# 用法：
#   ./startup.sh          后台启动（默认），pid 写入 bin/Ciewer.pid
#   ./startup.sh fg       前台启动，日志直接输出到终端（排障用）
#
# 设计说明：
#   * 使用包内 jre/ 运行，不依赖目标机 Java
#   * 使用包内 libreoffice/，不依赖目标机 LibreOffice，也不再联网安装 Office
#   * 缓存 / 临时文件 / Office 用户配置 / 日志全部落在包内；
#     包目录只读时自动回退到 ${XDG_DATA_HOME:-~/.local/share}/Ciewer
#   * 不写系统目录、不改 PATH、不注册服务
#
# 可在启动前通过环境变量覆盖，例如：
#   KK_SERVER_PORT=8012 KK_OFFICE_PORTS=2001,2002 ./startup.sh
#############################
set -u

BIN_DIR=$(cd "$(dirname "$0")" && pwd)
APP_HOME=$(cd "${BIN_DIR}/.." && pwd)
CIEWER_BIN_FOLDER="${BIN_DIR}"
export CIEWER_BIN_FOLDER

PID_FILE="${BIN_DIR}/Ciewer.pid"

echo "[Ciewer] package root : ${APP_HOME}"

# ---------- 1) 定位 jar ----------
JAR_FILE=$(ls "${BIN_DIR}"/Ciewer-*.jar 2>/dev/null | head -n 1)
if [ -z "${JAR_FILE}" ]; then
  echo "[ERROR] 在 ${BIN_DIR} 下找不到 Ciewer-*.jar"
  exit 1
fi

# ---------- 2) 定位 Java：优先包内 JRE ----------
JAVA_EXE="${APP_HOME}/jre/bin/java"
if [ ! -x "${JAVA_EXE}" ] && [ -n "${JAVA_HOME:-}" ] && [ -x "${JAVA_HOME}/bin/java" ]; then
  JAVA_EXE="${JAVA_HOME}/bin/java"
  echo "[WARN] 未找到包内 JRE，回退到 JAVA_HOME=${JAVA_HOME}"
fi
if [ ! -x "${JAVA_EXE}" ] && command -v java >/dev/null 2>&1; then
  JAVA_EXE=$(command -v java)
  echo "[WARN] 未找到包内 JRE，回退到 PATH 上的 java：${JAVA_EXE}"
fi
if [ ! -x "${JAVA_EXE}" ]; then
  echo "[ERROR] 找不到可用的 Java 运行时（包内 jre/ 缺失，且系统未安装 java）"
  exit 1
fi
echo "[Ciewer] java        : ${JAVA_EXE}"

# ---------- 3) 定位 LibreOffice：优先包内，找不到交给应用自动探测 ----------
if [ -x "${APP_HOME}/libreoffice/program/soffice" ]; then
  KK_OFFICE_HOME="${APP_HOME}/libreoffice"
  export KK_OFFICE_HOME
  echo "[Ciewer] office      : ${KK_OFFICE_HOME}"
elif [ -x "${APP_HOME}/LibreOfficePortable/App/libreoffice/program/soffice" ]; then
  KK_OFFICE_HOME="${APP_HOME}/LibreOfficePortable/App/libreoffice"
  export KK_OFFICE_HOME
  echo "[Ciewer] office      : ${KK_OFFICE_HOME}"
else
  echo "[WARN] 未找到包内 LibreOffice，将由应用自动探测系统已安装的 LibreOffice/OpenOffice"
fi

# ---------- 3b) CAD 免费方案的依赖：dwg2dxf + 便携 python ----------
# cad.conversionmodule=3 需要：DWG --dwg2dxf--> DXF --python--> PDF
# 这两个依赖随包提供，必须放在 file/ 之外（每日缓存清理会删掉整个 file/）
if [ -x "${APP_HOME}/tools/libredwg/dwg2dxf" ]; then
  KK_CAD_FREE_DWG2DXF="${APP_HOME}/tools/libredwg/dwg2dxf"
  export KK_CAD_FREE_DWG2DXF
  echo "[Ciewer] cad dwg2dxf : ${KK_CAD_FREE_DWG2DXF}"
else
  echo "[WARN] 未找到包内 dwg2dxf，CAD 预览需宿主机自备，或把 cad.conversionmodule 改为 1"
fi
if [ -x "${APP_HOME}/python/bin/python3" ]; then
  KK_CAD_FREE_PYTHON="${APP_HOME}/python/bin/python3"
  export KK_CAD_FREE_PYTHON
  echo "[Ciewer] cad python  : ${KK_CAD_FREE_PYTHON}"
else
  echo "[WARN] 未找到包内 python，CAD 预览需系统 python3 + ezdxf/pymupdf"
fi

# ---------- 4) 选择可写的数据根目录 ----------
probe_write() {
  [ -d "$1" ] || return 1
  ( : > "$1/.ciewer-write-test" ) >/dev/null 2>&1 || return 1
  rm -f "$1/.ciewer-write-test"
  return 0
}

DATA_ROOT="${APP_HOME}"
if ! probe_write "${APP_HOME}"; then
  DATA_ROOT="${XDG_DATA_HOME:-${HOME:-/tmp}/.local/share}/Ciewer"
  echo "[WARN] 包目录不可写，数据目录改用 ${DATA_ROOT}"
fi

mkdir -p "${DATA_ROOT}/data/tmp" "${DATA_ROOT}/data/home" "${DATA_ROOT}/file" "${DATA_ROOT}/log" 2>/dev/null
if ! probe_write "${DATA_ROOT}/file"; then
  echo "[ERROR] 数据目录不可写：${DATA_ROOT}/file"
  exit 1
fi

# ---------- 5) 导出发行版路径 ----------
export KK_FILE_DIR="${DATA_ROOT}/file"
export TMPDIR="${DATA_ROOT}/data/tmp"
# 无桌面环境下让 LibreOffice 走 headless 后端，避免尝试连接 X11
export SAL_USE_VCLPLUGIN="${SAL_USE_VCLPLUGIN:-svp}"
# XDG 目录默认收进包内，避免污染用户家目录（用户已设置则以用户设置为准）
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-${DATA_ROOT}/data/home/config}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-${DATA_ROOT}/data/home/cache}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-${DATA_ROOT}/data/home/share}"
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_CACHE_HOME}" "${XDG_DATA_HOME}" 2>/dev/null

if [ -z "${KK_SERVER_PORT:-}" ]; then
  KK_SERVER_PORT=8012
fi
export KK_SERVER_PORT

echo "[Ciewer] data root   : ${DATA_ROOT}"
echo "[Ciewer] url         : http://127.0.0.1:${KK_SERVER_PORT}/"

# ---------- 6) 已在运行则不重复启动 ----------
if [ -s "${PID_FILE}" ]; then
  RUNNING_PID=$(cat "${PID_FILE}" 2>/dev/null)
  if [ -n "${RUNNING_PID}" ] && kill -0 "${RUNNING_PID}" 2>/dev/null; then
    echo "[WARN] Ciewer 已在运行（PID ${RUNNING_PID}），无需重复启动"
    exit 0
  fi
  : > "${PID_FILE}"
fi

JAVA_OPTS="-Dfile.encoding=UTF-8 -Djava.awt.headless=true"
if [ -n "${CIEWER_JAVA_OPTS:-}" ]; then
  JAVA_OPTS="${CIEWER_JAVA_OPTS} ${JAVA_OPTS}"
fi

# ---------- 7) 启动 ----------
if [ "${1:-}" = "fg" ]; then
  echo "[Ciewer] 前台启动，日志同时写入 ${DATA_ROOT}/log/Ciewer.log"
  exec "${JAVA_EXE}" ${JAVA_OPTS} \
    "-Djava.io.tmpdir=${DATA_ROOT}/data/tmp" \
    "-Dlogging.file.name=${DATA_ROOT}/log/Ciewer.log" \
    "-Dspring.config.location=${APP_HOME}/config/application.properties" \
    -jar "${JAR_FILE}"
fi

echo "[Ciewer] 后台启动 ..."
nohup "${JAVA_EXE}" ${JAVA_OPTS} \
  "-Djava.io.tmpdir=${DATA_ROOT}/data/tmp" \
  "-Dlogging.file.name=${DATA_ROOT}/log/Ciewer.log" \
  "-Dspring.config.location=${APP_HOME}/config/application.properties" \
  -jar "${JAR_FILE}" >> "${DATA_ROOT}/log/Ciewer.console.log" 2>&1 &
PROCESS=$!
echo "${PROCESS}" > "${PID_FILE}"
sleep 2

if kill -0 "${PROCESS}" 2>/dev/null; then
  echo "[Ciewer] 启动完成，PID ${PROCESS}"
  echo "[Ciewer] 日志：${DATA_ROOT}/log/Ciewer.log"
  echo "[Ciewer] 停止：./shutdown.sh"
else
  echo "[ERROR] 进程已退出，请检查 ${DATA_ROOT}/log/Ciewer.console.log"
  : > "${PID_FILE}"
  exit 1
fi
