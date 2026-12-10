package cn.keking.service;

import cn.keking.config.ConfigConstants;
import cn.keking.model.FileAttribute;
import cn.keking.utils.FileConvertStatusManager;
import cn.keking.utils.RemoveSvgAdSimple;
import com.aspose.cad.*;
import com.aspose.cad.fileformats.cad.CadDrawTypeMode;
import com.aspose.cad.fileformats.tiff.enums.TiffExpectedFormat;
import com.aspose.cad.imageoptions.*;
import jakarta.annotation.PreDestroy;
import org.jodconverter.core.util.OSUtils;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

import java.io.*;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;

/**
 * CAD文件转换服务 - 精简版
 * 支持实时状态跟踪和状态锁定机制
 */
@Component
public class CadToPdfService {
    private static final Logger logger = LoggerFactory.getLogger(CadToPdfService.class);

    /** 免费方案输出 SVG 时，超过该体积打印告警（SVG 是纯文本，通常是 PDF 的 2~3 倍） */
    private static final long FREE_SVG_WARN_BYTES = 20L * 1024 * 1024;

    // 使用虚拟线程执行器
    private final ExecutorService virtualThreadExecutor;
    // 存储正在运行的转换任务
    private final ConcurrentHashMap<String, Future<?>> runningTasks = new ConcurrentHashMap<>();
    // 存储任务的完成状态
    private final ConcurrentHashMap<String, AtomicBoolean> taskCompletionStatus = new ConcurrentHashMap<>();
    // 并发控制信号量
    private final Semaphore concurrentLimit;
    // 转换超时时间（秒）
    private final long conversionTimeout;

    public CadToPdfService() {
        int maxConcurrent = getConcurrentLimit();
        this.concurrentLimit = new Semaphore(maxConcurrent);
        this.virtualThreadExecutor = Executors.newVirtualThreadPerTaskExecutor();
        this.conversionTimeout = getConversionTimeout();

        logger.info("CAD转换服务初始化完成，最大并发数: {}，转换超时: {}秒", maxConcurrent, conversionTimeout);
    }

    /**
     * CAD文件转换 - 异步版本
     */
    public CompletableFuture<Boolean> cadToPdfAsync(String inputFilePath, String outputFilePath, String cacheName,
                                                    String cadPreviewType, FileAttribute fileAttribute) {
        return submitConversionTask(cacheName, outputFilePath,
                () -> performCadConversion(inputFilePath, outputFilePath, cacheName, cadPreviewType, fileAttribute),
                true);
    }

    /**
     * cadViewer转换
     */
    public CompletableFuture<Boolean> cadViewerConvert(String sDwgFile, String outFilePath, String cachefilepath,
                                                       String cadPreviewType, String cacheName) {
        return submitConversionTask(cacheName, outFilePath + "/" + cacheName,
                () -> executeCadViewerConversion(sDwgFile, outFilePath, cachefilepath, cadPreviewType, cacheName),
                false);
    }

    /**
     * 免费方案转换（cad.conversionmodule=3）：DWG → DXF → PDF。
     *
     * <p>两步都调用外部免费工具：
     * <ol>
     *   <li>dwg2dxf（GNU LibreDWG，GPLv3，独立可执行文件）把 DWG 转成 DXF；</li>
     *   <li>dxf2pdf.py（ezdxf + PyMuPDF，MIT 许可）把 DXF 渲染成 PDF。</li>
     * </ol>
     * 全程无水印、无商业授权费用。
     */
    public CompletableFuture<Boolean> cadFreeToPdfAsync(String inputFilePath, String outputFilePath, String cacheName) {
        long freeTimeout = getFreeStepTimeout();
        long watchdog = Math.max(conversionTimeout, freeTimeout + 60);
        return submitConversionTask(cacheName, outputFilePath,
                () -> performFreeConversion(inputFilePath, outputFilePath, cacheName),
                true, watchdog);
    }

