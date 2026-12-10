package cn.keking.utils;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Enumeration;
import java.util.regex.Pattern;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipInputStream;
import java.util.zip.ZipOutputStream;

/**
 * DOCX 域代码预处理工具。
 *
 * <p>背景：WPS / 部分导出工具会把页眉页脚里的 PAGE、NUMPAGES 等域包在结构化文档标签（SDT，
 * 即内容控件）里，例如：
 * <pre>
 * &lt;w:sdt&gt;&lt;w:sdtPr&gt;&lt;w:id w:val="-1"/&gt;&lt;/w:sdtPr&gt;&lt;w:sdtContent&gt;
 *     ...&lt;w:fldChar w:fldCharType="begin"/&gt;...&lt;w:instrText&gt;PAGE \* MERGEFORMAT&lt;/w:instrText&gt;...
 * &lt;/w:sdtContent&gt;&lt;/w:sdt&gt;
 * </pre>
 * LibreOffice（Ciewer 的转换内核）在导入被 SDT 包裹的域时，会把域指令当成普通文字输出，
 * 于是预览里页码位置显示成 “PAGE \* MERGEFORMAT2” 这样的乱码（Word 自身会正确求值，所以源文件看起来没问题）。
 *
 * <p>处理方式：转换前把页眉/页脚（含脚注/尾注）里“包含域的 SDT”拆掉，只保留其 sdtContent 内容，
 * 其它字节保持原样（不做 DOM 序列化，避免破坏 mc:Ignorable 之类的命名空间声明）。
 * 不含域的 SDT 一律不动。
 */
public final class DocxFieldFixUtils {

    private static final Logger logger = LoggerFactory.getLogger(DocxFieldFixUtils.class);

    /** 需要检查的 OOXML 部件：页眉、页脚、脚注、尾注 */
    private static final Pattern FIELD_PART_PATTERN =
            Pattern.compile("word/(header\\d*|footer\\d*|footnotes|endnotes)\\.xml");

    private static final String SDT_OPEN = "<w:sdt";
    private static final String SDT_CLOSE = "</w:sdt>";
    private static final String SDT_CONTENT_OPEN = "<w:sdtContent";
    private static final String SDT_CONTENT_CLOSE = "</w:sdtContent>";

    private DocxFieldFixUtils() {
    }

    /**
     * 预处理入口：如果文件是 OOXML 文档且页眉页脚里存在被 SDT 包裹的域，返回一个已修复的临时文件；
     * 否则原样返回传入的文件（调用方无需区分，只要在转换结束后调用 {@link #cleanup(File, File)}）。
     *
     * @param inputFile 待转换的源文件
     * @return 实际用于转换的文件（可能是 inputFile 本身，也可能是临时文件）
     */
    public static File preprocess(File inputFile) {
        if (inputFile == null || !inputFile.isFile()) {
            return inputFile;
        }
        String name = inputFile.getName();
        String lower = name.toLowerCase();
        if (!(lower.endsWith(".docx") || lower.endsWith(".docm")
                || lower.endsWith(".dotx") || lower.endsWith(".dotm"))) {
            return inputFile;
        }
        int dot = name.lastIndexOf('.');
        String baseName = dot > 0 ? name.substring(0, dot) : name;
        String extension = dot > 0 ? name.substring(dot) : ".docx";
        File parentDir = inputFile.getAbsoluteFile().getParentFile();
        if (parentDir == null || !parentDir.isDirectory()) {
            parentDir = new File(System.getProperty("java.io.tmpdir"));
        }
        File fixedFile = new File(parentDir,
                baseName + "_fieldfix_" + System.nanoTime() + extension);
        try {
            // 先做一次轻量探测，只读页眉/页脚等部件，避免给每个 docx 都白写一遍临时文件
            if (!needsFix(inputFile)) {
                return inputFile;
            }
            if (rewrite(inputFile, fixedFile)) {
                logger.info("DOCX 域代码预处理完成（已拆分页眉/页脚中的内容控件）：{} -> {}",
                        name, fixedFile.getName());
                return fixedFile;
            }
            Files.deleteIfExists(fixedFile.toPath());
            return inputFile;
        } catch (Exception e) {
            logger.warn("DOCX 域代码预处理失败，将直接使用源文件转换：{}", name, e);
            try {
                Files.deleteIfExists(fixedFile.toPath());
            } catch (Exception ignore) {
                // ignore
            }
            return inputFile;
        }
    }

    /**
     * 转换结束后清理临时文件。当转换文件与源文件相同（无需修复或修复失败）时不做任何操作。
     */
    public static void cleanup(File sourceFile, File convertedFile) {
        if (convertedFile == null || convertedFile.equals(sourceFile)) {
            return;
        }
        try {
            Files.deleteIfExists(convertedFile.toPath());
        } catch (Exception e) {
            logger.warn("删除 DOCX 预处理临时文件失败：{}", convertedFile.getAbsolutePath(), e);
        }
    }

    /**
     * 轻量探测：只读取页眉/页脚/脚注/尾注部件，判断是否存在“被内容控件包裹的域”。
     */
    private static boolean needsFix(File inputFile) throws Exception {
        try (ZipFile zip = new ZipFile(inputFile, StandardCharsets.UTF_8)) {
            Enumeration<? extends ZipEntry> entries = zip.entries();
            while (entries.hasMoreElements()) {
                ZipEntry entry = entries.nextElement();
                if (entry.isDirectory() || !FIELD_PART_PATTERN.matcher(entry.getName()).matches()) {
                    continue;
                }
                try (InputStream in = zip.getInputStream(entry)) {
                    String xml = new String(in.readAllBytes(), StandardCharsets.UTF_8);
                    if (!unwrapFieldSdt(xml).equals(xml)) {
                        return true;
                    }
                }
            }
        }
        return false;
    }

