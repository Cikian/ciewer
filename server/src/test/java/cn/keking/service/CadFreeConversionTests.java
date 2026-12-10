package cn.keking.service;

import cn.keking.config.ConfigConstants;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * CAD 免费方案（cad.conversionmodule=3，DWG -> DXF -> PDF）测试。
 *
 * <p>只覆盖与外部工具无关的逻辑：预览类型强制为 pdf、外部工具缺失时优雅失败。
 */
class CadFreeConversionTests {

    private String originalPreviewType;
    private String originalModule;
    private String originalDwg2dxf;

    @AfterEach
    void restore() {
        ConfigConstants.setCadPreviewTypeValue(originalPreviewType);
        ConfigConstants.setCadFreeDwg2dxfPathValue(originalDwg2dxf);
        if (originalModule != null) {
            ConfigConstants.setconversionModuleValue(Integer.parseInt(originalModule));
        }
    }

    private void snapshot() {
        originalPreviewType = ConfigConstants.getCadPreviewType();
        originalDwg2dxf = ConfigConstants.getCadFreeDwg2dxfPath();
        originalModule = String.valueOf(ConfigConstants.getConversionModule());
    }

    @Test
    void freeModuleHonorsCadPreviewType() {
        snapshot();
        ConfigConstants.setconversionModuleValue(3);

        ConfigConstants.setCadPreviewTypeValue("svg");
        assertEquals("svg", ConfigConstants.getCadPreviewType(),
                "免费方案能直接产出 SVG，cad.preview.type=svg 必须生效");

        ConfigConstants.setCadPreviewTypeValue("PDF");
        assertEquals("pdf", ConfigConstants.getCadPreviewType(),
                "大小写应归一化，缓存名后缀与产物一致");

        ConfigConstants.setCadPreviewTypeValue("tif");
        assertEquals("pdf", ConfigConstants.getCadPreviewType(),
                "免费方案产不出 tif，必须退回 pdf 而不是产出与缓存名不符的文件");

        ConfigConstants.setconversionModuleValue(1);
        ConfigConstants.setCadPreviewTypeValue("svg");
        assertEquals("svg", ConfigConstants.getCadPreviewType(),
                "非免费方案不应改变原有 cad.preview.type 行为");
    }

    @Test
    void freeConversionFailsGracefullyWhenDwg2dxfMissing() throws Exception {
        snapshot();
        Path work = Files.createTempDirectory("cadfree-test");
        Path dwg = work.resolve("input.dwg");
        Files.write(dwg, "not a real dwg".getBytes());
        Path pdf = work.resolve("output.pdf");

        ConfigConstants.setFileDirValue(work.toString() + File.separator);
        ConfigConstants.setCadFreeDwg2dxfPathValue(work.resolve("no-such-dwg2dxf.exe").toString());
        ConfigConstants.setCadFreePythonPathValue("python");
        ConfigConstants.setCadFreeScriptPathValue("default");
        ConfigConstants.setCadFreeTimeoutValue("20");
        ConfigConstants.setCadTimeoutValue("20");
        ConfigConstants.setCadThreadValue(1);
        ConfigConstants.setconversionModuleValue(3);

        CadToPdfService service = new CadToPdfService();
        try {
            Boolean result = service.cadFreeToPdfAsync(dwg.toString(), pdf.toString(), "unit-test.pdf")
                    .get(60, TimeUnit.SECONDS);
            assertFalse(Boolean.TRUE.equals(result), "外部工具缺失时应返回失败而不是抛异常");
            assertFalse(Files.exists(pdf), "失败时不应留下半成品 PDF");
            assertTrue(Files.exists(dwg), "源文件不应被删除");
        } finally {
            service.shutdown();
            deleteRecursively(work.toFile());
        }
    }

    private static void deleteRecursively(File file) {
        File[] children = file.listFiles();
        if (children != null) {
            for (File child : children) {
                deleteRecursively(child);
            }
        }
        //noinspection ResultOfMethodCallIgnored
        file.delete();
    }
}