    /**
     * 通用的转换任务提交方法
     */
    private CompletableFuture<Boolean> submitConversionTask(String cacheName, String outputFilePath,
                                                            Supplier<Boolean> conversionSupplier,
                                                            boolean deleteOnTimeout) {
        return submitConversionTask(cacheName, outputFilePath, conversionSupplier, deleteOnTimeout, conversionTimeout);
    }

    private CompletableFuture<Boolean> submitConversionTask(String cacheName, String outputFilePath,
                                                            Supplier<Boolean> conversionSupplier,
                                                            boolean deleteOnTimeout, long timeoutSeconds) {
        FileConvertStatusManager.startConvert(cacheName);
        CompletableFuture<Boolean> taskFuture = new CompletableFuture<>();
        taskCompletionStatus.put(cacheName, new AtomicBoolean(false));

        Future<?> future = virtualThreadExecutor.submit(() -> {
            try {
                FileConvertStatusManager.updateProgress(cacheName, "正在启动转换任务", 5);
                boolean result = conversionSupplier.get();
                if (result) {
                    taskFuture.complete(true);
                    taskCompletionStatus.get(cacheName).set(true);
                } else {
                    taskFuture.complete(false);
                }
            } catch (Exception e) {
                logger.error("CAD转换任务执行失败: {}", cacheName, e);
                FileConvertStatusManager.markError(cacheName, "转换过程异常: " + e.getMessage());
                taskFuture.completeExceptionally(e);
            } finally {
                runningTasks.remove(cacheName);
                taskCompletionStatus.remove(cacheName);
            }
        });

        runningTasks.put(cacheName, future);
        scheduleTimeoutCheck(cacheName, taskFuture, future, outputFilePath, deleteOnTimeout, timeoutSeconds);

        return taskFuture;
    }

    /**
     * 调度超时检查
     */
    private void scheduleTimeoutCheck(String fileName, CompletableFuture<Boolean> taskFuture,
                                      Future<?> future, String outputFilePath, boolean deleteOnTimeout,
                                      long timeoutSeconds) {
        virtualThreadExecutor.submit(() -> {
            try {
                taskFuture.get(timeoutSeconds, TimeUnit.SECONDS);
            } catch (TimeoutException e) {
                handleConversionTimeout(fileName, taskFuture, future, outputFilePath, deleteOnTimeout, timeoutSeconds);
            } catch (Exception e) {
                handleConversionException(fileName, taskFuture, e);
            }
        });
    }

    /**
     * 处理转换超时
     */
    private void handleConversionTimeout(String fileName, CompletableFuture<Boolean> taskFuture,
                                         Future<?> future, String outputFilePath, boolean deleteOnTimeout,
                                         long timeoutSeconds) {
        logger.error("CAD转换超时，取消任务: {}, 超时时间: {}秒", fileName, timeoutSeconds);
        FileConvertStatusManager.markTimeout(fileName);
        cancelRunningTask(fileName, future);
        if (deleteOnTimeout) {
            deleteIncompleteFile(outputFilePath);
        }
        taskFuture.complete(false);
    }

    /**
     * 处理转换异常
     */
    private void handleConversionException(String fileName, CompletableFuture<Boolean> taskFuture, Exception e) {
        logger.error("CAD转换异常: {}", fileName, e);
        FileConvertStatusManager.markError(fileName, "转换任务异常: " + e.getMessage());
        taskFuture.complete(false);
    }

