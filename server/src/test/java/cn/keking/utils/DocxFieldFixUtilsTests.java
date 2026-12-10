package cn.keking.utils;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * DOCX 页眉页脚域代码预处理（{@link DocxFieldFixUtils}）测试。
 *
 * <p>覆盖 WPS 导出的“内容控件包裹页码域”场景：LibreOffice 会把域指令当文字输出，
 * 需要转换前把 &lt;w:sdt&gt; 拆掉、保留 &lt;w:sdtContent&gt; 内容。
 */
class DocxFieldFixUtilsTests {

    /** 取自真实问题文档（WPS 导出）的页脚片段 */
    private static final String WPS_FOOTER_FIELD_SDT =
            "<w:ftr xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\""
                    + " xmlns:w14=\"http://schemas.microsoft.com/office/word/2010/wordml\""
                    + " xmlns:mc=\"http://schemas.openxmlformats.org/markup-compatibility/2006\""
                    + " mc:Ignorable=\"w14 w15 wp14\">"
                    + "<w:sdt><w:sdtPr><w:id w:val=\"-1\"/></w:sdtPr><w:sdtContent>"
                    + "<w:p w14:paraId=\"55EE63EE\"><w:pPr><w:jc w:val=\"center\"/></w:pPr>"
                    + "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r>"
                    + "<w:r><w:instrText xml:space=\"preserve\">PAGE   \\* MERGEFORMAT</w:instrText></w:r>"
                    + "<w:r><w:fldChar w:fldCharType=\"separate\"/></w:r>"
                    + "<w:r><w:t>2</w:t></w:r>"
                    + "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
                    + "</w:p></w:sdtContent></w:sdt></w:ftr>";

    @Test
    void shouldUnwrapFieldSdtInFooter() {
        String fixed = DocxFieldFixUtils.unwrapFieldSdt(WPS_FOOTER_FIELD_SDT);

        assertFalse(fixed.contains("<w:sdt>"), "内容控件应被拆掉");
        assertFalse(fixed.contains("<w:sdtPr>"), "sdtPr 应被一起移除");
        assertTrue(fixed.contains("<w:instrText"), "域指令必须保留，否则页码不再更新");
        assertTrue(fixed.contains("PAGE   \\* MERGEFORMAT"), "域指令内容不应被改写");
        assertTrue(fixed.contains("<w:t>2</w:t>"), "域缓存结果应保留");
        // 命名空间声明必须原样保留（否则 mc:Ignorable 引用未声明前缀，Word 会报错）
        assertTrue(fixed.contains("xmlns:w14="), "命名空间声明不应丢失");
        assertTrue(fixed.contains("mc:Ignorable=\"w14 w15 wp14\""), "mc:Ignorable 不应丢失");
        // 其它结构不变
        assertTrue(fixed.startsWith("<w:ftr "));
        assertTrue(fixed.endsWith("</w:ftr>"));
    }

    @Test
    void shouldKeepSdtWithoutField() {
        String plainSdt = "<w:body><w:sdt><w:sdtPr><w:id w:val=\"147461831\"/></w:sdtPr>"
                + "<w:sdtContent><w:p><w:r><w:t>目 录</w:t></w:r></w:p></w:sdtContent></w:sdt></w:body>";

        assertEquals(plainSdt, DocxFieldFixUtils.unwrapFieldSdt(plainSdt),
                "不含域的内容控件不应被改动（如目录控件）");
    }

    @Test
    void shouldNotTouchXmlWithoutSdt() {
        String plainFooter = "<w:ftr><w:p><w:r><w:t>页脚文字</w:t></w:r></w:p></w:ftr>";
        assertEquals(plainFooter, DocxFieldFixUtils.unwrapFieldSdt(plainFooter));
    }

    @Test
    void shouldUnwrapNestedSdtInsideFieldSdt() {
        String nested = "<w:ftr><w:sdt><w:sdtPr><w:id w:val=\"-1\"/></w:sdtPr><w:sdtContent>"
                + "<w:p><w:sdt><w:sdtPr><w:id w:val=\"-2\"/></w:sdtPr><w:sdtContent>"
                + "<w:r><w:fldChar w:fldCharType=\"begin\"/></w:r>"
                + "<w:r><w:instrText>NUMPAGES</w:instrText></w:r>"
                + "<w:r><w:fldChar w:fldCharType=\"end\"/></w:r>"
                + "</w:sdtContent></w:sdt></w:p></w:sdtContent></w:sdt></w:ftr>";

        String fixed = DocxFieldFixUtils.unwrapFieldSdt(nested);

        assertFalse(fixed.contains("<w:sdt>"), "嵌套的内容控件也应全部拆掉");
        assertTrue(fixed.contains("NUMPAGES"));
        assertTrue(fixed.endsWith("</w:ftr>"), "根节点闭合必须保持完整");
    }

    @Test
    void shouldKeepMultipleParagraphsOrder() {
        String xml = "<w:ftr><w:p><w:r><w:t>A</w:t></w:r></w:p>"
                + "<w:sdt><w:sdtPr><w:id w:val=\"-1\"/></w:sdtPr><w:sdtContent>"
                + "<w:p><w:r><w:instrText>PAGE</w:instrText></w:r></w:p>"
                + "</w:sdtContent></w:sdt>"
                + "<w:p><w:r><w:t>B</w:t></w:r></w:p></w:ftr>";

        String fixed = DocxFieldFixUtils.unwrapFieldSdt(xml);

        int a = fixed.indexOf("<w:t>A</w:t>");
        int field = fixed.indexOf("PAGE");
        int b = fixed.indexOf("<w:t>B</w:t>");
        assertTrue(a > 0 && field > a && b > field, "拆分后段落顺序必须保持不变");
    }
}
