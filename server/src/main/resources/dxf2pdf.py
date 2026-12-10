#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""DXF -> SVG / PDF 渲染脚本（Ciewer CAD 免费预览方案第二步）。

依赖（全部开源免费，pip 安装即可）：
    pip install ezdxf pymupdf pillow

用法：
    python dxf2pdf.py <input.dxf> <output.svg|output.pdf> \
        [--format svg|pdf] [--background white|black] [--page-width 841]

    --format 省略时按输出文件后缀推断（.svg -> svg，其余 -> pdf）。

由 Ciewer 的 CadToPdfService 以外部进程方式调用，不要改动参数顺序。

渲染路线（重要）：
    SVG 路线：ezdxf 用 SVGBackend 把图纸记录成 SVG，并把 CSS 类展开成行内属性，
              直接写盘即为 SVG 产物；需要 PDF 时再交给 PyMuPDF 把 SVG 转成 PDF。
    PDF 兜底：ezdxf 自带的 PyMuPDF 逐路径绘制后端，慢但渲染结果与旧版一致。

    为什么不直接用 PyMuPDF 绘制后端出 PDF：它逐路径调用 C 接口，图元/顶点越多越慢
    （实测 1.2MB 地铁平面图 351s，1.1MB 别墅施工图 44s），大图纸会长时间停在
    "正在渲染PDF"，看上去就是预览一直加载。改成 SVG 记录后同一批图纸是 2s / 8s。
    要回到旧的逐路径绘制（排查用）可设置环境变量 CEVIEW_CAD_RENDER=pymupdf。