    /**
     * 执行实际的CAD转换逻辑
     */
    private boolean performCadConversion(String inputFilePath, String outputFilePath, String cacheName,
                                         String cadPreviewType, FileAttribute fileAttribute) {
        return executeWithConcurrencyControl(cacheName, () -> {
            long totalStartTime = System.currentTimeMillis();
            try {
                if (!validateInputParameters(inputFilePath, outputFilePath, cadPreviewType)) {
                    FileConvertStatusManager.markError(cacheName, "文件参数验证失败");
                    return false;
                }

                FileConvertStatusManager.updateProgress(cacheName, "正在准备输出目录", 30);
                createOutputDirectoryIfNeeded(outputFilePath, fileAttribute.isCompressFile());

                FileConvertStatusManager.updateProgress(cacheName, "正在加载CAD文件", 40);
                try (Image cadImage = Image.load(inputFilePath, createLoadOptions())) {
                    FileConvertStatusManager.updateProgress(cacheName, "CAD文件加载完成，开始渲染", 50);

                    CadRasterizationOptions rasterizationOptions = createRasterizationOptions(cadImage);
                    Object options = createConversionOptions(cadPreviewType, rasterizationOptions);

                    FileConvertStatusManager.updateProgress(cacheName, "正在生成输出文件", 80);
                    saveConvertedFile(outputFilePath, cadImage, options);

                    FileConvertStatusManager.updateProgress(cacheName, "文件转换完成", 90);

                    if ("svg".equalsIgnoreCase(cadPreviewType) && ConfigConstants.getCadwatermark()) {
                       // postProcessSvgFile(outputFilePath);
                    }

                    FileConvertStatusManager.updateProgress(cacheName, "转换成功", 100);
                    FileConvertStatusManager.convertSuccess(cacheName);
                    return true;
                }
            } catch (Exception e) {
                logger.error("CAD转换执行失败: {}", cacheName, e);
                FileConvertStatusManager.markError(cacheName, "转换失败: " + e.getMessage());
                deleteIncompleteFile(outputFilePath);
                return false;
            }
        }, "正在启动转换", "已获取转换资源，开始转换");
    }

    /**
     * 执行外部CAD转换器转换
     */
    private boolean executeCadViewerConversion(String sDwgFile, String outFilePath, String cachefilepath,
                                               String cadPreviewType, String cacheName) {
        return executeWithConcurrencyControl(cacheName, () -> {
            try {
                if (!validateInputParameters(sDwgFile, outFilePath + "/" + cacheName, cadPreviewType)) {
                    FileConvertStatusManager.markError(cacheName, "文件参数验证失败");
                    return false;
                }

                FileConvertStatusManager.updateProgress(cacheName, "正在准备输出目录", 30);
                createOutputDirectoryForExternal(outFilePath, cacheName);

                FileConvertStatusManager.updateProgress(cacheName, "正在启动外部CAD转换器", 40);
                String result = executeExternalCadViewer(sDwgFile, outFilePath, cachefilepath, cadPreviewType, cacheName);

                if (result != null && result.contains("Elapsed Time")) {
                    FileConvertStatusManager.updateProgress(cacheName, "转换成功", 100);
                    FileConvertStatusManager.convertSuccess(cacheName);
                    return true;
                } else {
                    FileConvertStatusManager.markError(cacheName, "外部转换失败: " + result);
                    return false;
                }
            } catch (Exception e) {
                logger.error("外部CAD转换执行失败: {}", cacheName, e);
                FileConvertStatusManager.markError(cacheName, "外部转换失败: " + e.getMessage());
                return false;
            }
        }, "正在启动外部CAD转换", "已获取转换资源，开始外部转换");
    }

