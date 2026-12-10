#!/bin/bash
#
#
#############################
# Author:  sanxi
# Version: 1.0
# Date:    2021/09/17
# Description: v1.0：修改Ciewer关闭进程机制  
#############################
#
CIEWER_BIN_FOLDER=$(cd "$(dirname "$0")" || exit 1 ;pwd)
PID_FILE_NAME="Ciewer.pid"
PID_FILE="${CIEWER_BIN_FOLDER}/${PID_FILE_NAME}"
export CIEWER_BIN_FOLDER=$CIEWER_BIN_FOLDER
#
## pid文件是否存在
if [ ! -e "$PID_FILE" ]; then
    echo "Ciewer.pid文件不存在！"
    exit 1
else
    ## 文件不为空代表程序正在运行，则循环关闭进程。
    if [ -s "$PID_FILE" ]; then
        # 读取pid文件内容，开启while循环读取每一行文本赋予给变量PID_FILE。
        cat "${PID_FILE}" | while read PID;do
            ## 如已读取完毕，则退出脚本。
            [ -z "$PID" ] && exit 2
            echo "正在停止进程：${PID}..."
            ## 正常停止进程
            kill -15 "${PID}" && echo "进程：${PID}停止成功！"
        done
        # 关闭所有进程后，重置pid。
        cat /dev/null > "$PID_FILE"
    else
        echo "Ciewer进程尚未运行！"
    fi
fi

#############################
# 清理 jodconverter 启动的 LibreOffice 残留进程
# 说明：Java 进程被强制结束时 Spring 的 @PreDestroy 不会执行，
#       soffice.bin 会一直常驻。这里只清理安装目录下的那些，
#       不会影响用户自己打开的 LibreOffice。
#############################
CIEWER_HOME=$(cd "${CIEWER_BIN_FOLDER}/.." 2>/dev/null && pwd)
if [ -n "$CIEWER_HOME" ] && command -v pgrep >/dev/null 2>&1; then
    for OFFICE_PID in $(pgrep -f "soffice.bin" 2>/dev/null); do
        OFFICE_EXE=$(readlink -f "/proc/${OFFICE_PID}/exe" 2>/dev/null)
        case "${OFFICE_EXE}" in
            "${CIEWER_HOME}"/*)
                echo "正在停止残留的LibreOffice进程：${OFFICE_PID}..."
                kill -15 "${OFFICE_PID}" 2>/dev/null || kill -9 "${OFFICE_PID}" 2>/dev/null
                ;;
        esac
    done
fi