    /**
     * 重写 zip 包，返回是否发生了修改。
     */
    private static boolean rewrite(File inputFile, File outputFile) throws Exception {
        boolean changed = false;
        try (ZipInputStream zis = new ZipInputStream(
                new BufferedInputStream(new FileInputStream(inputFile)), StandardCharsets.UTF_8);
             ZipOutputStream zos = new ZipOutputStream(
                     new BufferedOutputStream(new FileOutputStream(outputFile)), StandardCharsets.UTF_8)) {
            ZipEntry entry;
            while ((entry = zis.getNextEntry()) != null) {
                String entryName = entry.getName();
                ZipEntry outEntry = new ZipEntry(entryName);
                if (entry.getTime() > 0) {
                    outEntry.setTime(entry.getTime());
                }
                zos.putNextEntry(outEntry);
                if (!entry.isDirectory() && FIELD_PART_PATTERN.matcher(entryName).matches()) {
                    String xml = new String(zis.readAllBytes(), StandardCharsets.UTF_8);
                    String fixedXml = unwrapFieldSdt(xml);
                    if (!fixedXml.equals(xml)) {
                        changed = true;
                    }
                    zos.write(fixedXml.getBytes(StandardCharsets.UTF_8));
                } else {
                    zis.transferTo(zos);
                }
                zos.closeEntry();
                zis.closeEntry();
            }
        }
        return changed;
    }

    /**
     * 把 XML 片段中所有“包含域的 &lt;w:sdt&gt;”替换为其 &lt;w:sdtContent&gt; 的内容。
     */
    static String unwrapFieldSdt(String xml) {
        if (xml == null || xml.isEmpty() || !xml.contains(SDT_OPEN)) {
            return xml;
        }
        StringBuilder out = new StringBuilder(xml.length());
        int pos = 0;
        int length = xml.length();
        while (pos < length) {
            int start = indexOfSdtStart(xml, pos);
            if (start < 0) {
                out.append(xml, pos, length);
                break;
            }
            int end = findSdtEnd(xml, start);
            if (end < 0) {
                out.append(xml, pos, length);
                break;
            }
            out.append(xml, pos, start);
            String block = xml.substring(start, end);
            String content = extractSdtContent(block);
            if (content != null && containsField(content)) {
                out.append(unwrapFieldSdt(content));
            } else {
                out.append(block);
            }
            pos = end;
        }
        return out.toString();
    }

    /**
     * 找到下一个 &lt;w:sdt&gt; / &lt;w:sdt ...&gt; 的起始下标（排除 &lt;w:sdtPr&gt; 之类的标签）。
     */
    private static int indexOfSdtStart(String xml, int from) {
        int index = from;
        while (true) {
            index = xml.indexOf(SDT_OPEN, index);
            if (index < 0) {
                return -1;
            }
            int next = index + SDT_OPEN.length();
            if (next < xml.length()) {
                char c = xml.charAt(next);
                if (c == '>' || c == ' ' || c == '\t' || c == '\r' || c == '\n') {
                    return index;
                }
            }
            index = next;
        }
    }

    /**
     * 从 sdt 起始下标开始，按嵌套深度找到配对的 &lt;/w:sdt&gt; 结束下标（不含结束标签本身之后的位置）。
     */
    private static int findSdtEnd(String xml, int sdtStart) {
        int depth = 0;
        int index = sdtStart;
        while (index < xml.length()) {
            int open = indexOfSdtStart(xml, index);
            int close = xml.indexOf(SDT_CLOSE, index);
            if (close < 0 && open < 0) {
                return -1;
            }
            if (open >= 0 && (close < 0 || open < close)) {
                depth++;
                index = open + SDT_OPEN.length();
            } else {
                depth--;
                index = close + SDT_CLOSE.length();
                if (depth == 0) {
                    return index;
                }
            }
        }
        return -1;
    }

    /**
     * 取出 &lt;w:sdtContent&gt; 内部的内容；找不到时返回 null。
     */
    private static String extractSdtContent(String block) {
        int open = block.indexOf(SDT_CONTENT_OPEN);
        if (open < 0) {
            return null;
        }
        int contentStart = block.indexOf('>', open);
        if (contentStart < 0) {
            return null;
        }
        contentStart++;
        int depth = 1;
        int index = contentStart;
        while (index < block.length()) {
            int nextOpen = block.indexOf(SDT_CONTENT_OPEN, index);
            int nextClose = block.indexOf(SDT_CONTENT_CLOSE, index);
            if (nextClose < 0) {
                return null;
            }
            if (nextOpen >= 0 && nextOpen < nextClose) {
                depth++;
                index = nextOpen + SDT_CONTENT_OPEN.length();
            } else {
                depth--;
                if (depth == 0) {
                    return block.substring(contentStart, nextClose);
                }
                index = nextClose + SDT_CONTENT_CLOSE.length();
            }
        }
        return null;
    }

    private static boolean containsField(String content) {
        return content.contains("w:fldChar") || content.contains("w:instrText")
                || content.contains("w:fldSimple");
    }
}