    /**
     * 免费方案：DWG/DXF -> SVG 或 PDF（由 cad.preview.type 决定）
     * <p>
     * 输入本身是 DXF 时跳过第一步（dwg2dxf 只解析 DWG，喂 DXF 会失败），直接渲染；
     */
    private boolean performFreeConversion(String inputFilePath, String outputFilePath, String cacheName) {
        return executeWithConcurrencyControl(cacheName, () -> {
            File dxfFile = null;
            try {
                // 免费方案支持 svg/pdf 两种产物，具体由 cad.preview.type 决定
                final String previewType = ConfigConstants.getCadPreviewType();
                final String typeLabel = previewType.toUpperCase(Locale.ROOT);
                if (!validateInputParameters(inputFilePath, outputFilePath, previewType)) {
                    FileConvertStatusManager.markError(cacheName, "文件参数验证失败");
                    return false;
                }
                File outputFile = new File(outputFilePath);
                File parentDir = outputFile.getAbsoluteFile().getParentFile();
                if (parentDir != null && !parentDir.exists() && !parentDir.mkdirs()) {
                    FileConvertStatusManager.markError(cacheName, "无法创建输出目录: " + parentDir);
                    return false;
                }
                long stepTimeout = getFreeStepTimeout();
                final File renderDxf;
                if (isDxfInput(inputFilePath)) {
                    // 输入本身就是 DXF：直接进入渲染。
                    // 不能喂给 dwg2dxf —— 它只解析 DWG 二进制，遇到 DXF 会报
                    // "ERROR: Failed to decode file ... 0x800"，最终表现为"系统暂不支持在线预览"。
                    FileConvertStatusManager.updateProgress(cacheName, "检测到 DXF 输入，跳过 DWG 解析", 45);
                    renderDxf = new File(inputFilePath);
                } else if (isDwgInput(inputFilePath)) {
                    dxfFile = new File(parentDir, ".cadfree_" + System.nanoTime() + ".dxf");

                    // 第一步：DWG -> DXF（LibreDWG dwg2dxf）
                    FileConvertStatusManager.updateProgress(cacheName, "正在解析DWG（dwg2dxf）", 40);
                    String dwg2dxf = resolveDwg2dxfCommand();
                    String step1 = executeProcessWithVirtualThreads(
                            List.of(dwg2dxf, "-y", "-o", dxfFile.getAbsolutePath(), inputFilePath),
                            null, "utf-8", stepTimeout);
                    if (!dxfFile.exists() || dxfFile.length() == 0) {
                        logger.error("dwg2dxf 转换失败，输出为空。命令：{}，输出：{}", dwg2dxf, step1);
                        FileConvertStatusManager.markError(cacheName,
                                "DWG转DXF失败，请检查 cad.free.dwg2dxf.path 配置：" + lastLines(step1, 3));
                        return false;
                    }
                    renderDxf = dxfFile;
                } else {
                    // dwf/iges/stl/ifc 等格式免费方案不支持，明确提示而不是抛底层解码错误
                    logger.warn("CAD 免费方案仅支持 dwg/dxf，当前文件格式不支持: {}", inputFilePath);
                    FileConvertStatusManager.markError(cacheName,
                            "免费方案仅支持 dwg/dxf；其他 CAD 格式请把 cad.conversionmodule 改为 1(aspose-cad) 或 2(cadviewer)");
                    return false;
                }

                // 第二步：DXF -> SVG/PDF（ezdxf，必要时经 PyMuPDF 转 PDF）
                FileConvertStatusManager.updateProgress(cacheName, "正在渲染" + typeLabel + "（ezdxf）", 70);
                String python = resolvePythonCommand();
                String script = resolveRenderScript();
                String background = defaultIfBlank(ConfigConstants.getCadFreeBackground(), "white");
                String step2 = executeProcessWithVirtualThreads(
                        List.of(python, script, renderDxf.getAbsolutePath(), outputFilePath,
                                "--background", background, "--format", previewType),
                        null, "utf-8", stepTimeout);
                if (!outputFile.exists() || outputFile.length() == 0) {
                    logger.error("dxf 渲染失败（{}）。python={} script={} 输出：{}", typeLabel, python, script, step2);
                    FileConvertStatusManager.markError(cacheName,
                            "DXF渲染" + typeLabel + "失败，请检查 python/ezdxf 环境：" + lastLines(step2, 3));
                    deleteIncompleteFile(outputFilePath);
                    return false;
                }

                FileConvertStatusManager.updateProgress(cacheName, "转换成功", 100);
                FileConvertStatusManager.convertSuccess(cacheName);
                logger.info("CAD免费方案转换成功（{}）：{} -> {}（{} KB）", typeLabel, inputFilePath,
                        outputFilePath, outputFile.length() / 1024);
                if ("svg".equals(previewType) && outputFile.length() > FREE_SVG_WARN_BYTES) {
                    // SVG 是纯文本矢量，体积通常是 PDF 的 2~3 倍；过大时浏览器内联解析会明显卡顿
                    logger.warn("CAD 输出 SVG 体积较大（{} MB）：{}，如前端加载缓慢可把 cad.preview.type 改为 pdf",
                            outputFile.length() / 1024 / 1024, outputFilePath);
                }
                return true;
            } catch (Exception e) {
                logger.error("CAD免费方案转换执行失败: {}", cacheName, e);
                FileConvertStatusManager.markError(cacheName, "转换失败: " + e.getMessage());
                deleteIncompleteFile(outputFilePath);
                return false;
            } finally {
                if (dxfFile != null) {
                    deleteIncompleteFile(dxfFile.getAbsolutePath());
                }
            }
        }, "正在启动免费CAD转换", "已获取转换资源，开始转换");
    }

