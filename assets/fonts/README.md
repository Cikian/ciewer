# assets/fonts — 发行版内置字体

打 Windows / Linux 发行版时，这两个字体文件会被复制进 `libreoffice/share/fonts/truetype/ciewer/`
以及包内 `fonts/`，用来避免 Office/PDF 转档时的中文跑版。**不要把这里改回 gitignore**：
字体随仓库分发，CI 与本地都不再依赖外网下载（`tools/build-release.*` 的 `-FetchFonts`
只在目录为空时才会去 GitHub raw 兜底下载）。

| 文件 | 字体 | 大小 | 用途 |
| --- | --- | --- | --- |
| `NotoSansSC-VF.ttf` | 思源黑体（Noto Sans SC）可变字重 | 16.95 MB | 正文/无衬线中文 |
| `NotoSerifSC-VF.ttf` | 思源宋体（Noto Serif SC）可变字重 | 23.96 MB | 标题/衬线中文 |
| `LICENSE-OFL.txt` | SIL Open Font License 1.1 | 4.3 KB | 授权文本，随包分发 |

- 来源：`https://github.com/google/fonts`（`ofl/notosanssc/NotoSansSC[wght].ttf`、`ofl/notoserifsc/NotoSerifSC[wght].ttf`）
- 授权：**SIL Open Font License 1.1**，允许商用与再分发（保留 `LICENSE-OFL.txt` 即可）
- 校验（SHA256）：

```
A3041811A78C361B1DE50F953C805E0244951C21C5BD412F7232EF0D899AF0DA  NotoSansSC-VF.ttf
050080D9255A86808F2945BFFAC582B31EF32BC36411CE29563B4961670C66F9  NotoSerifSC-VF.ttf
1C05C68C34F9708415AADA51F17E1B0092D2CEA709BF4A94CD38114F9E73D7D9  LICENSE-OFL.txt
```

换字体时注意：`tools/build-release.ps1` / `.sh` 会把该目录下所有 `*.ttf/*.otf/*.ttc` 打进包，
`*.txt/*.md` 只放进包内 `fonts/`；因此新增/替换字体只需往这里放文件，无需改脚本。