"""

import argparse
import os
import re
import sys
import time

# ezdxf 的 SVG 后端把样式写成 CSS 类（.C1 / .CA / .C1F ...，十六进制命名），
# 而 MuPDF 的 SVG 解析器不支持 <style> + class 选择器，必须先把样式展开成
# 行内属性，否则所有 path 都会按默认黑色填充（表现为整片黑块）。
_CSS_CLASS = r"C[0-9A-Fa-f]+"
_DEFS_RE = re.compile(r"<defs>(.*?)</defs>", re.S)
_STYLE_RE = re.compile(r"\.(" + _CSS_CLASS + r")\s*\{([^}]*)\}")
_CLASS_ATTR_RE = re.compile(r'class="(' + _CSS_CLASS + r')"')


def _inline_css(svg: str) -> str:
    """把 ezdxf SVG 里的 CSS 类展开成行内样式属性，供 MuPDF / 浏览器直接使用。"""
    match = _DEFS_RE.search(svg)
    if not match:
        return svg
    styles = {}
    for name, body in _STYLE_RE.findall(match.group(1)):
        attrs = []
        for declaration in body.split(";"):
            if ":" not in declaration:
                continue
            key, value = declaration.split(":", 1)
            key = key.strip()
            value = value.strip()
            if key and value:
                attrs.append('%s="%s"' % (key, value))
        styles[name] = " ".join(attrs)
    inlined = _CLASS_ATTR_RE.sub(lambda m: styles.get(m.group(1), ""), svg)
    return _DEFS_RE.sub("", inlined, count=1)


def _page_size(extents, page_width: float):
    """按图纸长宽比推算页面高度（mm）；范围异常时退回正方形页面。"""
    width = max(50.0, page_width)
    height = width
    try:
        if extents.has_data and extents.size.x > 0 and extents.size.y > 0:
            height = width * (extents.size.y / extents.size.x)
    except Exception as exc:  # 范围计算失败不影响出图
        sys.stderr.write("计算图纸范围失败，使用默认页面：%s\n" % exc)
    return width, min(max(height, 50.0), width * 10.0)


def _make_page(layout_module, page_size, margin: float):
    return layout_module.Page(
        page_size[0],
        page_size[1],
        layout_module.Units.mm,
        margins=layout_module.Margins.all(max(0.0, margin)),
    )


def _write_output(output: str, payload: bytes) -> bool:
    if not payload:
        return False
    with open(output, "wb") as handle:
        handle.write(payload)
    return True


def record_svg(doc, layout_module, draw_config, args, page_size, started: float,
               inline_styles: bool = True) -> str:
    """用 SVG 后端把图纸记录成 SVG 文本。

    inline_styles=True 时把 CSS 类展开成行内属性（PyMuPDF 解析 SVG 需要）；
    直接作为 .svg 产物时保持 CSS 类即可（浏览器支持，且体积更小）。
    """
    from ezdxf.addons.drawing import RenderContext, Frontend
    from ezdxf.addons.drawing.svg import SVGBackend

    backend = SVGBackend()
    frontend = Frontend(RenderContext(doc), backend, config=draw_config)
    frontend.draw_layout(doc.modelspace(), finalize=True)
    svg = backend.get_string(_make_page(layout_module, page_size, args.margin))
    if inline_styles:
        svg = _inline_css(svg)
    sys.stdout.write("svg recorded (%.1fs, %d KB)\n" % (time.time() - started, len(svg) // 1024))
    return svg


def svg_to_pdf(svg: str) -> bytes:
    """由 PyMuPDF 把 SVG 一次性转成 PDF（矢量保留，逐路径绘制的开销在这里被绕过）。"""
    import fitz

    svg_doc = fitz.open(stream=svg.encode("utf-8"), filetype="svg")
    try:
        return svg_doc.convert_to_pdf()
    finally:
        svg_doc.close()


def render_svg(doc, layout_module, draw_config, args, page_size, started: float) -> bytes:
    """SVG 产物：直接落盘 SVG 文本（保留 CSS 类，浏览器原生支持，体积更小）。"""
    return record_svg(doc, layout_module, draw_config, args, page_size, started,
                      inline_styles=False).encode("utf-8")


def render_pdf_via_svg(doc, layout_module, draw_config, args, page_size, started: float) -> bytes:
    """PDF 产物（默认路线）：SVG 记录（样式需展开）-> PyMuPDF 转 PDF。"""
    return svg_to_pdf(record_svg(doc, layout_module, draw_config, args, page_size, started))


def render_pdf_via_pymupdf(doc, layout_module, draw_config, args, page_size, started: float) -> bytes:
    """PDF 兜底路线：ezdxf 自带的 PyMuPDF 绘制后端，慢但渲染结果与旧版完全一致。"""
    from ezdxf.addons.drawing import RenderContext, Frontend
    from ezdxf.addons.drawing.pymupdf import PyMuPdfBackend

    backend = PyMuPdfBackend()
    frontend = Frontend(RenderContext(doc), backend, config=draw_config)
    frontend.draw_layout(doc.modelspace(), finalize=True)
    sys.stdout.write("paths recorded (%.1fs)\n" % (time.time() - started))
    return backend.get_pdf_bytes(_make_page(layout_module, page_size, args.margin))


def _output_format(args) -> str:
    """产物格式：优先 --format，其次按输出后缀推断，默认 pdf。"""
    fmt = (args.format or "").strip().lower()
    if not fmt:
        fmt = os.path.splitext(args.output)[1].lstrip(".").lower()
    if fmt in ("svg", "svgz", "xml"):
        return "svg"
    return "pdf"


def main() -> int:
    parser = argparse.ArgumentParser(description="Render a DXF file to SVG or PDF")
    parser.add_argument("input", help="input DXF path")
    parser.add_argument("output", help="output SVG or PDF path")
    parser.add_argument("--format", default="", choices=["", "svg", "pdf"],
                        help="output format; defaults to the output file suffix")
    parser.add_argument("--background", default="white", choices=["white", "black"],
                        help="page background color (default: white)")
    parser.add_argument("--page-width", type=float, default=841.0,
                        help="page width in mm; height follows the drawing aspect (default: 841)")
    parser.add_argument("--margin", type=float, default=5.0, help="page margin in mm (default: 5)")
    args = parser.parse_args()

    try:
        import ezdxf
        from ezdxf import bbox
        from ezdxf.addons.drawing import layout as layout_module
        from ezdxf.addons.drawing import config as draw_config
    except ImportError as exc:  # pragma: no cover - dependency hint for operators
        sys.stderr.write(
            "缺少依赖：%s\n请先执行：pip install ezdxf pymupdf pillow\n" % exc
        )
        return 2

    started = time.time()
    output_format = _output_format(args)
    doc = ezdxf.readfile(args.input)
    modelspace = doc.modelspace()

    try:
        extents = bbox.extents(modelspace, fast=True)
    except Exception as exc:
        sys.stderr.write("计算图纸范围失败，使用默认页面：%s\n" % exc)
        extents = bbox.BoundingBox()
    page_size = _page_size(extents, args.page_width)

    policy = (draw_config.BackgroundPolicy.WHITE if args.background == "white"
              else draw_config.BackgroundPolicy.BLACK)
    configuration = draw_config.Configuration(background_policy=policy)

    force_pymupdf = os.environ.get("CEVIEW_CAD_RENDER", "").strip().lower() == "pymupdf"
    if output_format == "svg":
        routes = [("svg", render_svg)]
    elif force_pymupdf:
        routes = [("pymupdf", render_pdf_via_pymupdf)]
    else:
        routes = [
            ("svg", render_pdf_via_svg),
            ("pymupdf", render_pdf_via_pymupdf),
        ]

    errors = []
    for name, route in routes:
        try:
            payload = route(doc, layout_module, configuration, args, page_size, started)
        except Exception as exc:  # 快速路线失败时回退，保证老环境仍可出图
            errors.append("%s: %s: %s" % (name, type(exc).__name__, exc))
            sys.stderr.write("渲染路线 %s 失败：%s\n" % (name, exc))
            continue
        if not _write_output(args.output, payload):
            errors.append("%s: 生成结果为空" % name)
            continue
        sys.stdout.write("rendered %s -> %s (%.1fs, %d KB, format=%s, route=%s)\n"
                         % (args.input, args.output, time.time() - started,
                            len(payload) // 1024, output_format, name))
        return 0

    sys.stderr.write("DXF 渲染失败：%s\n" % ("; ".join(errors) if errors else "未知原因"))
    return 1


if __name__ == "__main__":
    sys.exit(main())