    /**
     * 带并发控制的执行方法
     */
    private boolean executeWithConcurrencyControl(String cacheName, Supplier<Boolean> task,
                                                  String startMessage, String acquiredMessage) {
        try {
            if (!concurrentLimit.tryAcquire(30, TimeUnit.SECONDS)) {
                FileConvertStatusManager.updateProgress(cacheName, "系统繁忙，等待资源中...", 15);
                throw new TimeoutException("系统繁忙，请稍后重试");
            }

            FileConvertStatusManager.updateProgress(cacheName, acquiredMessage, 20);
            return task.get();
        } catch (TimeoutException e) {
            FileConvertStatusManager.markError(cacheName, "获取转换资源超时");
            return false;
        } catch (Exception e) {
            FileConvertStatusManager.markError(cacheName, "转换过程异常: " + e.getMessage());
            return false;
        } finally {
            concurrentLimit.release();
        }
    }

    /**
     * 创建转换选项
     */
    private Object createConversionOptions(String cadPreviewType, CadRasterizationOptions rasterizationOptions) {
        return switch (cadPreviewType.toLowerCase()) {
            case "svg" -> createSvgOptions(rasterizationOptions);
            case "pdf" -> createPdfOptions(rasterizationOptions);
            case "tif", "tiff" -> createTiffOptions(rasterizationOptions);
            default -> throw new IllegalArgumentException("不支持的预览类型: " + cadPreviewType);
        };
    }

    /**
     * 执行外部CAD转换器
     */
    private String executeExternalCadViewer(String sDwgFile, String outFilePath, String cachefilepath,
                                            String cadPreviewType, String cacheName) throws Exception {
        boolean isWindows = OSUtils.IS_OS_WINDOWS;
        String encoding = isWindows ? "gbk" : "utf-8";
        outFilePath = outFilePath.replace(cacheName, "");

        List<String> command = buildExternalCommand(sDwgFile, outFilePath, cachefilepath, cadPreviewType, cacheName, isWindows);

        FileConvertStatusManager.updateProgress(cacheName, "正在执行外部转换器", 60);

        try (ExecutorService executor = Executors.newVirtualThreadPerTaskExecutor()) {
            CompletableFuture<String> conversionFuture = CompletableFuture.supplyAsync(() -> {
                try {
                    return executeProcessWithVirtualThreads(command, cachefilepath, encoding,
                            Long.parseLong(ConfigConstants.getCadTimeout()));
                } catch (Exception e) {
                    throw new CompletionException("外部CAD转换失败", e);
                }
            }, executor);

            FileConvertStatusManager.updateProgress(cacheName, "正在等待转换完成", 80);
            return conversionFuture.get(Integer.parseInt(ConfigConstants.getCadTimeout()), TimeUnit.SECONDS);
        } catch (TimeoutException e) {
            throw new Exception("外部转换超时，已终止任务", e);
        }
    }

    /**
     * 构建外部命令
     */
    private List<String> buildExternalCommand(String sDwgFile, String outFilePath, String cachefilepath,
                                              String cadPreviewType, String cacheName, boolean isWindows) {
        List<String> command = new ArrayList<>();
        command.add(isWindows ? cachefilepath + "cadviewer.exe" : "./cadviewer");
        command.add("-i=\"" + sDwgFile + "\"");
        command.add("-o=\"" + outFilePath + "/" + cacheName + "\"");
        command.add("-f=\"" + cadPreviewType + "\"");
        command.add("-basic");
        command.add("-lpath=\"" + cachefilepath + "\"");
        command.add("-xpath=\"" + cachefilepath + "files/\"");
        command.add("-fpath=\"" + cachefilepath + "fonts/\"");
        return command;
    }

    // ============== 工具方法 ==============

    private boolean validateInputParameters(String inputFilePath, String outputFilePath, String cadPreviewType) {
        if (inputFilePath == null || inputFilePath.trim().isEmpty() || outputFilePath == null || outputFilePath.trim().isEmpty()) {
            return false;
        }
        File inputFile = new File(inputFilePath);
        return inputFile.exists() && isSupportedPreviewType(cadPreviewType);
    }

    private boolean isSupportedPreviewType(String previewType) {
        return switch (previewType.toLowerCase()) {
            case "svg", "pdf", "tif", "tiff" -> true;
            default -> false;
        };
    }

    private void createOutputDirectoryIfNeeded(String outputFilePath, boolean isCompressFile) {
        if (isCompressFile) {
            createDirectory(new File(outputFilePath).getParentFile());
        }
    }

    private void createOutputDirectoryForExternal(String outputFilePath, String cacheName) {
        createDirectory(new File(outputFilePath.replace(cacheName, "")));
    }

    private void createDirectory(File dir) {
        if (dir != null && !dir.exists() && !dir.mkdirs()) {
            throw new RuntimeException("无法创建输出目录: " + dir.getAbsolutePath());
        }
    }

    private LoadOptions createLoadOptions() {
        LoadOptions opts = new LoadOptions();
        opts.setSpecifiedEncoding(CodePages.SimpChinese);
        return opts;
    }

    private CadRasterizationOptions createRasterizationOptions(Image cadImage) {
        RasterizationQuality quality = new RasterizationQuality();
        RasterizationQualityValue highQuality = RasterizationQualityValue.High;
        quality.setArc(highQuality);
        quality.setHatch(highQuality);
        quality.setText(highQuality);
        quality.setOle(highQuality);
        quality.setObjectsPrecision(highQuality);
        quality.setTextThicknessNormalization(true);

        CadRasterizationOptions options = new CadRasterizationOptions();
        options.setBackgroundColor(Color.getWhite());
        options.setPageWidth(cadImage.getWidth());
        options.setPageHeight(cadImage.getHeight());
        options.setUnitType(cadImage.getUnitType());
        options.setAutomaticLayoutsScaling(false);
        options.setNoScaling(false);
        options.setQuality(quality);
        options.setDrawType(CadDrawTypeMode.UseObjectColor);
        options.setExportAllLayoutContent(true);
        options.setVisibilityMode(VisibilityMode.AsScreen);
        return options;
    }

    private SvgOptions createSvgOptions(CadRasterizationOptions rasterizationOptions) {
        SvgOptions options = new SvgOptions();
        options.setVectorRasterizationOptions(rasterizationOptions);
        return options;
    }

    private PdfOptions createPdfOptions(CadRasterizationOptions rasterizationOptions) {
        PdfOptions options = new PdfOptions();
        options.setVectorRasterizationOptions(rasterizationOptions);
        return options;
    }

    private TiffOptions createTiffOptions(CadRasterizationOptions rasterizationOptions) {
        return new TiffOptions(TiffExpectedFormat.TiffJpegRgb);
    }

    private void saveConvertedFile(String outputFilePath, Image cadImage, Object options) throws IOException {
        try (OutputStream outputStream = new FileOutputStream(outputFilePath)) {
            switch (options) {
                case SvgOptions svgOptions -> cadImage.save(outputStream, svgOptions);
                case PdfOptions pdfOptions -> cadImage.save(outputStream, pdfOptions);
                case TiffOptions tiffOptions -> cadImage.save(outputStream, tiffOptions);
                default -> throw new IllegalArgumentException("不支持的选项类型");
            }
        }
    }

    private int getConcurrentLimit() {
        try {
            int threadCount = ConfigConstants.getCadThread();
            if (threadCount <= 0) {
                return Math.max(1, Runtime.getRuntime().availableProcessors());
            }
            return Math.min(threadCount, Runtime.getRuntime().availableProcessors() * 4);
        } catch (Exception e) {
            return Math.max(1, Runtime.getRuntime().availableProcessors());
        }
    }

    private long getConversionTimeout() {
        try {
            long timeout = Long.parseLong(ConfigConstants.getCadTimeout());
            return timeout > 0 ? timeout : 300L;
        } catch (NumberFormatException e) {
            return 300L;
        }
    }

    private void postProcessSvgFile(String outputFilePath) {
        try {
            RemoveSvgAdSimple.removeSvgAdFromFile(outputFilePath);
        } catch (Exception e) {
            logger.warn("SVG文件后处理失败: {}", outputFilePath, e);
        }
    }

    private void cancelRunningTask(String fileName, Future<?> future) {
        if (future != null && future.cancel(true)) {
            logger.info("成功取消转换任务: {}", fileName);
        }
    }

    private void deleteIncompleteFile(String filePath) {
        File file = new File(filePath);
        if (file.exists() && !file.delete()) {
            logger.warn("无法删除不完整文件: {}", filePath);
        }
    }

    // ============== 免费方案（DWG->DXF->PDF）辅助方法 ==============

    /**
     * 解析 dwg2dxf 可执行文件：优先配置，其次 file.dir 下的 libredwg/tools 目录，最后交给系统 PATH。
     */
    private String resolveDwg2dxfCommand() {
        String configured = ConfigConstants.getCadFreeDwg2dxfPath();
        if (configured != null && !configured.isBlank()
                && !"default".equalsIgnoreCase(configured) && !"false".equalsIgnoreCase(configured)) {
            return configured;
        }
        String exeName = OSUtils.IS_OS_WINDOWS ? "dwg2dxf.exe" : "dwg2dxf";
        String[] candidates = {
                ConfigConstants.getFileDir() + "libredwg" + File.separator + exeName,
                ConfigConstants.getFileDir() + "tools" + File.separator + exeName,
                ConfigConstants.getFileDir() + exeName
        };
        for (String candidate : candidates) {
            if (candidate != null && new File(candidate).isFile()) {
                return candidate;
            }
        }
        return OSUtils.IS_OS_WINDOWS ? "dwg2dxf.exe" : "dwg2dxf";
    }

    private String resolvePythonCommand() {
        return defaultIfBlank(ConfigConstants.getCadFreePythonPath(), "python");
    }

    /**
     * 输入是否为 DXF：免费方案下可以直接交给渲染脚本，不需要经过 dwg2dxf。
     */
    private static boolean isDxfInput(String path) {
        return path != null && path.toLowerCase(Locale.ROOT).endsWith(".dxf");
    }

    /**
     * 输入是否为 DWG：免费方案下需要先用 dwg2dxf 转成 DXF。
     */
    private static boolean isDwgInput(String path) {
        return path != null && path.toLowerCase(Locale.ROOT).endsWith(".dwg");
    }

    /**
     * 解析 DXF 渲染脚本：未配置时把内置的 dxf2pdf.py 释放到 file.dir/tools 下。
     * <p>
     * 已存在的脚本内容与内置版本不一致时会覆盖重写：脚本被释放到 file.dir 后不会随
     * jar 升级自动更新，旧版本会一直把渲染走成极慢的逐路径绘制（大图纸表现为一直加载）。
     */
    private String resolveRenderScript() throws IOException {
        String configured = ConfigConstants.getCadFreeScriptPath();
        if (configured != null && !configured.isBlank()
                && !"default".equalsIgnoreCase(configured) && !"false".equalsIgnoreCase(configured)) {
            return configured;
        }
        File toolsDir = new File(ConfigConstants.getFileDir(), "tools");
        File script = new File(toolsDir, "dxf2pdf.py");
        byte[] bundled;
        try (InputStream in = CadToPdfService.class.getResourceAsStream("/dxf2pdf.py")) {
            if (in == null) {
                throw new IOException("内置脚本 dxf2pdf.py 未找到，请配置 cad.free.script.path");
            }
            bundled = in.readAllBytes();
        }
        if (script.isFile() && script.length() > 0 && sameContent(script, bundled)) {
            return script.getAbsolutePath();
        }
        if (!toolsDir.exists() && !toolsDir.mkdirs()) {
            throw new IOException("无法创建脚本目录: " + toolsDir.getAbsolutePath());
        }
        Files.write(script.toPath(), bundled);
        logger.info("已释放 DXF 渲染脚本: {}", script.getAbsolutePath());
        return script.getAbsolutePath();
    }

    private static boolean sameContent(File file, byte[] expected) {
        try {
            return file.length() == expected.length
                    && Arrays.equals(Files.readAllBytes(file.toPath()), expected);
        } catch (IOException e) {
            logger.warn("读取已释放的 DXF 渲染脚本失败，将重新释放: {}", file.getAbsolutePath(), e);
            return false;
        }
    }

    private long getFreeStepTimeout() {
        try {
            long timeout = Long.parseLong(ConfigConstants.getCadFreeTimeout());
            return timeout > 0 ? timeout : 300L;
        } catch (Exception e) {
            return 300L;
        }
    }

    private static String defaultIfBlank(String value, String fallback) {
        return (value == null || value.isBlank()) ? fallback : value;
    }

    private static String lastLines(String text, int count) {
        if (text == null || text.isBlank()) {
            return "(无输出)";
        }
        String[] lines = text.trim().split("\\R");
        int from = Math.max(0, lines.length - count);
        return String.join(" | ", java.util.Arrays.copyOfRange(lines, from, lines.length));
    }

    // ============== 外部进程执行相关方法 ==============

    private static String executeProcessWithVirtualThreads(List<String> command, String workingDir,
                                                           String encoding, long timeoutSeconds) throws Exception {
        ProcessBuilder processBuilder = new ProcessBuilder(command);
        if (!OSUtils.IS_OS_WINDOWS && workingDir != null && !"false".equals(workingDir)) {
            processBuilder.directory(new File(workingDir));
        }
        processBuilder.redirectErrorStream(true);

        Process process = processBuilder.start();
        try {
            CompletableFuture<String> outputFuture = CompletableFuture.supplyAsync(() -> {
                try {
                    return readProcessOutput(process, encoding);
                } catch (IOException e) {
                    throw new CompletionException("读取进程输出失败", e);
                }
            });

            if (!process.waitFor(Math.max(1, timeoutSeconds), TimeUnit.SECONDS)) {
                process.destroyForcibly();
                throw new TimeoutException("外部命令超时（" + timeoutSeconds + "秒）: " + command.get(0));
            }
            return outputFuture.get();
        } finally {
            if (process.isAlive()) {
                process.destroyForcibly();
            }
        }
    }

    private static String readProcessOutput(Process process, String encoding) throws IOException {
        StringBuilder output = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(process.getInputStream(), encoding))) {
            String line;
            while ((line = reader.readLine()) != null) {
                output.append(line).append(System.lineSeparator());
            }
        }
        return output.toString();
    }

    // ============== 公共方法 ==============

    public void cancelConversion(String fileName) {
        Future<?> future = runningTasks.get(fileName);
        if (future != null && future.cancel(true)) {
            logger.info("成功取消转换任务: {}", fileName);
            runningTasks.remove(fileName);
            FileConvertStatusManager.markError(fileName, "转换已取消");
        }
    }



    @PreDestroy
    public void shutdown() {
        logger.info("开始关闭CAD转换服务，正在运行的任务数: {}", runningTasks.size());
        runningTasks.keySet().forEach(this::cancelConversion);

        if (virtualThreadExecutor != null && !virtualThreadExecutor.isShutdown()) {
            virtualThreadExecutor.shutdown();
            try {
                if (!virtualThreadExecutor.awaitTermination(60, TimeUnit.SECONDS)) {
                    virtualThreadExecutor.shutdownNow();
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                virtualThreadExecutor.shutdownNow();
            }
        }
    }
}